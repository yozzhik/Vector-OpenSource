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

Автоматические и ручные обновления по умолчанию отключены у сборки из исходников. Независимый дистрибьютор может отдельно настроить HTTPS feed, номер сборки и опциональный notification topic через параметры VECTOR_ENABLE_UPDATES, VECTOR_BUILD, VECTOR_UPDATE_REPO, VECTOR_UPDATE_PUSH_TOPIC. Этот репозиторий не публикует обновления в сторонние репозитории и не использует Telegram, сторонние PAT или приватные runner.

## CI

Read-only проверки pull requests и main на стандартном GitHub-hosted Windows runner: analyze, test, Windows release build и portable ZIP и независимый EXE installer с SHA-256, GPL, upstream notices и ссылкой на точный исходный commit. Установщик использует отдельный AppId VectorDesktop-OpenSource и папку Programs\\Vector-OpenSource; исходный Vector не изменяется. Ручная публикация в данный репозиторий выключена по умолчанию и требует защищённого environment и явного opt-in.

## Лицензия

Собственный исходный код и графика Vector распространяются по [GNU GPL v3.0 only](LICENSE) (GPL-3.0-only). Сторонние компоненты сохраняют оригинальные лицензии и уведомления: [реестр](docs/THIRD_PARTY_INVENTORY.md), [полные тексты лицензий](third_party/licenses/) и точные [источники зависимостей](third_party/SOURCES.json). Это не означает перелицензирование сторонних материалов.

Проверочный workflow не загружает Actions artifacts и не публикует релизы. Ручной release job собирает и публикует файлы только в этот репозиторий после owner-approved protected environment и explicit opt-in; production updater остаётся отключённым до отдельной настройки.
