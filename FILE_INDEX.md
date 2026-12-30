# Карта Vector OpenSource

| Область | Файлы |
| --- | --- |
| Запуск и тема окна | `lib/main.dart`, `lib/app/vector_app.dart` |
| Палитры, контраст, размеры и настройки отображения | `lib/shared/vector_palette.dart` |
| Панели и вкладки | `lib/app/shell_page.dart`, `lib/app/shell_sidebar.dart`, `lib/app/shell_bar.dart`, `lib/app/shell_tabs.dart` |
| Запись и восстановление локальных предпочтений | `lib/data/workspace_store.dart` |
| Экран настроек | `lib/features/settings/data_settings.dart`, `interface_settings.dart`, `task_appearance_settings.dart` в той же папке |
| Списки, строки и группы | `lib/features/tasks/mine_page.dart`, `task_row.dart`, `task_list_page.dart`, `lib/features/projects/project_roadmap.dart` |
| Заметки и календарь | `lib/features/notes/lab_navigation.dart`, `lib/features/calendar/events_page.dart` |
| Проверки оформления | `test/interface_settings_test.dart`, `test/secondary_views_test.dart` |
| Обновления | `lib/core/updates/`, `test/windows/test_update_handoff.py`, `tool/verify_previous_release_upgrade.ps1`, `tool/publish_update_manifest.ps1` |
| Сборка и выпуск | `.github/workflows/ci.yml`, `.github/actions/windows-build/action.yml`, `docs/RELEASE_NOTES.md` |
