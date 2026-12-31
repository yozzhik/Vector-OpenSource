import 'dart:io';

import 'package:vector/shared/vector_motion.dart';
import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';
import 'package:vector/shared/vector_dialog.dart';

import '../../app/app_page.dart';
import '../tasks/task_appearance.dart';
import 'interface_settings.dart';

import '../projects/task_columns.dart';
import '../tabs/custom_tabs.dart' show tabIcons, tabTypes;
import '../../shared/vector_palette.dart';
import '../../shared/vector_icon.dart';
import '../../data/workspace_store.dart';
import '../../data/project_package.dart';

part 'project_transfer.dart';

class DataSettings extends StatefulWidget {
  const DataSettings({super.key, required this.store, this.onChanged});
  final WorkspaceStore store;
  final VoidCallback? onChanged;

  @override
  State<DataSettings> createState() => _DataSettingsState();
}

class _DataSettingsState extends State<DataSettings> {
  static const _json = XTypeGroup(label: 'JSON', extensions: ['json']);
  bool _busy = false;
  bool _projectOperation = false;
  bool _savingPreference = false;
  final _sidebarAnchor = GlobalKey(),
      _shareAnchor = GlobalKey(),
      _backupAnchor = GlobalKey(),
      _statsAnchor = GlobalKey();
  String? _appearanceError;
  String? _interfaceError;

  bool _canUndoImport = false;
  String? _message;
  bool _failed = false;
  static const _main = [
    AppPage.mine,
    AppPage.knowledge,
    AppPage.planning,
    AppPage.chat,
    AppPage.ai,
    AppPage.diary,
    AppPage.projects,
  ];
  static const _organizer = [
    AppPage.personal,
    AppPage.home,
    AppPage.events,
    AppPage.focus,
  ];
  String? _visibilityError;

  Future<void> _run(Future<void> Function() action, String failure) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _projectOperation = false;
      _message = null;
      _failed = false;
    });
    try {
      await action();
    } on TransferError catch (e) {
      _failed = true;
      _message = e.message;
    } catch (_) {
      _failed = true;
      _message = failure;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final location = await getSaveLocation(
      acceptedTypeGroups: [_json],
      suggestedName: 'vector-backup-$day.json',
    );
    if (location == null) return;
    if (!location.path.toLowerCase().endsWith('.json')) {
      throw const TransferError(
        'Личная резервная копия должна иметь расширение .json.',
      );
    }
    await widget.store.exportFile(File(location.path));
    _message = 'Резервная копия сохранена файлом';
  }

  Future<void> _import() async {
    final selected = await openFile(acceptedTypeGroups: [_json]);
    if (selected == null || !mounted) return;
    if (selected.path.toLowerCase().endsWith('.vproject')) {
      throw const TransferError(
        'Это файл проекта. Используйте «Добавить проект».',
      );
    }
    final confirm = await showVectorDialog<bool>(
      context: context,
      builder: (context) => VectorDialog(
        title: const Text('Загрузить резервную копию?'),
        content: Text(
          'Файл «${selected.name}» заменит текущие данные. Предыдущую версию можно будет восстановить. Локальные черновики при замене удаляются без возврата.',
        ),
        destructive: true,
        confirmLabel: 'Загрузить',
        onConfirm: () => Navigator.pop(context, true),
      ),
    );
    if (confirm != true || !mounted) return;
    final prior = widget.store.document.encode();
    await widget.store.importFile(File(selected.path));
    if (mounted) widget.onChanged?.call();
    _canUndoImport = prior != widget.store.document.encode();
    _message = 'Данные загружены из файла';
  }

  Future<void> _applyAppearance(TaskAppearance value) => _savePreference(
    () => widget.store.saveTaskAppearance(value.encode()),
    (message) => _appearanceError = message,
    'Не удалось сохранить вид задач. Повторите попытку.',
  );

  Future<void> _show(String? id, {bool visible = true}) => _savePreference(
    () => id == null
        ? widget.store.changeSidebar((hidden) => hidden.clear())
        : widget.store.setSidebarVisible(id, visible),
    (message) => _visibilityError = message,
    'Не удалось сохранить видимость. Повторите попытку.',
  );

  Future<void> _savePreference(
    Future<void> Function() write,
    ValueChanged<String?> showError,
    String failure,
  ) async {
    if (_busy) return;
    // The user can leave Settings before the atomic write completes.
    final notify = widget.onChanged;
    setState(() {
      _busy = true;
      _savingPreference = true;
      showError(null);
    });
    try {
      await write();
      notify?.call();
    } catch (_) {
      showError(failure);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _savingPreference = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.store.document.data;
    final projects = data['projects'] as List;
    final tasks = data['tasks'] as List;
    final done = tasks.where((t) => t['status'] == 'done').length;
    final hidden = widget.store.hiddenSidebar;
    final tabs = (data['customTabs'] as List)
        .whereType<Map>()
        .where((tab) => tab['id'] is String)
        .toList();
    final group = data['customTabGroupTitle']?.toString() ?? 'Мои вкладки';
    final stats = {
      'Проекты': projects.length,
      'Открытые дела': tasks.length - done,
      'Выполнено': done,
      'Заметки': projects.fold<int>(
        0,
        (n, p) => n + (p['notes'] as List).length,
      ),
      'События': (data['events'] as List).length,
      'Сообщения': (data['chat'] as List).length,
    };
    final c = context.appearance.color;
    final muted = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: c(VectorColor.text3),
    );
    Widget feedback() => !_savingPreference && (_busy || _message != null)
        ? Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _busy ? 'Выполняется операция…' : _message!,
                style: muted.copyWith(
                  color: c(_failed ? VectorColor.danger : VectorColor.text2),
                ),
              ),
            ),
          )
        : const SizedBox.shrink();
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 26, bottom: 8),
      child: LayoutBuilder(
        builder: (_, box) => Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .85),
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(child: Divider(color: c(VectorColor.stroke2))),
          ],
        ),
      ),
    );
    Widget section(String id, String title, IconData icon, [String? type]) {
      final shown = !hidden.contains(id);
      return Semantics(
        key: ValueKey('sidebar-$id'),
        toggled: shown,
        enabled: !_busy,
        child: InkWell(
          onTap: () => _show(id, visible: !shown),
          borderRadius: BorderRadius.circular(5),
          focusColor: c(VectorColor.accentSoft),
          hoverColor: c(VectorColor.hover),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              children: [
                VectorIcon(
                  icon,
                  size: 16,
                  color: c(shown ? VectorColor.text2 : VectorColor.text3),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Tooltip(
                    message: title,
                    excludeFromSemantics: true,
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        color: c(shown ? VectorColor.text1 : VectorColor.text3),
                      ),
                    ),
                  ),
                ),
                if (type != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, right: 12),
                    child: Text(type, style: muted.copyWith(fontSize: 12)),
                  ),
                const SizedBox(width: 8),
                Container(
                  alignment: shown
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  width: 30,
                  height: 16,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: c(shown ? VectorColor.accent : VectorColor.stroke4),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c(
                        shown ? VectorColor.onAccent : VectorColor.text1,
                      ),
                    ),
                    child: const SizedBox.square(dimension: 10),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final content = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: LayoutBuilder(
            builder: (_, bounds) {
              final paired = bounds.maxWidth >= 550;
              Widget groupTitle(String name) => Padding(
                padding: const EdgeInsets.only(left: 8, top: 14, bottom: 3),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted.copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
              Widget block(String label, List<AppPage> pages) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  groupTitle(label),
                  for (final page in pages)
                    section(page.name, page.title, page.icon),
                ],
              );
              final reset = TextButton.icon(
                key: const ValueKey('sidebar-reset'),
                style: vectorActionStyle(appearance: context.appearance),
                onPressed: hidden.isEmpty ? null : () => _show(null),
                icon: const VectorIcon(Icons.restore, size: 16),
                label: const Text('По умолчанию'),
              );
              final columns = bounds.maxWidth >= 676
                  ? 6
                  : bounds.maxWidth >= 340
                  ? 3
                  : 2;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: WorkspaceTitle(
                          context.ui('Настройки'),
                          Icons.settings_outlined,
                        ),
                      ),
                      PopupMenuButton<GlobalKey>(
                        popUpAnimationStyle: VectorMotion.menu(context),
                        clipBehavior: Clip.antiAlias,
                        key: const ValueKey('settings-jump'),
                        tooltip: context.ui('Перейти к разделу'),
                        onSelected: (key) {
                          final anchor = key.currentContext;
                          if (anchor != null) {
                            Scrollable.ensureVisible(
                              anchor,
                              alignment: .03,
                              duration: MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : const Duration(milliseconds: 180),
                            );
                          }
                        },
                        itemBuilder: (_) => [
                          for (final (anchor, title) in [
                            (_sidebarAnchor, 'Боковая панель'),
                            (_shareAnchor, 'Обмен проектом'),
                            (_backupAnchor, 'Резервная копия для себя'),
                            (_statsAnchor, 'Данные'),
                          ])
                            PopupMenuItem(
                              value: anchor,
                              child: Text(context.ui(title)),
                            ),
                        ],
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              Text(
                                context.ui('Разделы'),
                                style: const TextStyle(fontSize: 13),
                              ),
                              const SizedBox(width: 5),
                              const VectorIcon(Icons.expand_more, size: 16),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: InterfaceSettings(
                      value: VectorAppearance.decode(
                        widget.store.appearanceData,
                      ),
                      error: _interfaceError,
                      tasks: TaskAppearance.read(widget.store),
                      onTasks: _applyAppearance,
                      onChanged: (value) => _savePreference(
                        () => widget.store.saveAppearance(value.encode()),
                        (message) => _interfaceError = message,
                        'Не удалось сохранить оформление. Повторите попытку.',
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),

                  const SizedBox(height: 12),
                  TaskColumnSettings(
                    store: widget.store,
                    onSave: (value) => _savePreference(
                      () => widget.store.saveTaskColumnRatio(value),
                      (message) => _appearanceError = message,
                      'Не удалось сохранить ширину. Повторите изменение.',
                    ),
                  ),
                  if (_appearanceError != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _appearanceError!,
                        style: muted.copyWith(color: c(VectorColor.danger)),
                      ),
                    ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: KeyedSubtree(
                          key: _sidebarAnchor,
                          child: const WorkspaceTitle(
                            'Боковая панель',
                            Icons.vertical_split,
                            small: true,
                          ),
                        ),
                      ),
                      if (bounds.maxWidth >= 320) reset,
                    ],
                  ),
                  if (bounds.maxWidth < 320) reset,
                  const SizedBox(height: 4),
                  Text(
                    'Только для вашего профиля в этом пространстве. Скрытие не удаляет данные и не закрывает вкладки.',
                    style: muted,
                  ),
                  if (_visibilityError != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _visibilityError!,
                        style: muted.copyWith(color: c(VectorColor.danger)),
                      ),
                    ),
                  if (paired)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: block('Разделы', _main)),
                        const SizedBox(width: 32),
                        Expanded(child: block('Органайзер', _organizer)),
                      ],
                    )
                  else ...[
                    block('Разделы', _main),
                    block('Органайзер', _organizer),
                  ],
                  if (tabs.isNotEmpty) ...[
                    groupTitle(group),
                    for (final t in tabs)
                      section(
                        'tab:${t['id']}',
                        t['title']?.toString() ?? 'Без названия',
                        tabIcons[t['type']] ?? Icons.tab,
                        tabTypes[t['type']] ?? 'Вкладка',
                      ),
                  ],
                  KeyedSubtree(
                    key: _shareAnchor,
                    child: heading('Обмен проектом'),
                  ),
                  Text(
                    'Один проект · этапы, группы и задачи без заметок, файлов, участников и настроек.',
                    style: muted,
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      TextButton.icon(
                        style: vectorActionStyle(
                          appearance: context.appearance,
                          primary: true,
                        ),
                        onPressed: _busy
                            ? null
                            : () => _run(
                                _shareProject,
                                'Не удалось сохранить проект. Проверьте путь и доступ.',
                              ),
                        icon: const VectorIcon(
                          Icons.download_outlined,
                          size: 16,
                        ),
                        label: const Text('Экспорт выбранного проекта'),
                      ),
                      TextButton.icon(
                        style: vectorActionStyle(
                          appearance: context.appearance,
                        ),
                        onPressed: _busy
                            ? null
                            : () => _run(
                                _addProject,
                                'Не удалось прочитать или добавить проект. Данные не изменены.',
                              ),
                        icon: const VectorIcon(Icons.upload_outlined, size: 16),
                        label: const Text('Добавить проект'),
                      ),
                    ],
                  ),
                  if (_projectOperation) feedback(),
                  KeyedSubtree(
                    key: _backupAnchor,
                    child: heading('Резервная копия для себя'),
                  ),
                  Text(
                    'Все пространства, настройки и личный дневник с файлами, включая архив. JSON не зашифрован. Импорт заменит текущие данные. Локальные черновики защищены учётной записью Windows, доступны до 7 дней и не входят в экспорт.',
                    style: muted,
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      TextButton.icon(
                        style: vectorActionStyle(
                          appearance: context.appearance,
                        ),
                        onPressed: _busy
                            ? null
                            : () => _run(
                                _export,
                                'Не удалось записать копию. Проверьте доступ к папке.',
                              ),
                        icon: const VectorIcon(
                          Icons.download_outlined,
                          size: 16,
                        ),
                        label: const Text('Экспорт в файл'),
                      ),
                      TextButton.icon(
                        style: vectorActionStyle(
                          appearance: context.appearance,
                        ),
                        onPressed: _busy
                            ? null
                            : () => _run(
                                _import,
                                'Не удалось загрузить копию. Проверьте формат JSON и доступ к файлу.',
                              ),
                        icon: const VectorIcon(Icons.upload_outlined, size: 16),
                        label: const Text('Импорт из файла'),
                      ),
                      if (_canUndoImport)
                        TextButton(
                          style: vectorActionStyle(
                            appearance: context.appearance,
                          ),
                          onPressed: _busy
                              ? null
                              : () => _run(() async {
                                  await widget.store.undo();
                                  if (mounted) widget.onChanged?.call();
                                  _canUndoImport = false;
                                  _message = 'Импорт отменён';
                                }, 'Не удалось восстановить предыдущую копию.'),
                          child: const Text('Отменить импорт'),
                        ),
                    ],
                  ),
                  if (!_projectOperation) feedback(),
                  KeyedSubtree(key: _statsAnchor, child: heading('Данные')),
                  Wrap(
                    runSpacing: 10,
                    children: [
                      for (final stat in stats.entries)
                        SizedBox(
                          width: bounds.maxWidth / columns,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${stat.value}',
                                style: const TextStyle(
                                  fontSize: 19,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(stat.key, style: muted),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: content,
    );
  }
}
