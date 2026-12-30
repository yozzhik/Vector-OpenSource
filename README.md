# Vector

Настольный планировщик задач и проектов для Windows на Flutter. В приложении есть проекты и этапы, личные задачи, календарь и дневник, заметки и лаборатория, локальное хранение и импорт/экспорт.

## Сборка из исходников

Flutter **3.50.2** (revision 7ba05ddf9b7af365a5d690bd7c42718d74a17a75) и Visual Studio с workload Desktop development with C++.

    flutter pub get --enforce-lockfile
    flutter analyze
    flutter test
    flutter build windows --release --dart-define=VECTOR_BUILD=0

Vector OpenSource хранит данные отдельно в папке %LOCALAPPDATA%\\Vector-OpenSource, не читает и не мигрирует автоматически профиль старой версии Vector. Для тестового запуска можно дополнительно использовать отдельный временный профиль:

    $env:LOCALAPPDATA = Join-Path $env:TEMP 'Vector-OSS-Test'
    $env:APPDATA = $env:LOCALAPPDATA
    New-Item -ItemType Directory -Force $env:LOCALAPPDATA
    flutter run -d windows --dart-define=VECTOR_BUILD=0

Source builds keep updates disabled. Official OSS release builds above 4 use the exact Vector-OpenSource public release feed; no tokens or notification topic are required. Build 4 requires a manual installation of a newer release before automatic updating is available. The separate OSS data profile is preserved. Portable/custom installs use the release page for manual updates.

## CI

Read-only проверки pull requests и main на стандартном GitHub-hosted Windows runner: analyze, test, Windows release build и portable ZIP и независимый EXE installer с SHA-256, GPL, upstream notices и ссылкой на точный исходный commit. Установщик использует отдельный AppId VectorDesktop-OpenSource и папку Programs\\Vector-OpenSource; исходный Vector не изменяется. Ручная публикация в данный репозиторий выключена по умолчанию и требует защищённого environment и явного opt-in.

## Лицензия

Собственный исходный код и графика Vector распространяются по [GNU GPL v3.0 only](LICENSE) (GPL-3.0-only). Сторонние компоненты сохраняют оригинальные лицензии и уведомления: [реестр](docs/THIRD_PARTY_INVENTORY.md), [полные тексты лицензий](third_party/licenses/) и точные [источники зависимостей](third_party/SOURCES.json). Это не означает перелицензирование сторонних материалов.

Verification uploads no Actions artifacts and publishes no releases. Protected owner-approved release dispatch publishes verified files and atomically advances the independent preview manifest only after anonymous download and checksum verification.
