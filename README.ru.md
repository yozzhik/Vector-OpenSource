<img src="docs/images/vector.png" width="64" height="64" alt="Vector">

# Vector

[![Windows CI](https://github.com/yozzhik/Vector-OpenSource/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/yozzhik/Vector-OpenSource/actions/workflows/ci.yml)
[![Preview](https://img.shields.io/github/v/release/yozzhik/Vector-OpenSource?include_prereleases&label=preview&sort=date)](https://github.com/yozzhik/Vector-OpenSource/releases)
[![GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)

[English](README.md) · [Скачать для Windows](https://github.com/yozzhik/Vector-OpenSource/releases)

Vector — планировщик задач и проектов для Windows. Соберите повседневные дела в «Доме», распределите работу по этапам, запланируйте встречи в календаре и сохраните материалы проекта в «Лаборатории».

![Шесть вымышленных дел для подготовки выставки](docs/images/home.png)

## Установка на Windows x64

1. Выберите предварительную сборку в [разделе выпусков](https://github.com/yozzhik/Vector-OpenSource/releases). Снимки в этом руководстве сделаны из исходников ветки. Часть изменений может ещё не войти в выпуск.
2. Скачайте установщик **Setup** или переносимый архив **Windows x64 ZIP** и соответствующий файл `.sha256`. В PowerShell выполните `Get-FileHash .\имя_файла -Algorithm SHA256`, подставив имя загрузки. Сравните результат со значением из файла `.sha256`.
3. Запустите установщик или распакуйте весь архив в новую папку и откройте `vector.exe`.

Установленные официальные сборки OpenSource после №4 используют отдельный публичный канал обновлений. Для сборки №4, переносимой копии и установки в нестандартный каталог скачивайте новую версию вручную. В локальной сборке по инструкции ниже обновления выключены.

## Работа со списком

Откройте «Дом», введите дело и нажмите **Enter**. Выберите исполнителя или фильтр «Важные». Щёлкните по делу правой кнопкой мыши или переведите фокус на строку и нажмите **Shift+F10**. Стрелками и **Enter** можно выбрать срок, статус, приоритет или исполнителя. Если дело перестало подходить под фильтр, нажмите **«Отменить»** внизу окна. **Ctrl+N** возвращает фокус к быстрому вводу, **Ctrl+K** открывает поиск.

<details>
<summary>Как изменить приоритет без открытия карточки</summary>

![Меню приоритета в списке важных дел](docs/images/priority.png)

</details>

## Хранение данных

Рабочие пространства, файлы восстановления и настройки хранятся отдельно от программы в `%LOCALAPPDATA%\Vector-OpenSource`. Автоматического переноса старого профиля Vector нет. Перед переносом сохраните резервную копию. Поддерживаются импорт и экспорт JSON по схеме 1. Профиль, вложения, экспорты и копии могут содержать личные данные.

## Локальный помощник проекта

1. Запустите доверенный сервер Ollama на `127.0.0.1:11434` с установленной локальной текстовой моделью. Vector не загружает модели и не запускает сервер.
2. В меню проекта выберите «Обсудить с ИИ». Нажмите «Собрать план проекта» или добавьте отдельные источники. Для нескольких проектов откройте общий раздел ИИ.
3. Нажмите «Подключить ИИ» и выберите модель. Проверьте состав запроса и нажмите «Отправить» или **Ctrl+Enter**. Без модели проверка выполняется внутри Vector.

Выбор действует до закрытия страницы помощника. Вопрос, типы, названия и статусы выбранных материалов передаются локальному сервису. Не включайте в вопрос секреты. У сервиса собственные настройки хранения и сетевого доступа. Используйте доверенную установку с отключёнными облачными функциями. Vector не добавляет историю, вложения, текст заметок и идентификаторы проекта. Вопрос ограничен 4000 единицами UTF-16, выбор — 30 материалами. Ответ не выполняет действий в рабочем пространстве.

## Сборка и проверка

Понадобятся Windows x64, Flutter **3.50.2** (ревизия `7ba05ddf9b7af365a5d690bd7c42718d74a17a75`, Dart 3.14.2), Visual Studio с компонентом «Разработка классических приложений на C++» и Python 3 для проверок.

```powershell
flutter pub get --enforce-lockfile
python tool/check_notices.py
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
flutter test -d windows integration_test/home_fields_windows_test.dart
flutter build windows --release --dart-define=VECTOR_BUILD=0
```

Интеграционный тест создаёт временный профиль. Чтобы отдельно проверить собранное приложение, откройте новое окно PowerShell в корне проекта.

```powershell
$env:LOCALAPPDATA = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$env:APPDATA = $env:LOCALAPPDATA
New-Item -ItemType Directory -Path $env:LOCALAPPDATA
.\build\windows\x64\runner\Release\vector.exe
```

## Устройство проекта и лицензии

Оболочка Flutter находится в `lib/app`, экраны — в `lib/features`, операции с данными — в `lib/domain`, хранилище — в `lib/data`. Нативная часть Windows и помощник обновлений находятся в `windows`. GitHub Actions проверяет изменения на стандартном Windows-раннере с правами чтения. Для публикации нужен отдельный ручной запуск из main.

Код и графика Vector распространяются по [GPL-3.0-only](LICENSE). У сторонних компонентов сохраняются собственные [лицензии и уведомления](THIRD_PARTY_NOTICES.md). Доступны [перечень зависимостей](docs/DEPENDENCIES.md) и [CycloneDX SBOM](third_party/bom.cdx.json). Перед отправкой изменений прочтите [руководство](CONTRIBUTING.md) и [правила общения](CODE_OF_CONDUCT.md). О проблемах безопасности сообщайте по [инструкции](SECURITY.md).
