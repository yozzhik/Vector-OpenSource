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

## Локальный помощник проекта

1. Запустите доверенный сервер Ollama на 127.0.0.1:11434 с установленной локальной текстовой моделью. Vector не загружает модели и не запускает сервер.
2. В меню проекта выберите «Обсудить с ИИ». Нажмите «Собрать план проекта» или добавьте отдельные источники. Для нескольких проектов откройте общий раздел ИИ.
3. Нажмите «Подключить ИИ» и выберите модель. Проверьте состав запроса и нажмите «Отправить» или Ctrl+Enter. Без модели проверка выполняется внутри Vector.

Выбор модели доступен до закрытия страницы помощника. Вопрос, типы, названия и статусы выбранных материалов передаются локальному сервису. Не включайте в вопрос секреты. У сервиса собственные настройки хранения и сетевого доступа. Используйте доверенную установку с отключёнными облачными функциями. Vector не отправляет историю, вложения, текст заметок и идентификаторы проекта. Вопрос ограничен 4000 единицами UTF-16, выбор — 30 материалами. Ответ не выполняет действий в рабочем пространстве.

## Алиса и ChatGPT

В меню проекта откройте «Обсудить с ИИ» и нажмите «Подключить ИИ». Выбор действует, пока открыта страница помощника.

- **Алиса · ChatGPT**. Вставьте прямой адрес своего GPT или диалога из строки браузера на chatgpt.com. Для главной страницы оставьте поле пустым. Нажмите «Выбрать чат». Подготовьте вопрос, отметьте материалы и нажмите «В ChatGPT». После подтверждения Vector копирует текст в системный буфер обмена и открывает страницу в браузере Windows. Вставьте вопрос через Ctrl+V и отправьте его сами. Ответ остаётся в ChatGPT. История буфера на устройстве может сохранять данные.
- **OpenAI API**. Для ответа внутри Vector укажите личный ключ в скрытом поле и нажмите «Использовать API». Каждый запрос к gpt-4.1-mini требует подтверждения. Проверка ключа выполняется при первом запросе. Использование API оплачивается отдельно от ChatGPT. У этого помощника нет доступа к вашей истории ChatGPT. Отключите модель или закройте страницу, чтобы удалить ключ из состояния помощника.
- **Ollama**. Для работы без пересылки данных в OpenAI используйте доверенную локальную текстовую модель.

Проверяйте права на передачу материалов. Удаление их из Vector не удаляет уже переданные данные из внешней системы. Вопрос, типы, названия и статусы выбираются для одного запроса. Вложения и тексты заметок автоматически не добавляются.
