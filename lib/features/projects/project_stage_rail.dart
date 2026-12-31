part of 'project_workspace.dart';

extension _StageRail on _WorkspaceState {
  bool get _prefersRail {
    final session = widget
        .store
        .localTabs[widget.store.document.data['activeWs'].toString()];
    final ids = session is Map ? session['stageRail'] : null;
    if (ids is List) {
      if (ids.contains(p['id'])) return true;
      final strips = session['stageStrip'];
      if (strips is! List || strips.contains(p['id'])) return false;
    }
    return MediaQuery.sizeOf(context).width >= 1180;
  }

  bool get _canEditStages {
    final data = widget.store.document.data;
    bool locked(Map row) =>
        row['readonly'] == true ||
        row['readOnly'] == true ||
        row['archived'] == true;
    final spaces = data['workspaces'];
    return !busy &&
        !locked(data) &&
        !locked(p) &&
        p['hidden'] != true &&
        members.contains('me') &&
        identical(
          (data['projects'] as List)
              .where((q) => q['id'] == p['id'])
              .singleOrNull,
          p,
        ) &&
        !(spaces is List &&
            spaces.whereType<Map>().any(
              (w) => w['id'] == data['activeWs'] && locked(w),
            ));
  }

  Future<void> _toggleOrientation(bool vertical) async {
    if (_savingLayout) return;
    final focus = _layoutButton.hasFocus;
    refresh(() => _savingLayout = true);
    try {
      await widget.store.saveStageRail(p['id'], !vertical);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Не удалось сохранить расположение этапов. Повторите попытку.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        refresh(() => _savingLayout = false);
        _revealStage();
        if (focus) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted &&
                _layoutButton.context != null &&
                TickerMode.valuesOf(context).enabled) {
              _layoutButton.requestFocus();
            }
          });
        }
      }
    }
  }

  Widget _orientation({
    required bool vertical,
    bool fits = true,
    bool label = false,
  }) {
    final text = !fits
        ? 'Расширьте окно для колонки этапов'
        : vertical
        ? 'Этапы сверху'
        : 'Этапы слева';
    return Tooltip(
      message: text,
      child: TextButton(
        key: const ValueKey('stage-layout'),
        focusNode: _layoutButton,
        onPressed: !fits || _savingLayout
            ? null
            : () => _toggleOrientation(vertical),
        style: TextButton.styleFrom(
          minimumSize: const Size(34, 34),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: color(VectorColor.text2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Builder(
              builder: (ctx) {
                final ink =
                    DefaultTextStyle.of(ctx).style.color ??
                    color(VectorColor.text2);
                return Container(
                  width: 17,
                  height: 15,
                  decoration: BoxDecoration(
                    border: Border.all(width: 1.3, color: ink),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  padding: const EdgeInsets.all(1.5),
                  alignment: Alignment.topLeft,
                  child: Container(
                    width: vertical ? double.infinity : 3,
                    height: vertical ? 3 : double.infinity,
                    color: ink,
                  ),
                );
              },
            ),
            if (label) ...[
              const SizedBox(width: 5),
              Text(
                vertical ? 'Сверху' : text,
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _rail(List<Widget> filters, Widget list) {
    final line = color(VectorColor.stroke2);
    final add = TextButton.icon(
      onPressed: _canEditStages ? () => createNode(true) : null,
      style: TextButton.styleFrom(
        alignment: Alignment.centerLeft,
        foregroundColor: color(VectorColor.text2),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(36, 36),
      ),
      icon: VectorIcon(Icons.add, size: 16, color: color(VectorColor.accent)),
      label: const Text('Новый этап', style: TextStyle(fontSize: 13)),
    );
    return Material(
      key: const ValueKey('stage-rail'),
      color: color(VectorColor.bg1),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: line)),
        ),
        child: ActionReveal(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(9, 8, 0, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.ui('Этапы'),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      _orientation(
                        vertical: true,
                        label: MediaQuery.textScalerOf(context).scale(1) < 1.2,
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: line),
                const SizedBox(height: 4),
                ...filters,
                Divider(height: 9, color: line),
                Expanded(child: list),
                if (_canEditStages)
                  Align(alignment: Alignment.centerLeft, child: add),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _railRow({
    required String id,
    required String title,
    required String count,
    required String hint,
    required bool selected,
    required double progress,
    required bool complete,
    required String? blocked,
    required JsonObject? item,
    required VoidCallback onTap,
    required FocusNode focus,
  }) {
    final muted = color(VectorColor.text3);
    final accent = color(VectorColor.accent);
    final ring = complete ? color(VectorColor.success) : accent;
    final edit = item != null && _canEditStages;
    final detail =
        blocked ??
        (complete
            ? 'Готово'
            : item?['deadline'] != null
            ? _shortDate(item!['deadline'])
            : count == '—'
            ? 'Нет задач'
            : 'Доступен');
    return Builder(
      builder: (ctx) {
        void menu([Offset? point]) {
          final box = ctx.findRenderObject() as RenderBox;
          nodeMenu(
            item!,
            true,
            point ??
                box.localToGlobal(Offset(box.size.width - 22, box.size.height)),
          );
        }

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 1),
          child: ActionReveal(
            child: GestureDetector(
              onSecondaryTapUp: edit ? (d) => menu(d.globalPosition) : null,
              child: Material(
                color: selected
                    ? context.surfaceTint(accent, amount: .18)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                animationDuration: Duration.zero,
                child: Row(
                  children: [
                    Container(
                      width: 3,
                      height: 28,
                      color: selected ? accent : Colors.transparent,
                    ),
                    Expanded(
                      child: Tooltip(
                        message: hint,
                        waitDuration: const Duration(milliseconds: 550),
                        triggerMode: TooltipTriggerMode.manual,
                        child: Semantics(
                          selected: selected,
                          button: true,
                          child: InkWell(
                            key: ValueKey('rail-$id'),
                            focusNode: focus,
                            onTap: onTap,
                            onLongPress: edit ? menu : null,
                            borderRadius: BorderRadius.circular(5),
                            focusColor: selected
                                ? Colors.transparent
                                : color(VectorColor.active),
                            hoverColor: selected ? Colors.transparent : null,
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 34),
                              padding: const EdgeInsets.fromLTRB(7, 1, 4, 1),
                              child: Row(
                                children: [
                                  if (item == null)
                                    VectorIcon(
                                      id == 'all'
                                          ? Icons.list
                                          : Icons.layers_outlined,
                                      size: 17,
                                      color: selected ? accent : muted,
                                    )
                                  else
                                    SizedBox.square(
                                      dimension: 17,
                                      child: Center(
                                        child: Stack(
                                          alignment: Alignment.center,
                                          children: [
                                            SizedBox.square(
                                              dimension: 15,
                                              child: CircularProgressIndicator(
                                                value: progress,
                                                strokeWidth: 1.6,
                                                color: ring,
                                                backgroundColor: color(
                                                  VectorColor.stroke3,
                                                ),
                                              ),
                                            ),
                                            if (complete)
                                              VectorIcon(
                                                Icons.check,
                                                size: 11,
                                                color: ring,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 13,
                                            height: 1.18,
                                            fontWeight: selected
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: color(VectorColor.text1),
                                          ),
                                        ),
                                        if (item != null)
                                          DefaultTextStyle(
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              height: 1.2,
                                              color: blocked != null
                                                  ? color(VectorColor.warn)
                                                  : complete
                                                  ? ring
                                                  : selected
                                                  ? accent
                                                  : muted,
                                            ),
                                            child: Row(
                                              children: [
                                                if (count != '—') ...[
                                                  Text(count),
                                                  const Text(' · '),
                                                ],
                                                Expanded(child: Text(detail)),
                                                if (edit)
                                                  RevealedAction(
                                                    child: IconButton(
                                                      tooltip:
                                                          'Действия с этапом',
                                                      onPressed: menu,
                                                      style: IconButton.styleFrom(
                                                        tapTargetSize:
                                                            MaterialTapTargetSize
                                                                .shrinkWrap,
                                                        padding:
                                                            EdgeInsets.zero,
                                                        minimumSize: const Size(
                                                          27,
                                                          18,
                                                        ),
                                                        maximumSize: const Size(
                                                          27,
                                                          18,
                                                        ),
                                                      ),
                                                      icon: VectorIcon(
                                                        Icons.more_horiz,
                                                        color: muted,
                                                        size: 16,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (item == null)
                                    SizedBox(
                                      width: 32,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerRight,
                                        child: Text(
                                          count,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: selected
                                                ? accent
                                                : color(VectorColor.text2),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
