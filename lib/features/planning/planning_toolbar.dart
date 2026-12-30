part of 'planning_page.dart';

extension _ToolbarControls on State<StatefulWidget> {
  Widget _button(
    String label,
    VoidCallback action, {
    bool primary = false,
    bool autofocus = false,
    bool selected = false,
    bool danger = false,
    bool filled = false,
    String? hint,
    IconData? icon,
  }) {
    final text = Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    final button = TextButton(
      autofocus: autofocus,
      style: TextButton.styleFrom(
        foregroundColor: context.appearance.color(
          primary
              ? VectorColor.onAccent
              : danger
              ? VectorColor.danger
              : VectorColor.text1,
        ),
        backgroundColor: primary
            ? context.appearance.color(VectorColor.accent)
            : selected
            ? context.appearance.color(VectorColor.bg4)
            : filled
            ? context.appearance.color(VectorColor.bg3)
            : Colors.transparent,
        textStyle: const TextStyle(
          fontFamily: 'Segoe UI',
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        minimumSize: const Size(32, 30),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      onPressed: action,
      child: icon == null
          ? text
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VectorIcon(
                  icon,
                  size: 15,
                  color: context.appearance.color(
                    primary ? VectorColor.onAccent : VectorColor.text2,
                  ),
                ),
                const SizedBox(width: 6),
                text,
              ],
            ),
    );
    return hint == null ? button : Tooltip(message: hint, child: button);
  }

  Widget _segments(
    Map<String, String> labels,
    String active,
    ValueChanged<String> choose,
  ) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: context.appearance.color(VectorColor.bg1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: context.appearance.color(VectorColor.stroke2),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final entry in labels.entries)
            Semantics(
              selected: entry.key == active,
              child: _button(
                entry.value,
                () => choose(entry.key),
                selected: entry.key == active,
              ),
            ),
        ],
      ),
    );
  }
}

String _kind(JsonObject node) => node['parent'] == null
    ? 'Цель'
    : isPlanningProjectBranch(node)
    ? 'Проект'
    : 'Действие';

IconData _symbol(JsonObject node) => node['parent'] == null
    ? Icons.track_changes
    : isPlanningProjectBranch(node)
    ? Icons.layers_outlined
    : Icons.arrow_outward;

extension _PlanningToolbar on _PlanningPageState {
  Widget _toolbar(Iterable<JsonObject> nodes) {
    final mode = _segments(
      const {'map': 'Карта', 'time': 'Хронология'},
      _timeline ? 'time' : 'map',
      (v) => _mode(v == 'time'),
    );
    final tools = <Widget>[
      if (!_timeline && nodes.isNotEmpty)
        _button(
          _fit ? 'Вернуться' : 'Вся карта',
          _toggleFit,
          selected: _fit,
          hint: _fit ? 'Вернуться к виду (Esc)' : 'Вписать карту в окно (F)',
        ),
      if (_fit) ...[
        _button('100%', _resetView, hint: 'Сбросить масштаб'),
      ] else if (!_timeline) ...[
        _button(
          'Авторасстановка',
          _arrange,
          hint: 'Вернуть автоматическое расположение',
        ),
        _button('−', () => _scale(_zoom - 10), hint: 'Уменьшить'),
        _button('$_zoom%', _resetView, hint: 'Сбросить масштаб'),
        _button('+', () => _scale(_zoom + 10), hint: 'Увеличить'),
      ] else ...[
        _button('Сегодня', () => _canvas.currentState?.jumpToday()),
        if (nodes.any((n) => planDay(n['due']) == null))
          _button('Без срока', () => _canvas.currentState?.jumpUndated()),
        _segments(
          const {'day': 'Дни', 'week': 'Недели', 'month': 'Месяцы'},
          _unit,
          _setUnit,
        ),
      ],
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final compact =
            box.maxWidth < (_timeline ? 1020 : 1000) ||
            MediaQuery.textScalerOf(context).scale(13) > 14;
        final newGoal = _button(
          'Новая цель',
          () => _add(),
          primary: true,
          icon: Icons.add,
        );
        const title = Text(
          'Глобальное планирование',
          style: TextStyle(
            fontSize: 21,
            fontWeight: FontWeight.w600,
            letterSpacing: -.35,
          ),
          overflow: TextOverflow.ellipsis,
        );
        if (nodes.isEmpty) return title;
        if (compact) {
          return Wrap(
            spacing: 4,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [mode, ...tools, newGoal],
          );
        }
        return Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  const Flexible(child: title),
                  const SizedBox(width: 18),
                  mode,
                ],
              ),
            ),
            const SizedBox(width: 16),
            for (final tool in tools) ...[const SizedBox(width: 4), tool],
            const SizedBox(width: 16),
            newGoal,
          ],
        );
      },
    );
  }

  Widget _navigation(List<JsonObject> path) {
    Widget help(String text) => Align(
      alignment: Alignment.centerLeft,
      child: Text(
        text,
        style: TextStyle(color: _color(VectorColor.text3), fontSize: 12),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
    if (_fit) {
      return help(
        'Выберите узел для перехода · Esc — вернуться · 0 — масштаб 100%',
      );
    }
    final node = _node;
    if (node == null) {
      return help(
        _timeline
            ? '↑ ↓ — выбор · Перетащите узел по горизонтали, чтобы изменить срок'
            : '↑ ↓ — выбор узла     ·     F — вся карта     ·     Alt + колесо — масштаб     ·     0 — сброс',
      );
    }
    final steps = path.isEmpty ? [node] : path;
    Widget jump(JsonObject n) {
      final current = n == node;
      final goal = n['parent'] == null;
      final name = n['title']?.toString().trim() ?? '';
      final title = name.isEmpty ? 'Без названия' : name;
      final color = _color(
        current || goal ? VectorColor.accent : VectorColor.text1,
      );
      final hint = current
          ? 'Показать на карте'
          : goal
          ? 'Перейти к цели'
          : 'Перейти к узлу';
      return Flexible(
        child: Tooltip(
          message: '$hint · $title',
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: color,
              minimumSize: const Size(0, 30),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            onPressed: () {
              if (current) {
                _keyboard.requestFocus();
                _reveal(animate: true);
              } else {
                _select(n['id'] as String, animate: true);
              }
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                VectorIcon(_symbol(n), size: 15, color: color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    Widget arrow() => VectorIcon(
      Icons.chevron_right,
      size: 15,
      color: _color(VectorColor.text3),
    );
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              jump(node),
              if (steps.length > 2) ...[arrow(), jump(steps[1])],
              if (steps.length > 3) ...[
                arrow(),
                PopupMenuButton<String>(
                  tooltip: 'Промежуточные узлы',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(maxWidth: 320),
                  color: _color(VectorColor.bg2),
                  onSelected: (id) => _select(id, animate: true),
                  itemBuilder: (_) => [
                    for (final n in steps.skip(2).take(steps.length - 3))
                      PopupMenuItem(
                        value: n['id'] as String,
                        child: Text(
                          n['title']?.toString() ?? 'Без названия',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: VectorIcon(
                      Icons.more_horiz,
                      color: _color(VectorColor.text2),
                      size: 16,
                    ),
                  ),
                ),
              ],
              if (steps.length > 1) ...[arrow(), jump(steps.last)],
            ],
          ),
        ),
        Tooltip(
          message: '↑ ↓ — выбор узла\nTab — ветвь · Enter — соседний узел\nF2 — название · Delete — удалить\nI — инспектор · Esc — снять выбор',
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: VectorIcon(
              Icons.keyboard_outlined,
              size: 16,
              color: _color(VectorColor.text3),
            ),
          ),
        ),
        _button(
          _panelHidden ? 'Инспектор' : 'Свернуть',
          _toggleInspector,
          hint: _panelHidden
              ? 'Показать инспектор (I)'
              : 'Свернуть инспектор (I)',
          icon: _panelHidden ? Icons.chevron_left : Icons.chevron_right,
          filled: true,
        ),
      ],
    );
  }

  Widget _empty() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          VectorIcon(
            Icons.track_changes,
            size: 30,
            color: _color(VectorColor.accent),
          ),
          const SizedBox(height: 14),
          const Text(
            'С чего начнём?',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 270),
            child: Text(
              'Начните с цели. Свяжите с ней проекты и добавьте первые действия.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: _color(VectorColor.text3),
              ),
            ),
          ),
          const SizedBox(height: 20),
          _button('Создать цель', () => _add(), primary: true, icon: Icons.add),
        ],
      ),
    ),
  );
}
