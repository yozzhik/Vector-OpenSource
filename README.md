<img src="docs/images/vector.png" width="64" height="64" alt="Vector">

# Vector

[![Windows CI](https://github.com/yozzhik/Vector-OpenSource/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/yozzhik/Vector-OpenSource/actions/workflows/ci.yml)
[![Preview](https://img.shields.io/github/v/release/yozzhik/Vector-OpenSource?include_prereleases&label=preview&sort=date)](https://github.com/yozzhik/Vector-OpenSource/releases)
[![GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)

[Русская версия](README.ru.md) · [Windows downloads](https://github.com/yozzhik/Vector-OpenSource/releases)

Vector is a Windows desktop planner for daily tasks, projects and notes. Plan the week in the calendar, collect reference material in the Lab and keep project decisions alongside the work.

![Home with six fictional tasks for an exhibition](docs/images/home.png)

## Install on Windows x64

1. Open [Releases](https://github.com/yozzhik/Vector-OpenSource/releases) and choose a preview. The screenshots here show the source branch. A published build may have fewer features.
2. Download the **Setup** EXE for a per-user installation or the **Windows x64 ZIP** for a portable copy. Download its matching `.sha256` file. Compare the digest with `Get-FileHash .\<downloaded-file> -Algorithm SHA256` in PowerShell, replacing the placeholder with your filename.
3. Run Setup or extract the entire ZIP into a new directory and open `vector.exe`. The app uses a separate profile from earlier Vector installations.

Official installed OSS previews after build 4 use the independent public update feed. For build 4, portable or custom installations, download a newer release manually. Local builds below have updates disabled.

## Try a daily workflow

Open **Дом** (Home), type a task and press **Enter**. Filter by person or select **Важные** (Important). Right-click a task or focus it and press **Shift+F10**. Use the arrow keys and **Enter** to change the priority, due date, status or assignee. If the task moves out of the filter, **Отменить** (Undo) brings it back. **Ctrl+N** focuses quick entry and **Ctrl+K** searches across the workspace.

<details>
<summary>Change priority without opening the task card</summary>

![Priority choices in a filtered list of example tasks](docs/images/priority.png)

</details>

## Data and optional services

Workspaces, recovery files and preferences live under `%LOCALAPPDATA%\Vector-OpenSource`, outside the installation. Back up the profile before moving it. JSON import and export use schema 1. Treat profiles, attachments, exports and backups as private. This edition does not automatically migrate the older Vector profile.

To use the optional project assistant, run a trusted Ollama installation with a local text model at `127.0.0.1:11434`. Choose **Обсудить с ИИ** in a project and **Подключить ИИ** to select a model. Review the question and selected items before sending with **Ctrl+Enter**. The local service receives the question and selected types, titles and statuses. Vector does not add note bodies or attachments automatically. The provider has its own logging and network settings. Without a model, you can review the selection locally.

### Additional options in this local branch

The assistant also offers a ChatGPT handoff and an optional OpenAI API request. For the handoff, review the data, confirm copying the question and selected materials to the system clipboard, then paste and send them yourself in the browser. Clipboard history and browser history may retain this information. For API access, supply a personal key in the assistant and review each transfer. API usage can incur separate charges. The assistant keeps the key in memory until disconnected or closed. Neither option imports existing chat history.

## Build and test

Use Windows x64, Flutter **3.50.2** (revision `7ba05ddf9b7af365a5d690bd7c42718d74a17a75`, Dart 3.14.2), Visual Studio with Desktop development with C++ and Python 3 for the checks.

```powershell
flutter pub get --enforce-lockfile
python tool/check_notices.py
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
flutter test -d windows integration_test/home_fields_windows_test.dart
flutter build windows --release --dart-define=VECTOR_BUILD=0
```

The Windows integration test creates a temporary profile. For an isolated manual run, use a fresh PowerShell session after building.

```powershell
$env:LOCALAPPDATA = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$env:APPDATA = $env:LOCALAPPDATA
New-Item -ItemType Directory -Path $env:LOCALAPPDATA
.\build\windows\x64\runner\Release\vector.exe
```

## Source and distribution

The Flutter shell is in `lib/app`. Screens in `lib/features` use domain operations in `lib/domain` and storage in `lib/data`. The Windows runner and native update helper are under `windows`. The hosted Windows workflow tests pull requests with read-only permissions. Release publication requires a separate manual run from main.

Vector's source and artwork use [GPL-3.0-only](LICENSE). See [third-party notices](THIRD_PARTY_NOTICES.md), [dependency versions](docs/DEPENDENCIES.md) and [CycloneDX SBOM](third_party/bom.cdx.json). Contributions are welcome under the [contribution guide](CONTRIBUTING.md) and [code of conduct](CODE_OF_CONDUCT.md). Report sensitive issues via the [security policy](SECURITY.md).
