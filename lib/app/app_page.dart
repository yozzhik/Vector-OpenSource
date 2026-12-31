import 'package:material_ui/material_ui.dart';
import 'package:vector/features/projects/project_workspace.dart'
    show ProjectView;

/// A destination of the shell. The order is the order of the navigation.
enum AppPage {
  projectBoard('Доска', Icons.view_kanban_outlined),
  projectChat('Чат проекта', Icons.chat_bubble_outline),
  projectCalendar('Календарь проекта', Icons.calendar_month_outlined),
  tab('Вкладка', Icons.tab),
  stage('Этап', Icons.flag_outlined),
  note('Заметка', Icons.description_outlined),
  knowledge('Заметки', Icons.description_outlined),
  mine('Задачи', Icons.check_circle_outline),
  overview('Обзор', Icons.dashboard_outlined),
  planning('Глобальное планирование', Icons.track_changes),
  chat('Чат', Icons.chat_bubble_outline),
  ai('ИИ', Icons.auto_awesome_outlined),
  diary('Дневник', Icons.book_outlined),
  focus('Приоритеты', Icons.track_changes),
  events('События', Icons.calendar_month_outlined),
  projects('Проекты', Icons.layers_outlined),
  project('Проект', Icons.layers_outlined),
  personal('Личные задачи', Icons.check_circle_outline),
  home('Дом', Icons.home_outlined),
  settings('Настройки', Icons.settings_outlined);

  const AppPage(this.title, this.icon);
  final String title;
  final IconData icon;

  /// Pages reached only from a project, a note or a tab: never offered by
  /// the global search as a destination.
  static const nested = {
    AppPage.project,
    AppPage.projectBoard,
    AppPage.projectChat,
    AppPage.projectCalendar,
    AppPage.note,
    AppPage.stage,
    AppPage.tab,
  };

  /// The page of a project view.
  static AppPage ofProjectView(ProjectView view) => switch (view) {
    ProjectView.list => AppPage.project,
    ProjectView.calendar => AppPage.projectCalendar,
    ProjectView.chat => AppPage.projectChat,
    ProjectView.board => AppPage.projectBoard,
  };
}
