"""Verify the resolved pub graph against upstream licenses and build a CycloneDX SBOM."""
import argparse
import hashlib
import json
from pathlib import Path
import re
from urllib.parse import quote, urlsplit
from urllib.request import url2pathname

ROOT = Path(__file__).resolve().parents[1]
THIRD = ROOT / "third_party"
BOM = THIRD / "bom.cdx.json"


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def make_bom():
    graph = read(ROOT / ".dart_tool/package_graph.json")
    config = read(ROOT / ".dart_tool/package_config.json")
    sources = read(THIRD / "SOURCES.json")
    cache = Path(url2pathname(urlsplit(config["pubCache"]).path))
    packages = {p["name"]: p for p in graph["packages"]}
    hosted = {p["package"]: p for p in sources["hosted"]}
    inventory = (ROOT / "docs/THIRD_PARTY_INVENTORY.md").read_text(encoding="utf-8")
    licenses = {}
    for line in inventory.splitlines():
        if line.startswith("| ") and "/license)" in line:
            name, version, license_id = (x.strip() for x in line.split("|")[1:4])
            licenses[name] = (version, license_id.replace(", ", " AND "))
    require(licenses.keys() == hosted.keys(), "Inventory and SOURCES.json disagree")
    root, = graph["roots"]
    app = packages[root]
    required = set()

    def visit(name):
        if name not in required:
            required.add(name)
            for dep in packages[name]["dependencies"]:
                visit(dep)

    visit(root)
    components, edges = [], []
    for name, pkg in sorted(packages.items()):
        deps = pkg["dependencies"] + pkg.get("devDependencies", [])
        edges.append({"ref": name, "dependsOn": sorted(deps)})
        if name == root:
            continue
        version = pkg["version"]
        item = {"type": "library", "bom-ref": name, "name": name, "version": version,
                "scope": "required" if name in required else "excluded"}
        if name in hosted:
            meta = hosted[name]
            recorded, license_id = licenses[name]
            require(recorded == meta["version"] == version, f"Review {name} {version}")
            base = f"{name}-{version}"
            upstream = cache / "hosted/pub.dev" / base / "LICENSE"
            digest = cache / "hosted-hashes/pub.dev" / (base + ".sha256")
            require(digest.read_text().strip() == meta["archive_sha256"], f"Archive mismatch for {base}")
            notice = (THIRD / meta["notice"]).read_text(encoding="utf-8")
            require(hashlib.sha256(notice.encode()).hexdigest() == meta["notice_lf_sha256"],
                    f"Notice digest mismatch for {base}")
            require(notice.split() == upstream.read_text(encoding="utf-8").split(),
                    f"Upstream license mismatch for {base}")
            require(not list(upstream.parent.glob("NOTICE*")), f"Review additional notices for {base}")
            item["purl"] = f"pkg:pub/{name}@{quote(version, safe='')}"
            item["hashes"] = [{"alg": "SHA-256", "content": meta["archive_sha256"]}]
            item["licenses"] = [{"expression": license_id}]
            item["externalReferences"] = [{"type": "distribution", "url": meta["source_archive"]}]
            credit = re.search(r"(?im)^copyright [^\n]*\d{4}[^\n]*", notice)
            if credit:
                item["copyright"] = credit.group().strip()
        else:
            require(name in {"flutter", "flutter_driver", "flutter_localizations", "flutter_test",
                             "flutter_web_plugins", "fuchsia_remote_debug_protocol", "integration_test",
                             "sky_engine"}, f"Missing source information for {name}")
            item["externalReferences"] = [{"type": "vcs", "url": sources["flutter_source"]}]
        components.append(item)
    require(hosted.keys() <= packages.keys(), "Remove stale package entries")
    for sdk in sources["sdk_notices"]:
        body = (THIRD / sdk["notice"]).read_text(encoding="utf-8")
        require(sdk["sha256"] in {hashlib.sha256(text.encode()).hexdigest()
                                 for text in (body, body.replace("\n", "\r\n"))},
                f"SDK notice mismatch for {sdk['name']}")
    return {"bomFormat": "CycloneDX", "specVersion": "1.5", "version": 1,
            "metadata": {"component": {"type": "application", "name": root, "bom-ref": root,
                                       "version": app["version"], "licenses": [{"expression": "GPL-3.0-only"}]}},
            "components": components, "dependencies": edges}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="Update the reviewed dependency graph")
    args = parser.parse_args()
    bom = make_bom()
    if args.write:
        BOM.write_text(json.dumps(bom, indent=2) + "\n", encoding="utf-8")
    require(read(BOM) == bom, "SBOM is stale. Review changes and run tool/check_notices.py --write")
    print(f"Verified notices and graph for {len(bom['components'])} resolved packages")
