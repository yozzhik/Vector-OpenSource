part of 'task_inspector.dart';

/// One focus target for both the caption and its value. Revealing the menu
/// affordance leaves the value, including any avatar, in exactly the same slot.
class _Property extends StatelessWidget {
  const _Property(
    this.label,
    this.value, {
    required this.open,
    this.icon,
    this.empty = false,
  });
  final String label, value;
  final Widget? icon;
  final bool empty;
  final void Function(BuildContext)? open;

  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    return ActionReveal(
      child: Builder(
        builder: (anchor) => Tooltip(
          message: '$label · $value',
          excludeFromSemantics: true,
          waitDuration: const Duration(milliseconds: 600),
          child: TextButton(
            key: ValueKey('property-$label'),
            onPressed: open == null ? null : () => open!(anchor),
            style:
                TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 32),
                  visualDensity: VisualDensity.standard,
                  animationDuration: Duration.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                ).copyWith(
                  overlayColor: WidgetStateProperty.resolveWith(
                    (states) =>
                        states.contains(WidgetState.focused) ||
                            states.contains(WidgetState.pressed)
                        ? c(VectorColor.accentSoft)
                        : states.contains(WidgetState.hovered)
                        ? c(VectorColor.hover)
                        : null,
                  ),
                ),
            child: Row(
              children: [
                SizedBox(
                  width: MediaQuery.textScalerOf(context)
                      .scale(96)
                      .clamp(96.0, 108.0),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: c(VectorColor.text2),
                    ),
                  ),
                ),
                if (icon != null) ...[icon!, const SizedBox(width: 7)],
                Expanded(
                  child: Text(
                    value,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: c(empty ? VectorColor.text3 : VectorColor.text1),
                    ),
                  ),
                ),
                if (open != null)
                  RevealedAction(
                    child: Icon(
                      Icons.expand_more,
                      size: 15,
                      color: c(VectorColor.text2),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.name);
  final String name;
  @override
  Widget build(BuildContext context) {
    final c = context.appearance.color;
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: 12,
        backgroundColor: c(VectorColor.accentSoft),
        child: Text(
          name.isEmpty ? '?' : name.characters.first.toUpperCase(),
          style: TextStyle(
            color: c(VectorColor.accent),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

extension _InspectorFields on _TaskInspectorState {
  Widget _property(
    TaskActionTarget target,
    TaskField field,
    String current,
    Map<String, String> values, {
    Widget? icon,
    String? display,
  }) => _Property(
    field.label,
    display ?? values[current] ?? 'Недоступно',
    icon: icon,
    empty: current.isEmpty,
    open: !target.writable || _busy
        ? null
        : (anchor) => TaskFieldMenu(
            widget.store,
            _commit,
          ).pick(anchor, target, field, current, values),
  );

  Map<String, String> _locations(String key) {
    final data = widget.store.document.data;
    final options = <String, String>{};
    final seen = <String>{};
    final project = key == 'projectId';
    if (project) {
      options.addAll({'personal': 'Личные задачи', 'home': 'Дом'});
    } else {
      options[''] = key == 'stageId' ? 'Без этапа' : 'Без группы';
    }
    final rows = project
        ? data['projects']
        : _project?[key == 'stageId' ? 'stages' : 'groups'];
    if (rows is! List) return options;
    for (final item in rows.whereType<JsonObject>()) {
      final id = item['id'];
      if (id is! String || id.isEmpty) continue;
      final option = project ? 'p:$id' : id;
      if (!seen.add(id)) {
        options.remove(option);
        continue;
      }
      if (item['archived'] == true ||
          item['hidden'] == true ||
          item['readOnly'] == true ||
          item['readonly'] == true) {
        continue;
      }
      if (project &&
          (item['members'] is! List ||
              !(item['members'] as List).contains('me'))) {
        continue;
      }
      options[option] = item['title']?.toString() ?? '';
    }
    return options;
  }

  Widget _location(
    TaskActionTarget target,
    String key,
    String label,
    String current,
  ) {
    final values = _locations(key);
    final old = (task['stageId'], task['groupId']);
    bool valid() =>
        identical(widget.store.document.data, target.data) &&
        target.current &&
        (task['stageId'], task['groupId']) == old &&
        mapEquals(values, _locations(key));
    return _Property(
      label,
      values[current] ?? 'Недоступно',
      empty: current.isEmpty,
      open: !target.writable || _busy
          ? null
          : (anchor) async {
              if (!valid()) {
                _stale();
                return;
              }
              final box = anchor.findRenderObject()! as RenderBox;
              final overlay =
                  Navigator.of(anchor).overlay!.context.findRenderObject()!
                      as RenderBox;
              final c = context.appearance.color;
              final value = await showMenu<String>(
                context: anchor,
                semanticLabel: label,
                requestFocus: true,
                position: RelativeRect.fromRect(
                  box.localToGlobal(
                        Offset(0, box.size.height),
                        ancestor: overlay,
                      ) &
                      Size(box.size.width, 0),
                  Offset.zero & overlay.size,
                ),
                color: c(VectorColor.bg3),
                surfaceTintColor: Colors.transparent,
                popUpAnimationStyle: MediaQuery.disableAnimationsOf(anchor)
                    ? AnimationStyle.noAnimation
                    : null,
                menuPadding: const EdgeInsets.symmetric(vertical: 4),
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: c(VectorColor.stroke3)),
                  borderRadius: BorderRadius.circular(7),
                ),
                items: [
                  for (final e in values.entries)
                    PopupMenuItem<String>(
                      height: 36,
                      value: e.key,
                      key: ValueKey('location-$key-${e.key}'),
                      child: Semantics(
                        selected: current == e.key,
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                e.value,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: c(
                                    current == e.key
                                        ? VectorColor.accent
                                        : VectorColor.text1,
                                  ),
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (current == e.key)
                              Icon(
                                Icons.check,
                                size: 16,
                                color: c(VectorColor.accent),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
              if (!anchor.mounted || value == null || value == current) return;
              if (!valid()) {
                _stale();
                return;
              }
              final changes = <String, dynamic>{};
              if (key == 'projectId') {
                final project = value.startsWith('p:');
                changes.addAll({
                  'projectId': project ? value.substring(2) : null,
                  'list': project ? null : value,
                  'stageId': null,
                  'groupId': null,
                });
              } else if (key == 'stageId') {
                changes.addAll({
                  'stageId': value.isEmpty ? null : value,
                  'groupId': null,
                });
              } else {
                changes[key] = value.isEmpty ? null : value;
                if (value.isNotEmpty) {
                  final stage = (_project!['groups'] as List).singleWhere(
                    (g) => g['id'] == value,
                  )['stageId'];
                  if (stage != null &&
                      !_locations('stageId').containsKey(stage)) {
                    _stale();
                    return;
                  }
                  changes['stageId'] = stage;
                }
              }
              final row = target.task;
              final previous = {
                for (final k in changes.keys)
                  if (row.containsKey(k)) k: row[k],
              };
              await _commit(() => row.addAll(changes), () {
                if (changes.keys.any((k) => row[k] != changes[k])) return;
                for (final k in changes.keys) {
                  row.remove(k);
                }
                row.addAll(previous);
              });
            },
    );
  }
}
