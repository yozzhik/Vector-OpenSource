import 'package:material_ui/material_ui.dart';

import '../../shared/vector_dialog.dart';
import '../../shared/vector_palette.dart';
import '../tasks/task_appearance.dart';

class TaskAppearanceSettings extends StatelessWidget {
  const TaskAppearanceSettings({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final TaskAppearance value;
  final ValueChanged<TaskAppearance> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = VectorTheme.dark.color;
    final muted = TextStyle(fontSize: 12.5, color: c(VectorColor.text3));
    final now = DateTime.now();
    String day(int delta) => DateTime.utc(
      now.year,
      now.month,
      now.day + delta,
    ).toIso8601String().substring(0, 10);

    Widget option(String title, bool selected, VoidCallback choose) =>
        Semantics(
          selected: selected,
          child: TextButton(
            style: vectorActionStyle().copyWith(
              minimumSize: const WidgetStatePropertyAll(Size(54, 32)),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 10),
              ),
              foregroundColor: WidgetStatePropertyAll(
                c(selected ? VectorColor.accent : VectorColor.text2),
              ),
              backgroundColor: WidgetStatePropertyAll(
                selected ? c(VectorColor.accentSoft) : Colors.transparent,
              ),
            ),
            onPressed: () {
              if (!selected) choose();
            },
            child: Text(title),
          ),
        );
    Widget controls(String name, List<Widget> buttons) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 4,
      children: [
        Text(name, style: TextStyle(color: c(VectorColor.text1), fontSize: 14)),
        DecoratedBox(
          decoration: BoxDecoration(
            color: c(VectorColor.bg2),
            borderRadius: BorderRadius.circular(5),
          ),
          child: Wrap(children: buttons),
        ),
      ],
    );
    final fields = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        controls('Срок', [
          for (final detail in [false, true])
            option(
              detail ? 'Две строки' : 'Одна строка',
              value.detailed == detail,
              () => onChanged(
                TaskAppearance(detailed: detail, lines: value.lines),
              ),
            ),
        ]),
        const SizedBox(height: 10),
        controls('Разделители', [
          for (final item in const [
            (null, 'Авто'),
            (true, 'Вкл.'),
            (false, 'Выкл.'),
          ])
            option(
              item.$2,
              value.lines == item.$1,
              () => onChanged(
                TaskAppearance(detailed: value.detailed, lines: item.$1),
              ),
            ),
        ]),
        const SizedBox(height: 7),
        Text('Авто — линии в списке, отступы в плашках.', style: muted),
      ],
    );

    Widget example(String name, int delta) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      constraints: const BoxConstraints(minHeight: 43),
      decoration: BoxDecoration(
        color: c(VectorColor.cardBg),
        border: Border(bottom: value.divider(true)),
      ),
      child: Row(
        children: [
          Icon(Icons.circle_outlined, color: c(VectorColor.text3), size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13.5, color: c(VectorColor.text1)),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            fit: FlexFit.loose,
            child: TaskDueLabel(
              due: day(delta),
              today: day(0),
              tomorrow: day(1),
              detailed: value.detailed,
            ),
          ),
        ],
      ),
    );
    final preview = Semantics(
      label: 'Пример плашек',
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Пример плашек', style: muted),
          const SizedBox(height: 5),
          example('Сверить смету', -2),
          const SizedBox(height: 3),
          example('Согласовать план', 0),
        ],
      ),
    );
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Вид задач',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            TextButton.icon(
              key: const ValueKey('task-appearance-reset'),
              style: vectorActionStyle(),
              onPressed: value.isDefault
                  ? null
                  : () => onChanged(const TaskAppearance()),
              icon: const Icon(Icons.restore, size: 16),
              label: const Text('Сбросить вид задач'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (_, box) => box.maxWidth >= 650 * scale
              ? Row(
                  children: [
                    Expanded(child: fields),
                    const SizedBox(width: 32),
                    Expanded(child: preview),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [fields, const SizedBox(height: 10), preview],
                ),
        ),
      ],
    );
  }
}
