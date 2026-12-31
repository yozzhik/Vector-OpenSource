# Dependencies and redistribution

[Version and license table](THIRD_PARTY_INVENTORY.md) · [Copyright and full texts](../THIRD_PARTY_NOTICES.md) · [CycloneDX 1.5](../third_party/bom.cdx.json) · [Exact sources](../third_party/SOURCES.json)

## Scope

The lock resolves 58 hosted packages and 8 SDK packages with Flutter 3.50.2 and Dart 3.14.2. The graph follows declared dependencies, including federated plugins. It is an inventory of resolved inputs. Tree shaking, platform selection and build flags determine which files actually ship.

| Hosted package licenses | App dependency graph | Development only |
| --- | ---: | ---: |
| BSD-3-Clause | 33 | 15 |
| MIT | 5 | 0 |
| Apache-2.0 | 2 | 2 |
| BSD-3-Clause and Apache-2.0 | 1 | 0 |

- The direct runtime dependencies provide the Flutter UI, Material controls, Cupertino icons, SVG rendering, system file selection, native interop, path handling and SHA-256 verification. The Windows runner uses the Flutter engine and file_selector_windows. The app icon comes from the project's own Windows icon generator.
- flutter_test, integration_test and flutter_lints are development dependencies. CycloneDX marks packages reachable exclusively through these development edges as excluded. SDK packages retain the versions reported by pub and link to the pinned SDK revision. Release numbers come from CI and are separate from the pubspec version.
- Sources are resolved through pub without local package overrides. No vendored patches to these packages are applied. License texts stay with the Windows installer and portable distribution, including notices for alternate platforms. Keep those notices when redistributing a modified build. Provide the corresponding source and preserve the original GPL terms for Vector.
- Visual Studio, Windows SDK, CMake, Inno Setup and GitHub Actions are build tools outside the pub graph. Review the installer runtime and SDK redistributable terms when changing toolchains. The SBOM does not enumerate OS components or the internal dependencies of the prebuilt Flutter engine.

## Updating the inventory

1. Review the lockfile change and each exact upstream archive. Check copyright headers, LICENSE, any NOTICE files, bundled assets and any new platform implementation.
2. Update the version table, notices, archive hashes and license hashes together. Reassess compatibility before including new components.
3. Run `flutter pub get --enforce-lockfile`, then `python tool/check_notices.py --write`. Review the graph diff. Run `python tool/check_notices.py` without arguments for the same read-only verification as CI.
4. Build Windows and inspect the ZIP. Keep the text notices, Flutter's compressed notices, the project license and the exact source reference. Never place production profiles or credentials in the staging directory.

The verifier uses Python 3 and the resolved pub cache. It compares notice contents with the installed package's LICENSE allowing whitespace differences, checks SHA-256 against the recorded archive and notice digests, and rejects unreviewed packages or graph changes.
