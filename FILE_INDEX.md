# Карта Vector OpenSource

| Область | Файлы |
| --- | --- |
| Вложения и сравнение версий заметки | `lib/features/notes/lab_note_files.dart`, `lab_history.dart`, `lib/domain/note_comparison.dart`, `lib/data/note_history.dart`, `test/note_comparison_test.dart`, `integration_test/note_history_windows_test.dart` |
| Черновик задачи в проекте, закрытие вкладки и восстановление | `lib/features/projects/project_task_draft.dart`, `project_quick_field.dart`, `project_roadmap.dart`, `lib/data/draft_book.dart`, `lib/shared/recovery_strip.dart`, `lib/app/workspace_controls.dart`, `test/draft_book_test.dart`, `test/project_draft_flow_test.dart`, `integration_test/project_draft_windows_test.dart` |
| Возврат к этапу, положение колонки, клавиатура и длинные списки | `lib/app/working_tabs.dart`, `lib/app/shell_navigation.dart`, `lib/app/shell_page.dart`, `lib/data/workspace_store.dart`, `lib/features/projects/project_stage_rail.dart`, `lib/features/projects/project_roadmap.dart`, `test/project_workspace_test.dart`, `integration_test/stage_switch_windows_test.dart` |
| Дневник после полуночи, вторая запись и возврат из поиска | `lib/features/diary/diary_page.dart`, `lib/features/diary/diary_notes.dart`, `lib/features/diary/diary_browser.dart`, `lib/app/shell_navigation.dart`, `lib/app/shell_page.dart`, `lib/app/vector_app.dart`, `test/diary_test.dart`, `integration_test/diary_midnight_windows_test.dart`, `integration_test/support/workspace_probe.dart` |
| Фокус вкладок, панели и поиск | `lib/app/shell_page.dart`, `lib/app/shell_navigation.dart`, `lib/app/shell_bar.dart`, `lib/app/search/search_palette.dart`, `lib/features/tasks/task_inspector.dart`, `lib/features/notes/lab_navigation.dart`, `lib/features/diary/diary_page.dart` |
| Доступность полей списка Windows | `lib/shared/field_hint.dart`, `lib/features/tasks/inline_task_fields.dart`, `test/field_hint_test.dart` |
| Проверки клавиатуры и замеры на Windows | `integration_test/support/workspace_probe.dart`, `integration_test/workspace_focus_windows_test.dart`, `integration_test/editor_focus_windows_test.dart`, `test/overview_flow_test.dart` |
| Быстрая мысль и возврат в исходную вкладку | `lib/app/workspace_controls.dart`, `lib/app/shell_navigation.dart`, `lib/app/shell_content.dart`, `lib/features/overview/idea_note.dart`, `lib/features/overview/overview_ideas.dart`, `lib/features/notes/lab_toolbar.dart`, `test/overview_flow_test.dart`, `integration_test/thought_return_windows_test.dart` |
| Выделение в карточке и восстановление подзадачи | `lib/features/tasks/task_inspector.dart`, `lib/data/draft_book.dart`, `lib/shared/recovery_strip.dart`, `test/draft_book_test.dart` |
| Меню полей, отмена и повторное открытие «Дома» | `lib/features/tasks/task_surface.dart`, `lib/features/tasks/task_list_page.dart`, `lib/features/tasks/inline_task_fields.dart`, `test/daily_flow_test.dart`, `integration_test/home_fields_windows_test.dart` |
| Публичная документация и проверка состава сборки | `README.ru.md`, `THIRD_PARTY_NOTICES.md`, `docs/DEPENDENCIES.md`, `third_party/bom.cdx.json`, `tool/check_notices.py`, `tool/package_windows.ps1` |
| Алиса, перенос вопроса в ChatGPT и OpenAI Responses API | `lib/features/ai/chatgpt.dart`, `lib/features/ai/model_picker.dart`, `test/ai_context_test.dart` |
| Помощник проекта, проверка источников и Ollama | `lib/features/ai/ai_page.dart`, `lib/features/ai/local_model.dart`, `lib/features/ai/model_picker.dart`, `lib/domain/ai_context.dart`, `test/ollama_test.dart`, `test/ai_context_test.dart` |
| Запуск и тема окна | `lib/main.dart`, `lib/app/vector_app.dart` |
| Анимация нажатия, меню, диалоги и боковые панели | `lib/shared/vector_motion.dart`, `lib/app/vector_app.dart`, `test/interface_feedback_test.dart` |
| Меню команд, значки, вкладки и цвета проектов | `lib/shared/context_actions.dart`, `lib/shared/vector_icon.dart`, `lib/shared/vector_tab.dart`, `lib/shared/project_tints.dart` |
| Общая разметка, поиск личных заметок, правки и отмена в Лаборатории | `lib/features/notes/writing_tools.dart`, `lib/features/notes/knowledge.dart`, `lib/features/notes/lab_editor.dart`, `lib/features/notes/lab_menu.dart`, `test/workspace_routes_test.dart` |
| Палитры, контраст, размеры и настройки отображения | `lib/shared/vector_palette.dart` |
| Заголовки, поверхности, счётчики, пустые состояния, кнопки и диалоги | `lib/shared/workspace_ui.dart`, `lib/shared/vector_dialog.dart`, `lib/shared/vector_view_toggle.dart` |
| Сводка сроков и адаптация рабочего окна | `lib/domain/daily_tasks.dart`, `lib/features/tasks/daily_controls.dart`, `lib/features/tasks/task_list_page.dart`, `test/workspace_design_test.dart` |
| Вкладки разделов, групп и фильтров, общий контур списка | `lib/shared/vector_tab.dart`, `lib/features/projects/project_roadmap.dart`, `test/interface_settings_test.dart` |
| Источники и локальная проверка запроса | `lib/features/ai/ai_page.dart`, `test/ai_context_test.dart` |
| Панели и вкладки | `lib/app/shell_page.dart`, `lib/app/shell_sidebar.dart`, `lib/app/shell_bar.dart`, `lib/app/shell_tabs.dart` |
| Окно события, даты, часовой пояс, отложенные правки | `lib/features/calendar/event_dialog.dart`, `event_schedule.dart`, `event_recovery.dart`, `lib/domain/event_time.dart`, `lib/domain/event_access.dart`, `lib/data/event_draft.dart`, `lib/data/draft_book.dart`, `test/event_editor_test.dart`, `test/event_time_test.dart`, `test/draft_book_test.dart` |
| Дата календаря, записи дня и поиск по истории | `lib/features/calendar/events_page.dart`, `lib/features/diary/diary_page.dart`, `lib/features/diary/diary_browser.dart`, `lib/features/diary/diary_notes.dart`, `lib/app/working_tabs.dart`, `test/diary_test.dart` |
| Возврат дополнительных записей после сбоя | `lib/features/diary/diary_recovery.dart`, `lib/shared/recovery_strip.dart`, `lib/data/draft_book.dart`, `test/resume_flow_test.dart` |
| Локальные копии черновиков, защита Windows, срок и версия | `lib/data/draft_book.dart`, `lib/data/windows_draft_protection.dart`, `lib/data/workspace_store.dart`, `test/draft_book_test.dart` |
| Восстановление ввода и поиск по пути среди открытых вкладок | `lib/shared/recovery_strip.dart`, `lib/app/working_tabs.dart`, `lib/app/workspace_controls.dart`, `test/resume_flow_test.dart` |
| Управление открытыми вкладками, быстрый ввод мысли и масштаб | `lib/app/workspace_controls.dart`, `lib/app/shell_navigation.dart`, `lib/app/vector_app.dart`, `lib/app/window_caption.dart`, `test/shell_caption_test.dart` |
| Панель исполнителей и групп «Дома» | `lib/features/tasks/home_panel.dart`, `lib/features/tasks/daily_view_state.dart`, `lib/domain/daily_tasks.dart` |
| Строка вкладок, прокрутка и клавиатура | `lib/app/shell_tab_strip.dart`, `lib/app/shell_navigation.dart`, `test/shell_caption_test.dart` |
| Рамка Windows и системные команды | `lib/app/window_caption.dart`, `windows/runner/native_caption.cpp`, `windows/runner/flutter_window.cpp`, `test/windows/native_caption_test.cpp`, `test/windows/CMakeLists.txt` |
| Запись и восстановление локальных предпочтений | `lib/data/workspace_store.dart` |
| Экран настроек | `lib/features/settings/data_settings.dart`, `lib/features/settings/interface_settings.dart` |
| Сроки, местный день и счётчики дел | `lib/domain/daily_tasks.dart`, `lib/domain/task_center.dart`, `test/daily_tasks_test.dart` |
| Дом и личные задачи, быстрый ввод, действия и отмена | `lib/features/tasks/task_list_page.dart`, `daily_controls.dart`, `daily_actions.dart`, `inline_task_fields.dart`, `task_surface.dart`, `test/daily_flow_test.dart` |
| Поиск Ctrl+K, счётчик и порции дел | `lib/app/search/search_entries.dart`, `lib/app/search/search_palette.dart`, `test/app_logic_test.dart`, `test/task_reveal_test.dart` |
| Временный показ задачи из календаря, поиска и внутренних ссылок | `lib/domain/task_list_target.dart`, `lib/features/tasks/task_reveal.dart`, `lib/app/search/search_entries.dart`, `lib/features/tasks/task_inspector.dart`, `lib/app/shell_navigation.dart`, `test/task_reveal_test.dart` |
| Настройки списков по вкладкам | `lib/app/working_tabs.dart`, `lib/features/tasks/daily_view_state.dart` |
| Списки, строки и группы | `lib/features/tasks/mine_page.dart`, `task_row.dart`, `task_list_page.dart`, `lib/features/projects/project_roadmap.dart` |
| Выбор назначения мысли и переход в редактор | `lib/domain/idea_destination.dart`, `lib/domain/ideas.dart`, `lib/features/overview/idea_note.dart`, `lib/app/shell_content.dart`, `test/ideas_test.dart`, `test/overview_flow_test.dart` |
| Список заметок, размеры панели и оглавление в режиме чтения | `lib/features/notes/lab_library.dart`, `lib/features/notes/lab_layout.dart`, `lib/features/notes/lab_reader.dart`, `lib/app/working_tabs.dart` |
| Лаборатория, дерево и редактор | `lib/features/notes/project_notes.dart`, `lab_navigation.dart`, `lab_tree.dart`, `lab_editor.dart`, `lab_toolbar.dart`, `lab_outline.dart` |
| Обратные ссылки, разрешение целей и переход к абзацу | `lib/domain/note_links.dart`, `lib/domain/note_mentions.dart`, `lib/features/notes/lab_backlinks.dart`, `lib/features/notes/note_preview.dart`, `lib/features/notes/lab_outline.dart` |
| Подбор по `[[`, переход из редактора и возврат к курсору | `lib/features/notes/lab_link_composer.dart`, `lib/features/notes/lab_editor.dart`, `lib/features/notes/lab_menu.dart`, `test/note_links_test.dart`, `test/lab_backlinks_flow_test.dart`, `integration_test/note_links_windows_test.dart` |
| Проверки обратных ссылок, доступа и переходов между проектами | `test/note_mentions_test.dart`, `test/lab_backlinks_flow_test.dart` |
| Поиск в заметках и переход к совпадению | `lib/domain/note_search.dart`, `lib/features/notes/lab_search.dart`, `lib/features/notes/lab_matches.dart`, `lib/app/shell_content.dart`, `lib/app/shell_navigation.dart` |
| Проверки поиска и сохранения заметок | `test/note_search_test.dart`, `test/lab_search_flow_test.dart` |
| Неделя и нагрузка, список, переходы из календаря | `lib/domain/calendar_week.dart`, `lib/features/calendar/week_overview.dart`, `lib/features/calendar/events_page.dart`, `lib/app/shell_navigation.dart`, `lib/features/tasks/task_inspector.dart`, `test/calendar_week_test.dart` |
| Размеры панелей, фокус разделителя и ширина содержимого | `lib/shared/workspace_layout.dart`, `lib/shared/vector_palette.dart` |
| Список проекта, этапы и подсчёт прогресса | `lib/features/projects/project_workspace.dart`, `project_header.dart`, `project_stage_rail.dart`, `project_roadmap.dart` |
| Строки, быстрые действия и формат сроков | `lib/features/tasks/task_surface.dart`, `inline_task_fields.dart`, `task_appearance.dart`, `lib/shared/context_actions.dart` |
| Личные документы и открытые вкладки | `lib/domain/personal_knowledge.dart`, `lib/features/notes/knowledge.dart`, `lib/app/shell_navigation.dart` |
| Задачи у документа, карта связей и список соседей | `lib/features/notes/lab_task_panel.dart`, `lib/features/notes/lab_navigation.dart`, `lib/features/notes/lab_graph.dart`, `test/workspace_routes_test.dart` |
| Список и карточки проектов, переключение колонок доски | `lib/features/projects/projects_page.dart`, `lib/features/projects/project_board.dart` |
| Строки задач, поля и удержание подсветки при открытом меню | `lib/shared/context_actions.dart`, `lib/features/tasks/inline_task_fields.dart`, `lib/features/tasks/task_surface.dart`, `lib/features/projects/project_roadmap.dart` |
| Состав проекта, собственные задачи и счётчики | `lib/features/projects/project_work.dart`, `lib/features/projects/project_workspace.dart`, `lib/features/projects/projects.dart` |
| Сводка дня и полноэкранное расписание | `lib/features/calendar/events_page.dart`, `lib/features/calendar/day_agenda.dart` |
| Планирование дня, пересечения, перенос срока и возврат из проекта | `lib/domain/calendar_conflicts.dart`, `lib/features/calendar/calendar_deadline.dart`, `lib/features/calendar/calendar_day_view.dart`, `lib/features/calendar/event_spans.dart`, `test/calendar_conflicts_test.dart`, `test/calendar_deadline_test.dart`, `integration_test/calendar_day_windows_test.dart` |
| Карты проекта и отдельные карты во вкладках | `lib/features/notes/lab_maps.dart`, `lib/features/notes/lab_tree.dart`, `lib/app/shell_content.dart` |
| Ссылки на общие документы, создание и повторное открытие | `lib/features/tabs/custom_tabs.dart`, `lib/app/shell_tabs.dart`, `lib/app/shell_navigation.dart`, `lib/features/notes/lab_toolbar.dart` |
| Локальные комнаты, участники и сообщения | `lib/features/chat/chat_workspace.dart`, `lib/features/chat/general_chat.dart` |
| Сквозные проверки панелей, задач, заметок, карт и чата | `test/workspace_routes_test.dart` |
| Проверки оформления | `test/interface_settings_test.dart`, `test/secondary_views_test.dart` |
| Обновления | `lib/core/updates/`, `test/windows/test_update_handoff.py`, `tool/verify_previous_release_upgrade.ps1`, `tool/publish_update_manifest.ps1` |
| Сборка и выпуск | `.github/workflows/ci.yml`, `.github/actions/windows-build/action.yml`, `docs/RELEASE_NOTES.md` |
