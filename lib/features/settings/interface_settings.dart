import 'package:material_ui/material_ui.dart';
import 'package:vector/shared/workspace_ui.dart';

import '../../shared/vector_dialog.dart';
import '../../shared/vector_palette.dart';

class InterfaceSettings extends StatelessWidget {
  const InterfaceSettings({
    super.key,
    required this.value,
    required this.onChanged,
    this.error,
  });

  final VectorAppearance value;
  final ValueChanged<VectorAppearance> onChanged;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final look = context.appearance;
    final c = look.color;
    final large = MediaQuery.textScalerOf(context).scale(14) / 14;
    final forced = MediaQuery.highContrastOf(context);
    final muted = TextStyle(fontSize: 12.5, color: c(VectorColor.text3));

    Widget choice(
      String key,
      String title,
      bool selected,
      VoidCallback choose, {
      Widget? sample,
    }) {
      final theme = sample != null;
      final content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (sample != null) ...[sample, const SizedBox(width: 9)],
          Flexible(
            child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
          if (theme) ...[
            const SizedBox(width: 5),
            SizedBox.square(
              dimension: 15,
              child: selected ? const Icon(Icons.check, size: 15) : null,
            ),
          ],
        ],
      );
      return Semantics(
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: TextButton(
          key: ValueKey('appearance-$key'),
          onPressed: () {
            if (!selected) choose();
          },
          style: vectorActionStyle(appearance: look).copyWith(
            padding: WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: theme ? 9 : 11, vertical: 6),
            ),
            minimumSize: WidgetStatePropertyAll(Size(0, theme ? 54 : 32)),
            backgroundColor: WidgetStatePropertyAll(
              c(selected ? VectorColor.accentSoft : VectorColor.bg2),
            ),
            foregroundColor: WidgetStatePropertyAll(
              c(selected ? VectorColor.accent : VectorColor.text2),
            ),
            side: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.focused)) {
                return BorderSide(color: c(VectorColor.text1), width: 2);
              }
              return BorderSide(
                color: selected
                    ? c(VectorColor.accent)
                    : theme
                    ? c(VectorColor.stroke2)
                    : Colors.transparent,
              );
            }),
          ),
          child: content,
        ),
      );
    }

    Widget options(String name, List<Widget> buttons) => Semantics(
      container: true,
      explicitChildNodes: true,
      label: name,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 4,
          children: [
            ExcludeSemantics(
              child: Text(
                name,
                style: TextStyle(color: c(VectorColor.text1), fontSize: 14),
              ),
            ),
            Wrap(spacing: 3, runSpacing: 3, children: buttons),
          ],
        ),
      ),
    );

    final tone = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (value.theme == VectorTheme.aura)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('У «Ауры» своя холодная палитра.', style: muted),
          )
        else
          options('Оттенок', [
            choice(
              'neutral',
              'Нейтральный',
              !value.warm,
              () => onChanged(value.copyWith(warm: false)),
            ),
            choice(
              'warm',
              'Тёплый',
              value.warm,
              () => onChanged(value.copyWith(warm: true)),
            ),
          ]),
        if (forced)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text('Повышенный контраст включён в системе.', style: muted),
          )
        else
          options('Контраст', [
            choice(
              'normal',
              'Обычный',
              !value.contrast,
              () => onChanged(value.copyWith(contrast: false)),
            ),
            choice(
              'high',
              'Высокий',
              value.contrast,
              () => onChanged(value.copyWith(contrast: true)),
            ),
          ]),
      ],
    );
    final layout = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        options('Плотность', [
          choice(
            'regular',
            'Обычная',
            !value.compact,
            () => onChanged(value.copyWith(compact: false)),
          ),
          choice(
            'compact',
            'Компактная',
            value.compact,
            () => onChanged(value.copyWith(compact: true)),
          ),
        ]),
        options('Группы', [
          choice(
            'classic',
            'Классические',
            !value.tintedGroups,
            () => onChanged(value.copyWith(tintedGroups: false)),
          ),
          choice(
            'tinted',
            'С фоном',
            value.tintedGroups,
            () => onChanged(value.copyWith(tintedGroups: true)),
          ),
        ]),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const WorkspaceTitle(
              'Оформление',
              Icons.dashboard_outlined,
              small: true,
            ),
            TextButton.icon(
              key: const ValueKey('appearance-reset'),
              style: vectorActionStyle(appearance: look),
              onPressed: value == const VectorAppearance()
                  ? null
                  : () => onChanged(const VectorAppearance()),
              icon: const Icon(Icons.restore, size: 16),
              label: const Text('Сбросить оформление'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        options('Масштаб интерфейса', [
          for (final n in VectorAppearance.scales)
            choice(
              'scale-$n',
              '$n%',
              value.scale == n,
              () => onChanged(value.copyWith(scale: n)),
            ),
          IconButton(
            tooltip: 'Сбросить масштаб (Ctrl+0)',
            onPressed: value.scale == 100
                ? null
                : () => onChanged(value.copyWith(scale: 100)),
            icon: const Icon(Icons.restore, size: 17),
          ),
        ]),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (_, box) {
            final count = box.maxWidth >= 635 * large
                ? 4
                : box.maxWidth >= 302 * large
                ? 2
                : 1;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in const {
                  VectorTheme.dark: 'Тёмная',
                  VectorTheme.mid: 'Графит',
                  VectorTheme.light: 'Светлая',
                  VectorTheme.aura: 'Аура',
                }.entries)
                  SizedBox(
                    width: (box.maxWidth - 8 * (count - 1)) / count,
                    child: choice(
                      item.key.name,
                      item.value,
                      value.theme == item.key,
                      () => onChanged(value.copyWith(theme: item.key)),
                      sample: _Sample(
                        value.copyWith(
                          theme: item.key,
                          contrast: look.contrast,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (_, box) => box.maxWidth >= 670 * large
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: tone),
                    const SizedBox(width: 32),
                    Expanded(child: layout),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [tone, layout],
                ),
        ),
        options('Ширина списка задач', [
          for (final item in const {
            ContentWidth.compact: 'Узкая',
            ContentWidth.standard: 'Стандартная',
            ContentWidth.full: 'На всё окно',
          }.entries)
            choice(
              'width-${item.key.name}',
              item.value,
              value.width == item.key,
              () => onChanged(value.copyWith(width: item.key)),
            ),
        ]),
        options('Ширина текста заметок', [
          for (final item in const {
            ContentWidth.compact: 'Узкая',
            ContentWidth.standard: 'Стандартная',
            ContentWidth.full: 'На всё окно',
          }.entries)
            choice(
              'note-${item.key.name}',
              item.value,
              value.noteWidth == item.key,
              () => onChanged(value.copyWith(noteWidth: item.key)),
            ),
        ]),
        const SizedBox(height: 4),
        Text(
          'Настройки сохраняются на этом устройстве для текущего пространства.',
          style: muted,
        ),
        if (error != null)
          Semantics(
            liveRegion: true,
            child: Text(
              error!,
              style: muted.copyWith(color: c(VectorColor.danger)),
            ),
          ),
        const SizedBox(height: 2),
      ],
    );
  }
}

class _Sample extends StatelessWidget {
  const _Sample(this.look);
  final VectorAppearance look;
  @override
  Widget build(BuildContext context) {
    final c = look.color;
    return Container(
      width: 56,
      height: 41,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: c(VectorColor.stroke4)),
        color: c(VectorColor.bg0),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Container(
            width: 15,
            color: look.sidebar,
            alignment: Alignment.topCenter,
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                color: c(VectorColor.accent),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in [
                    VectorColor.text1,
                    VectorColor.text3,
                    VectorColor.text4,
                  ])
                    Container(
                      height: 2,
                      width: line == VectorColor.text4 ? 16 : 27,
                      color: c(line),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
