import 'package:material_ui/material_ui.dart';

import '../../shared/vector_palette.dart';
import '../../shared/vector_tab.dart';
import '../../shared/vector_icon.dart';
import '../tasks/task_appearance.dart';

typedef _Option = (String, String, bool, VoidCallback);

class InterfaceSettings extends StatelessWidget {
  const InterfaceSettings({
    super.key,
    required this.value,
    required this.onChanged,
    required this.tasks,
    required this.onTasks,
    this.error,
  });
  final VectorAppearance value;
  final ValueChanged<VectorAppearance> onChanged;
  final TaskAppearance tasks;
  final Future<void> Function(TaskAppearance) onTasks;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    final v = value;
    String tr(String ru, String en) => v.english ? en : ru;
    Widget title(String name) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 9),
      child: Text(
        name,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    );
    Widget option(_Option row, {Widget? swatch}) {
      final (id, label, on, tap) = row;
      final text = Text(
        label,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          fontWeight: on ? FontWeight.w600 : FontWeight.w400,
        ),
      );
      return Semantics(
        selected: on,
        child: TextButton(
          key: ValueKey('appearance-$id'),
          onPressed: tap,
          style: ButtonStyle(
            minimumSize: WidgetStatePropertyAll(
              Size(0, swatch == null ? 32 : 84),
            ),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: WidgetStatePropertyAll(
              EdgeInsets.all(swatch == null ? 4 : 9),
            ),
            backgroundColor: WidgetStatePropertyAll(
              c(
                swatch != null
                    ? VectorColor.bg2
                    : on
                    ? VectorColor.bg4
                    : VectorColor.bg2,
              ),
            ),
            foregroundColor: WidgetStatePropertyAll(
              c(on ? VectorColor.text1 : VectorColor.text2),
            ),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(swatch == null ? 6 : 10),
              ),
            ),
            side: WidgetStateProperty.resolveWith(
              (states) => BorderSide(
                color:
                    states.contains(WidgetState.focused) || swatch != null && on
                    ? c(VectorColor.accent)
                    : swatch != null
                    ? c(VectorColor.stroke3)
                    : Colors.transparent,
                width: states.contains(WidgetState.focused) ? 2 : 1,
              ),
            ),
          ),
          child: swatch == null
              ? text
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    swatch,
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        text,
                        if (id == 'mid' && !v.english)
                          Text(
                            'Графит',
                            style: TextStyle(
                              fontSize: 12,
                              color: c(VectorColor.text3),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
        ),
      );
    }

    Widget group(String label, List<_Option> items) => Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 13, color: c(VectorColor.text2)),
                ),
              ),
              if (items.first.$1 == 'scale-80')
                IconButton(
                  tooltip: tr(
                    'Сбросить масштаб (Ctrl+0)',
                    'Reset scale (Ctrl+0)',
                  ),
                  constraints: const BoxConstraints.tightFor(
                    width: 26,
                    height: 20,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: v.scale == 100
                      ? null
                      : () => onChanged(v.copyWith(scale: 100)),
                  icon: const VectorIcon(Icons.restore, size: 16),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: c(VectorColor.bg2),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: c(VectorColor.stroke2)),
            ),
            child: LayoutBuilder(
              builder: (_, box) {
                final n = box.maxWidth < 320 && items.length > 4
                    ? 4
                    : items.length;
                return Column(
                  children: [
                    for (var i = 0; i < items.length; i += n)
                      Row(
                        children: [
                          for (final item in items.skip(i).take(n))
                            Expanded(child: option(item)),
                        ],
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
    Widget pair(Widget a, Widget b) => LayoutBuilder(
      builder: (_, box) =>
          box.maxWidth < 668 * MediaQuery.textScalerOf(context).scale(1)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [a, b],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: a),
                const SizedBox(width: 24),
                Expanded(child: b),
              ],
            ),
    );
    _Option choice(String id, String label, bool on, VectorAppearance next) =>
        (id, label, on, () => onChanged(next));
    Widget theme(VectorTheme theme) {
      final look = v.copyWith(theme: theme);
      final colors = look.color;
      return option(
        choice(
          theme.name,
          switch (theme) {
            VectorTheme.dark => tr('Тёмная', 'Dark'),
            VectorTheme.mid => tr('Средняя', 'Medium'),
            VectorTheme.light => tr('Светлая', 'Light'),
            VectorTheme.aura => 'Aura',
          },
          v.theme == theme,
          look,
        ),
        swatch: Container(
          height: 48,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors(VectorColor.bg0),
            border: Border.all(color: colors(VectorColor.stroke2)),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Flexible(
                child: ColoredBox(
                  color: look.sidebar,
                  child: const SizedBox.expand(),
                ),
              ),
              Expanded(
                flex: 3,
                child: Container(
                  margin: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: colors(VectorColor.bg2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Внешний вид', 'Appearance'),
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
        ),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Text(error!, style: TextStyle(color: c(VectorColor.danger))),
          ),
        title(tr('Интерфейс', 'Interface')),
        LayoutBuilder(
          builder: (_, box) {
            final n = box.maxWidth >= 536 ? 4 : 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final t in VectorTheme.values)
                  SizedBox(
                    width: (box.maxWidth - (n - 1) * 10) / n,
                    child: theme(t),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        pair(
          group(tr('Язык интерфейса', 'Interface language'), [
            choice('en', 'English', v.english, v.copyWith(english: true)),
            choice('ru', 'Русский', !v.english, v.copyWith(english: false)),
          ]),
          group(tr('Масштаб интерфейса', 'Interface scale'), [
            for (final n in VectorAppearance.scales)
              choice('scale-$n', '$n%', v.scale == n, v.copyWith(scale: n)),
          ]),
        ),
        pair(
          group(tr('Теплота интерфейса', 'Color temperature'), [
            choice(
              'neutral',
              tr('Нейтральная', 'Neutral'),
              !v.warm,
              v.copyWith(warm: false),
            ),
            choice(
              'warm',
              tr('Тёплая', 'Warm'),
              v.warm,
              v.copyWith(warm: true),
            ),
          ]),
          MediaQuery.highContrastOf(context)
              ? Text(
                  tr(
                    'Контраст повышен системой',
                    'System high contrast is enabled',
                  ),
                )
              : group(tr('Контраст текста', 'Text contrast'), [
                  choice(
                    'normal',
                    tr('Стандартный', 'Standard'),
                    !v.contrast,
                    v.copyWith(contrast: false),
                  ),
                  choice(
                    'high',
                    tr('Повышенный', 'High'),
                    v.contrast,
                    v.copyWith(contrast: true),
                  ),
                ]),
        ),

        pair(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title(tr('Рабочая область', 'Workspace')),
              group(tr('Ширина текста заметок', 'Note width'), [
                for (final w in [
                  ContentWidth.compact,
                  ContentWidth.standard,
                  ContentWidth.full,
                ])
                  choice(
                    'note-${w.name}',
                    [
                      tr('Стандартная', 'Standard'),
                      tr('Компактная', 'Compact'),
                      tr('На всю ширину', 'Full width'),
                    ][w.index],
                    v.noteWidth == w,
                    v.copyWith(noteWidth: w),
                  ),
              ]),
              group(tr('Ширина рабочей области', 'Content width'), [
                for (final w in [
                  ContentWidth.full,
                  ContentWidth.standard,
                  ContentWidth.compact,
                ])
                  choice(
                    'width-${w.name}',
                    [
                      tr('Авто', 'Auto'),
                      tr('Компактная', 'Compact'),
                      tr('На всю ширину', 'Full width'),
                    ][w.index],
                    v.width == w,
                    v.copyWith(width: w),
                  ),
              ]),
              group(tr('Стиль вложенных вкладок', 'Nested tabs'), [
                choice(
                  'built-in',
                  tr('Встроенные вкладки', 'Connected'),
                  !v.compactTabs,
                  v.copyWith(compactTabs: false),
                ),
                choice(
                  'pills',
                  tr('Компактный стиль', 'Compact'),
                  v.compactTabs,
                  v.copyWith(compactTabs: true),
                ),
              ]),
              group(tr('Кнопки добавления', 'Add buttons'), [
                choice(
                  'hover',
                  tr('При наведении', 'On hover'),
                  !v.alwaysAdd,
                  v.copyWith(alwaysAdd: false),
                ),
                choice(
                  'always',
                  tr('Всегда видны', 'Always visible'),
                  v.alwaysAdd,
                  v.copyWith(alwaysAdd: true),
                ),
              ]),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title(tr('Список задач', 'Task list')),
              group(tr('Стиль задач', 'Task style'), [
                choice(
                  'tiles',
                  tr('Отдельные плашки', 'Cards'),
                  v.separateTasks,
                  v.copyWith(separateTasks: true),
                ),
                choice(
                  'list',
                  tr('Единый список', 'Continuous'),
                  !v.separateTasks,
                  v.copyWith(separateTasks: false),
                ),
              ]),
              group(tr('Отображение сроков', 'Due dates'), [
                for (final d in [false, true])
                  (
                    'due-$d',
                    d
                        ? tr('Две строки', 'Two lines')
                        : tr('Одна строка', 'Single line'),
                    d == tasks.detailed,
                    () => onTasks(
                      TaskAppearance(detailed: d, lines: tasks.lines),
                    ),
                  ),
              ]),
              group(tr('Разделители задач', 'Row dividers'), [
                for (final l in [null, true, false])
                  (
                    'line-$l',
                    l == null
                        ? tr('Авто', 'Auto')
                        : l
                        ? tr('Вкл.', 'Show')
                        : tr('Выкл.', 'Hide'),
                    l == tasks.lines,
                    () => onTasks(
                      TaskAppearance(detailed: tasks.detailed, lines: l),
                    ),
                  ),
              ]),
              group(tr('Плотность', 'Density'), [
                choice(
                  'regular',
                  tr('Обычная', 'Standard'),
                  !v.compact,
                  v.copyWith(compact: false),
                ),
                choice(
                  'compact',
                  tr('Компактная', 'Compact'),
                  v.compact,
                  v.copyWith(compact: true),
                ),
              ]),
            ],
          ),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            title(tr('Предпросмотр', 'Preview')),
            TextButton(
              key: const ValueKey('task-appearance-reset'),
              onPressed: () async {
                await onTasks(const TaskAppearance());
                if (!context.mounted) return;
                onChanged(
                  v.copyWith(
                    separateTasks: false,
                    compactTabs: false,
                    alwaysAdd: false,
                    width: ContentWidth.standard,
                    noteWidth: ContentWidth.full,
                    compact: false,
                    tintedGroups: false,
                  ),
                );
              },
              child: Text(
                tr('Сбросить доп. настройки', 'Reset list and workspace'),
              ),
            ),
          ],
        ),
        _Sample(v, tasks),
        const SizedBox(height: 14),
        pair(
          group(tr('Оформление групп', 'Group style'), [
            choice(
              'plain',
              tr('Нейтральное', 'Plain'),
              !v.tintedGroups,
              v.copyWith(tintedGroups: false),
            ),
            choice(
              'tinted',
              tr('Цветное', 'Tinted'),
              v.tintedGroups,
              v.copyWith(tintedGroups: true),
            ),
          ]),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const ValueKey('appearance-reset'),
              onPressed: () => onChanged(const VectorAppearance()),
              child: Text(tr('Сбросить оформление', 'Reset appearance')),
            ),
          ),
        ),
      ],
    );
  }
}

class _Sample extends StatelessWidget {
  const _Sample(this.v, this.t);
  final VectorAppearance v;
  final TaskAppearance t;
  @override
  Widget build(BuildContext context) {
    final c = v.color;
    final tiles = v.separateTasks;
    final box = BoxDecoration(
      color: c(VectorColor.bg1),
      border: Border.all(color: c(VectorColor.stroke1)),
      borderRadius: BorderRadius.circular(10),
    );
    return Center(
      child: FractionallySizedBox(
        widthFactor: v.width == ContentWidth.compact
            ? 0.78
            : v.width == ContentWidth.full
            ? 1
            : .94,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SheetBaseline(
              appearance: v,
              attached: !tiles && !v.compactTabs,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  spacing: VectorTab.gap,
                  children: [
                    for (final (title, active) in [
                      (context.ui('Все'), true),
                      (v.english ? 'Development' : 'Разработка', false),
                    ])
                      VectorTab(
                        appearance: v,
                        selected: active,
                        tint: v.tintedGroups,
                        onTap: null,
                        height: v.compact ? 30 : 37,
                        kind: v.compactTabs
                            ? TabKind.compact
                            : tiles
                            ? TabKind.section
                            : TabKind.sheet,
                        child: Text(
                          '$title   2',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: c(
                              active ? VectorColor.accent : VectorColor.text2,
                            ),
                          ),
                        ),
                      ),
                    if (v.alwaysAdd) const VectorIcon(Icons.add, size: 16),
                  ],
                ),
              ),
            ),
            if (v.compactTabs || tiles) const SizedBox(height: 8),
            Container(
              decoration: tiles
                  ? null
                  : v.compactTabs
                  ? box
                  : BoxDecoration(color: c(VectorColor.bg1)),
              foregroundDecoration: tiles || v.compactTabs
                  ? null
                  : SheetOutline(c(VectorColor.stroke1)),
              child: Column(
                children: [
                  for (var i = 0; i < 2; i++)
                    Container(
                      decoration: tiles ? box : null,
                      margin: EdgeInsets.only(bottom: tiles ? 7 : 0),
                      child: Container(
                        constraints: BoxConstraints(
                          minHeight: v.compact ? 38 : 46,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: i == 0 || tiles
                                ? t.divider(tiles, appearance: v)
                                : BorderSide.none,
                          ),
                        ),
                        child: Row(
                          children: [
                            VectorIcon(
                              Icons.radio_button_unchecked,
                              color: c(VectorColor.text3),
                              size: 18,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                v.english
                                    ? ['Prepare materials', 'Review results'][i]
                                    : [
                                        'Подготовить материалы',
                                        'Проверить результат',
                                      ][i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Flexible(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: TaskDueLabel(
                                  due: i == 0 ? '2026-04-04' : '2026-04-07',
                                  today: '2026-04-06',
                                  tomorrow: '2026-04-07',
                                  detailed: t.detailed,
                                  tiles: tiles,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
