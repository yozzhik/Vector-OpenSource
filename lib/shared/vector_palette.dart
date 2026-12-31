import 'package:flutter/widgets.dart';

enum VectorTheme { dark, mid, light, aura }

enum VectorColor {
  bg0,
  bg1,
  bg2,
  bg3,
  bg4,
  bg5,
  stroke1,
  stroke2,
  stroke3,
  stroke4,
  text1,
  text2,
  text3,
  text4,
  accent,
  accentHover,
  accentSoft,
  accentLine,
  onAccent,
  danger,
  dangerSoft,
  warn,
  success,
  hover,
  active,
  headBg,
  cardBg,
  cardStroke,
}

/// Base surfaces from tokens.css with the light text overrides from polish.css.
const _palettes = <VectorTheme, List<Color>>{
  VectorTheme.dark: [
    Color(0xff0d0e0e), // bg-0
    Color(0xff131414), // bg-1
    Color(0xff191a1a), // bg-2
    Color(0xff202121), // bg-3
    Color(0xff282929), // bg-4
    Color(0xff313232), // bg-5
    Color(0xff222323), // stroke-1
    Color(0xff2e3030), // stroke-2
    Color(0xff3c3e3e), // stroke-3
    Color(0xff4f5151), // stroke-4
    Color(0xffeceeeb), // text-1
    Color(0xffc9cdc8), // text-2
    Color(0xffa3a8a3), // text-3
    Color(0xff868b86), // text-4
    Color(0xfff2a66c), // accent
    Color(0xfff7bc8f), // accent-h
    Color.fromRGBO(242, 166, 108, 0.14), // accent-soft
    Color.fromRGBO(242, 166, 108, 0.5), // accent-line
    Color(0xff1f160f), // on-accent
    Color(0xfff28b82), // danger
    Color.fromRGBO(242, 139, 130, 0.13), // danger-soft
    Color(0xffe6c37a), // warn
    Color(0xff9ccfb6), // success
    Color.fromRGBO(255, 255, 255, 0.045), // hover
    Color.fromRGBO(255, 255, 255, 0.085), // active
    Color(0xff1c1e1f), // head-bg
    Color(0xff1b1d1e), // card-bg
    Color(0xff292b2c), // card-stroke
  ],
  VectorTheme.mid: [
    Color(0xff202326), // bg-0
    Color(0xff272a2d), // bg-1
    Color(0xff2e3235), // bg-2
    Color(0xff373b3f), // bg-3
    Color(0xff40454a), // bg-4
    Color(0xff4b5156), // bg-5
    Color(0xff33383c), // stroke-1
    Color(0xff41474c), // stroke-2
    Color(0xff50575d), // stroke-3
    Color(0xff697279), // stroke-4
    Color(0xfff4f5f3), // text-1
    Color(0xffe1e4e1), // text-2
    Color(0xffc7ccc8), // text-3
    Color(0xffabb1ad), // text-4
    Color(0xfff2a66c), // accent
    Color(0xfff7bc8f), // accent-h
    Color.fromRGBO(242, 166, 108, 0.125), // accent-soft
    Color.fromRGBO(242, 166, 108, 0.5), // accent-line
    Color(0xff1f160f), // on-accent
    Color(0xffff9d94), // danger
    Color.fromRGBO(255, 157, 148, 0.12), // danger-soft
    Color(0xffeed08d), // warn
    Color(0xffa9dcc2), // success
    Color.fromRGBO(255, 255, 255, 0.07), // hover
    Color.fromRGBO(255, 255, 255, 0.12), // active
    Color(0xff303539), // head-bg
    Color(0xff32373b), // card-bg
    Color(0xff41484d), // card-stroke
  ],
  VectorTheme.light: [
    Color(0xfff4f2ee), // bg-0
    Color(0xfffaf9f6), // bg-1
    Color(0xffffffff), // bg-2
    Color(0xfff1efe9), // bg-3
    Color(0xffe8e5dd), // bg-4
    Color(0xffddd9cf), // bg-5
    Color(0xffe3e0d8), // stroke-1
    Color(0xffd5d1c6), // stroke-2
    Color(0xffc2bdaf), // stroke-3
    Color(0xffa49e8e), // stroke-4
    Color(0xff26221c), // text-1
    Color(0xff46413a), // text-2
    Color(0xff565148), // text-3
    Color(0xff6d675d), // text-4
    Color(0xff94470c), // accent
    Color(0xff803d09), // accent-h
    Color.fromRGBO(201, 118, 46, 0.14), // accent-soft
    Color.fromRGBO(201, 118, 46, 0.5), // accent-line
    Color(0xfffff7ef), // on-accent
    Color(0xffa32d25), // danger
    Color.fromRGBO(196, 78, 66, 0.12), // danger-soft
    Color(0xff825908), // warn
    Color(0xff286745), // success
    Color.fromRGBO(38, 34, 28, 0.05), // hover
    Color.fromRGBO(38, 34, 28, 0.1), // active
    Color(0xfff6f4f0), // head-bg
    Color(0xffffffff), // card-bg
    Color(0xffdfdbd2), // card-stroke
  ],
  VectorTheme.aura: [
    Color(0xff0f1017), // bg-0
    Color(0xff141523), // bg-1
    Color(0xff191a2b), // bg-2
    Color(0xff1f2133), // bg-3
    Color(0xff282a40), // bg-4
    Color(0xff333650), // bg-5
    Color(0xff232438), // stroke-1
    Color(0xff303252), // stroke-2
    Color(0xff41446e), // stroke-3
    Color(0xff575b8c), // stroke-4
    Color(0xffeef0ff), // text-1
    Color(0xffccd0ec), // text-2
    Color(0xffa6abd2), // text-3
    Color(0xff878db6), // text-4
    Color(0xfff2a66c), // accent
    Color(0xfff7bc8f), // accent-h
    Color.fromRGBO(242, 166, 108, 0.14), // accent-soft
    Color.fromRGBO(242, 166, 108, 0.5), // accent-line
    Color(0xff221507), // on-accent
    Color(0xfff28b82), // danger
    Color.fromRGBO(242, 139, 130, 0.13), // danger-soft
    Color(0xffe6c37a), // warn
    Color(0xff9ccfb6), // success
    Color.fromRGBO(164, 174, 255, 0.06), // hover
    Color.fromRGBO(164, 174, 255, 0.1), // active
    Color.fromRGBO(30, 32, 52, 0.72), // head-bg
    Color.fromRGBO(30, 32, 52, 0.55), // card-bg
    Color(0xff3a3d66), // card-stroke
  ],
};

extension VectorThemeColors on VectorTheme {
  Color color(VectorColor role) => _palettes[this]![role.index];
}

/// Warm surfaces are independent of project colours and status accents.
const _warm = <VectorTheme, Map<VectorColor, Color>>{
  VectorTheme.dark: {
    VectorColor.bg0: Color(0xff111010),
    VectorColor.bg1: Color(0xff161514),
    VectorColor.bg2: Color(0xff1c1b1a),
    VectorColor.bg3: Color(0xff222120),
    VectorColor.bg4: Color(0xff2c2a27),
    VectorColor.bg5: Color(0xff35322f),
    VectorColor.stroke1: Color(0xff282522),
    VectorColor.stroke2: Color(0xff34312d),
    VectorColor.stroke3: Color(0xff423e39),
    VectorColor.stroke4: Color(0xff56514b),
    VectorColor.text1: Color(0xfff0eae4),
    VectorColor.text2: Color(0xffd5cfc8),
    VectorColor.text3: Color(0xffb1aba5),
    VectorColor.text4: Color(0xff90877d),
    VectorColor.headBg: Color(0xff211e1b),
    VectorColor.cardBg: Color(0xff201d1b),
    VectorColor.cardStroke: Color(0xff302c28),
  },
  VectorTheme.mid: {
    VectorColor.bg0: Color(0xff252321),
    VectorColor.bg1: Color(0xff2c2926),
    VectorColor.bg2: Color(0xff34312e),
    VectorColor.bg3: Color(0xff3d3935),
    VectorColor.bg4: Color(0xff46413d),
    VectorColor.bg5: Color(0xff514b46),
    VectorColor.stroke1: Color(0xff383530),
    VectorColor.stroke2: Color(0xff45413c),
    VectorColor.stroke3: Color(0xff57514b),
    VectorColor.stroke4: Color(0xff716961),
    VectorColor.text1: Color(0xfff0e9df),
    VectorColor.text2: Color(0xffdfd7cb),
    VectorColor.text3: Color(0xffc8bfb3),
    VectorColor.text4: Color(0xffb0a79b),
    VectorColor.headBg: Color(0xff35312e),
    VectorColor.cardBg: Color(0xff37332f),
    VectorColor.cardStroke: Color(0xff48423d),
  },
  VectorTheme.light: {
    VectorColor.bg0: Color(0xfff4efe6),
    VectorColor.bg1: Color(0xfffaf5eb),
    VectorColor.bg2: Color(0xfffdf9f1),
    VectorColor.bg3: Color(0xfff0eae0),
    VectorColor.bg4: Color(0xffe8e0d4),
    VectorColor.bg5: Color(0xffded5c7),
    VectorColor.stroke1: Color(0xffe2dace),
    VectorColor.stroke2: Color(0xffd5cbbb),
    VectorColor.stroke3: Color(0xffc4b8a7),
    VectorColor.stroke4: Color(0xffa79a87),
    VectorColor.text1: Color(0xff2b251e),
    VectorColor.text2: Color(0xff4a4238),
    VectorColor.text3: Color(0xff584f44),
    VectorColor.text4: Color(0xff685e51),
    VectorColor.headBg: Color(0xfff6f0e7),
    VectorColor.cardBg: Color(0xfffdf9f1),
    VectorColor.cardStroke: Color(0xffdfd5c7),
  },
};

enum ContentWidth { standard, compact, full }

@immutable
class VectorAppearance {
  const VectorAppearance({
    this.english = false,
    this.separateTasks = false,
    this.explicitList = false,
    this.compactTabs = false,
    this.alwaysAdd = false,
    this.primaryWidth = 280,
    this.secondaryWidth = 240,
    this.chatHidden = false,
    this.projectsList,
    this.notesHidden = false,
    this.personalHidden = false,
    this.theme = VectorTheme.dark,
    this.warm = true,
    this.contrast = false,
    this.compact = false,
    this.scale = 100,
    this.tintedGroups = false,
    this.width = ContentWidth.standard,
    this.noteWidth = ContentWidth.full,
  });

  final bool english;
  final bool separateTasks;
  // An explicit choice of continuous rows takes priority over legacy per-tab cards.
  final bool explicitList;
  final bool compactTabs;
  final bool alwaysAdd;
  final int primaryWidth;
  final int secondaryWidth;
  final bool chatHidden;
  final bool? projectsList;
  final bool notesHidden;
  final bool personalHidden;
  final VectorTheme theme;
  static const scales = [80, 90, 100, 110, 125, 140, 150];
  final int scale;
  final bool warm, contrast, compact, tintedGroups;
  final ContentWidth width, noteWidth;

  factory VectorAppearance.decode(Object? raw) {
    if (raw is! Map) return const VectorAppearance();
    return VectorAppearance(
      english: raw['english'] == true,
      separateTasks: raw['separateTasks'] == true,
      explicitList: raw['separateTasks'] == false,
      compactTabs: raw['compactTabs'] == true,
      alwaysAdd: raw['alwaysAdd'] == true,
      primaryWidth: raw['primaryWidth'] is int
          ? (raw['primaryWidth'] as int).clamp(204, 420)
          : 280,
      secondaryWidth: raw['secondaryWidth'] is int
          ? (raw['secondaryWidth'] as int).clamp(204, 420)
          : 240,
      chatHidden: raw['chatHidden'] == true,
      projectsList: raw['projectsList'] is bool ? raw['projectsList'] : null,
      notesHidden: raw['notesHidden'] == true,
      personalHidden: raw['personalHidden'] == true,
      theme:
          VectorTheme.values.where((v) => v.name == raw['theme']).firstOrNull ??
          VectorTheme.dark,
      warm: raw['warm'] != false,
      contrast: raw['contrast'] == true,
      compact: raw['compact'] == true,
      scale: scales.where((n) => n == raw['scale']).firstOrNull ?? 100,
      tintedGroups: raw['groups'] == 'tinted',
      noteWidth:
          ContentWidth.values
              .where((v) => v.name == raw['noteWidth'])
              .firstOrNull ??
          ContentWidth.full,
      width:
          ContentWidth.values
              .where((v) => v.name == raw['width'])
              .firstOrNull ??
          ContentWidth.standard,
    );
  }

  Map<String, dynamic> encode() => {
    if (english != false) 'english': english,
    if (separateTasks || explicitList) 'separateTasks': separateTasks,
    if (compactTabs != false) 'compactTabs': compactTabs,
    if (alwaysAdd != false) 'alwaysAdd': alwaysAdd,
    if (primaryWidth != 280) 'primaryWidth': primaryWidth,
    if (secondaryWidth != 240) 'secondaryWidth': secondaryWidth,
    if (chatHidden != false) 'chatHidden': chatHidden,
    if (projectsList != null) 'projectsList': projectsList,
    if (notesHidden != false) 'notesHidden': notesHidden,
    if (personalHidden != false) 'personalHidden': personalHidden,
    if (theme != VectorTheme.dark) 'theme': theme.name,
    if (!warm) 'warm': false,
    if (contrast) 'contrast': true,
    if (compact) 'compact': true,
    if (scale != 100) 'scale': scale,
    if (tintedGroups) 'groups': 'tinted',
    if (noteWidth != ContentWidth.full) 'noteWidth': noteWidth.name,
    if (width != ContentWidth.standard) 'width': width.name,
  };

  VectorAppearance copyWith({
    bool? english,
    bool? separateTasks,
    bool? compactTabs,
    bool? alwaysAdd,
    int? primaryWidth,
    int? secondaryWidth,
    bool? chatHidden,
    bool? projectsList,
    bool? notesHidden,
    bool? personalHidden,
    VectorTheme? theme,
    bool? warm,
    bool? contrast,
    bool? compact,
    int? scale,
    bool? tintedGroups,
    ContentWidth? width,
    ContentWidth? noteWidth,
  }) => VectorAppearance(
    english: english ?? this.english,
    separateTasks: separateTasks ?? this.separateTasks,
    explicitList: separateTasks == null ? explicitList : !separateTasks,
    compactTabs: compactTabs ?? this.compactTabs,
    alwaysAdd: alwaysAdd ?? this.alwaysAdd,
    primaryWidth: primaryWidth ?? this.primaryWidth,
    secondaryWidth: secondaryWidth ?? this.secondaryWidth,
    chatHidden: chatHidden ?? this.chatHidden,
    projectsList: projectsList ?? this.projectsList,
    notesHidden: notesHidden ?? this.notesHidden,
    personalHidden: personalHidden ?? this.personalHidden,
    theme: theme ?? this.theme,
    warm: warm ?? this.warm,
    contrast: contrast ?? this.contrast,
    compact: compact ?? this.compact,
    scale: scale ?? this.scale,
    tintedGroups: tintedGroups ?? this.tintedGroups,
    width: width ?? this.width,
    noteWidth: noteWidth ?? this.noteWidth,
  );

  bool get light => theme == VectorTheme.light;
  double listWidth(double standard) => switch (width) {
    ContentWidth.standard => standard,
    ContentWidth.compact => 820,
    ContentWidth.full => double.infinity,
  };

  double get editorWidth => switch (noteWidth) {
    ContentWidth.compact => 680,
    ContentWidth.standard => 900,
    ContentWidth.full => double.infinity,
  };

  Color _base(VectorColor role) =>
      (warm ? (_warm[theme]?[role]) : null) ?? theme.color(role);

  Color color(VectorColor role) {
    if (!contrast) return _base(role);
    return _base(switch (role) {
      VectorColor.text2 => VectorColor.text1,
      VectorColor.text3 => VectorColor.text2,
      VectorColor.text4 => VectorColor.text3,
      VectorColor.stroke1 => VectorColor.stroke2,
      VectorColor.stroke2 || VectorColor.cardStroke => VectorColor.stroke3,
      VectorColor.stroke3 => VectorColor.stroke4,
      _ => role,
    });
  }

  Color get sidebar => theme == VectorTheme.dark
      ? (warm ? const Color(0xff181716) : const Color(0xff161616))
      : color(VectorColor.bg1);

  Color chrome(VectorColor role) => role == VectorColor.accentSoft
      ? color(role).withValues(alpha: contrast ? .16 : .08)
      : color(role);

  @override
  bool operator ==(Object other) =>
      other is VectorAppearance &&
      english == other.english &&
      separateTasks == other.separateTasks &&
      explicitList == other.explicitList &&
      compactTabs == other.compactTabs &&
      alwaysAdd == other.alwaysAdd &&
      primaryWidth == other.primaryWidth &&
      secondaryWidth == other.secondaryWidth &&
      chatHidden == other.chatHidden &&
      projectsList == other.projectsList &&
      notesHidden == other.notesHidden &&
      personalHidden == other.personalHidden &&
      theme == other.theme &&
      warm == other.warm &&
      contrast == other.contrast &&
      compact == other.compact &&
      scale == other.scale &&
      tintedGroups == other.tintedGroups &&
      width == other.width &&
      noteWidth == other.noteWidth;

  @override
  int get hashCode => Object.hash(
    english,
    separateTasks,
    explicitList,
    compactTabs,
    alwaysAdd,
    primaryWidth,
    secondaryWidth,
    chatHidden,
    projectsList,
    notesHidden,
    personalHidden,
    theme,
    warm,
    contrast,
    compact,
    scale,
    tintedGroups,
    width,
    noteWidth,
  );
}

/// Above the navigator so dialogs, menus and kept-alive tabs see the same palette.
class AppearanceScope extends InheritedWidget {
  const AppearanceScope({
    super.key,
    required this.value,
    this.update,
    required super.child,
  });
  final VectorAppearance value;
  final Future<void> Function(VectorAppearance Function(VectorAppearance))?
  update;
  @override
  bool updateShouldNotify(AppearanceScope oldWidget) =>
      value != oldWidget.value;
}

extension VectorColors on BuildContext {
  Future<void> changeLook(
    VectorAppearance Function(VectorAppearance) change,
  ) async {
    await getInheritedWidgetOfExactType<AppearanceScope>()?.update?.call(
      change,
    );
  }

  String ui(String label) =>
      appearance.english ? _english[label] ?? label : label;
  VectorAppearance get appearance =>
      dependOnInheritedWidgetOfExactType<AppearanceScope>()?.value ??
      const VectorAppearance(warm: false);
}

const _english = <String, String>{
  'Обзор': 'Overview',
  'Рабочая зона': 'Workspace',
  'Проекты': 'Projects',
  'Проект': 'Project',
  'Этапы': 'Stages',
  'Этап': 'Stage',
  'Задачи': 'Tasks',
  'Заметки': 'Notes',
  'Заметка': 'Note',
  'Лаборатория': 'Lab',
  'Все задачи': 'All tasks',
  'Общие': 'General',
  'Все': 'All',
  'Список': 'List',
  'Доска': 'Board',
  'Календарь': 'Calendar',
  'Чат': 'Chat',
  'Дневник': 'Journal',
  'ИИ': 'AI',
  'Настройки': 'Settings',
  'Приоритеты': 'Priorities',
  'Органайзер': 'Organizer',
  'Глобальное планирование': 'Planning',
  'Личные задачи': 'Personal tasks',
  'Дом': 'Home',
  'События': 'Events',
  'Мои вкладки': 'My tabs',
  'Вкладка': 'Tab',
  'Чат проекта': 'Project chat',
  'Календарь проекта': 'Project calendar',
  'Добавить задачу': 'Add task',
  'Выполнено': 'Completed',
  'Сегодня': 'Today',
  'Завтра': 'Tomorrow',
  'Срок': 'Due date',
  'Все исполнители': 'All assignees',
  'Материалы': 'Materials',
  'Файлы': 'Files',
  'Сообщения': 'Messages',
  'Общий чат': 'General chat',
  'Рабочее пространство': 'Workspace',
  'Личные сообщения': 'Direct messages',
  'Каналы': 'Channels',
  'Поиск': 'Search',
  'Сохранить': 'Save',
  'Папка': 'Folder',
  'Закрыть': 'Close',
  'Переименовать': 'Rename',
  'Удалить': 'Delete',
  'Новая заметка': 'New note',
  'Новая папка': 'New folder',
  'Название': 'Title',
  'Предпросмотр': 'Preview',
  'Отмена': 'Cancel',
  'Применить': 'Apply',
  'Настройки интерфейса': 'Appearance',
  'Карта связей': 'Link graph',
  'Скрыть дерево': 'Hide tree',
  'Показать дерево': 'Show tree',
  'Быстрые ссылки': 'Quick links',
  'Редактировать': 'Edit',
  'Действия': 'Actions',
  'Без срока': 'No due date',
  'В задачу': 'Create task',
  'Планирование': 'Planning',
  'Скрытые': 'Hidden',
  'Архив': 'Archive',
  'Плашки': 'Cards',
  'По датам': 'By date',
  'По важности': 'By priority',
  'Рабочая область': 'Workspace',
  'Выполнено сегодня': 'Done today',
  'Просрочено': 'Overdue',
  'На неделе': 'This week',
  'Дальше': 'Later',
  'Важно': 'Important',
};
