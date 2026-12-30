part of 'planning_page.dart';

String _reviewLabel(ReviewState state) => switch (state) {
  ReviewState.unset => 'Пересмотреть план',
  ReviewState.adjust => 'Нужна корректировка',
  ReviewState.keep => 'План без изменений',
  ReviewState.actualChanged => 'Результат изменён',
  ReviewState.criterionChanged => 'Критерий изменён',
  ReviewState.linkChanged => 'Связь изменена',
};

extension _ReviewInspector on _PlanningPageState {
  Widget _reviewButton(JsonObject node) {
    final basis = reviewBasis(_data, node);
    return ListenableBuilder(
      listenable: Listenable.merge([_result, _actual]),
      builder: (context, _) {
        final status = reviewState(node, (
          criterion: _result.text,
          actual: _actual.text,
          projectId: basis.projectId,
          taskId: basis.taskId,
          stage: basis.stage,
        ));
        final tone = _color(
          status == ReviewState.keep ? VectorColor.text2 : VectorColor.accent,
        );
        return Tooltip(
          message: 'Сравнить результат и пересмотреть план',
          child: InkWell(
            key: const ValueKey('plan-review'),
            focusNode: _reviewFocus,
            onTap: () async {
              final id = _selected;
              try {
                await _flush();
              } catch (_) {
                return;
              }
              if (!mounted ||
                  !_active ||
                  !_wasVisible ||
                  _selected != id ||
                  _timer != null ||
                  _retryDraft ||
                  _pending != null) {
                return;
              }
              _showReview(true);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  VectorIcon(Icons.alt_route, size: 16, color: tone),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _reviewLabel(status),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tone,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  VectorIcon(Icons.chevron_right, size: 14, color: tone),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _review(JsonObject node) {
    final id = _selected!;
    final review = PlanReview(_data, node);
    return _ReviewPanel(
      key: ValueKey((id, review.basis)),
      review: review,
      node: node,
      close: () => _showReview(false),
      save: (adjust) async {
        if (!_active || id != _selected || _reviewId != id) return false;
        final change = setPlanningReview(
          _data,
          spaceId: _space,
          nodeId: id,
          basis: review.basis,
          adjust: adjust,
        );
        _save(() => undoPlanningChange(_data, change));
        final error = await _pending;
        return error == null && _active && change.isCurrent(_data);
      },
      open: (step) {
        if (!_active || id != _selected) return;
        if (step.nodeId != null) {
          _select(step.nodeId, animate: true, fromReview: id);
        } else {
          _openLink(
            step.taskId == null ? _LinkKind.stage : _LinkKind.task,
            step: step,
          );
        }
      },
    );
  }
}

class _ReviewPanel extends StatefulWidget {
  const _ReviewPanel({
    super.key,
    required this.review,
    required this.node,
    required this.close,
    required this.save,
    required this.open,
  });
  final PlanReview review;
  final JsonObject node;
  final VoidCallback close;
  final Future<bool> Function(bool adjust) save;
  final ValueChanged<ReviewTarget> open;
  @override
  State<_ReviewPanel> createState() => _ReviewPanelState();
}

class _ReviewPanelState extends State<_ReviewPanel> {
  Color _color(VectorColor role) => context.appearance.color(role);
  bool? _draft;
  bool _saving = false;
  ReviewState get _state => reviewState(widget.node, widget.review.basis);
  Color get _accent => _color(VectorColor.accent);
  Color get _secondary => _color(VectorColor.text2);
  void _back() {
    if (_saving) return;
    if (_draft != null) {
      setState(() => _draft = null);
    } else {
      widget.close();
    }
  }

  Future<void> _save() async {
    if (_saving || _draft == null) return;
    setState(() => _saving = true);
    try {
      final saved = await widget.save(_draft!);
      if (mounted && saved) _draft = null;
    } on StateError catch (error) {
      if (mounted) {
        showSaveError(context, error, 'Не удалось сохранить решение');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _label(String text) => Text(
    text,
    style: TextStyle(fontSize: 12, color: _secondary, height: 1.35),
  );
  Widget _step(ReviewStep step) {
    final target = step.target,
        action = step.target.taskId != null,
        child = step.target.nodeId != null;
    final icon = child
        ? Icons.alt_route
        : action
        ? Icons.radio_button_unchecked
        : Icons.flag_outlined;
    final enabled = _draft == null && !_saving;
    return Tooltip(
      message: enabled
          ? '${step.title} · ${step.reason}'
          : 'Сохраните решение или отмените выбор',
      child: InkWell(
        key: ValueKey(target),
        onTap: enabled ? () => widget.open(target) : null,
        child: Padding(
          padding: EdgeInsets.only(
            top: 6,
            bottom: 6,
            left: action && target.stage != null ? 18 : 0,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: VectorIcon(
                  icon,
                  size: 14,
                  color: action ? _secondary : _accent,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      step.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        fontWeight: action ? FontWeight.w400 : FontWeight.w600,
                      ),
                    ),
                    _label(step.reason),
                  ],
                ),
              ),
              if (enabled)
                VectorIcon(Icons.chevron_right, size: 14, color: _secondary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _comparison() {
    final review = widget.review;
    final basis = review.basis;
    final state = _state;
    final saved = widget.node['planReview'];
    final previous = state == ReviewState.actualChanged
        ? saved['actual']
        : state == ReviewState.criterionChanged
        ? saved['criterion']
        : null;
    final choice =
        _draft ??
        switch (state) {
          ReviewState.adjust => true,
          ReviewState.keep => false,
          _ => null,
        };
    // Retain both buttons when switching to confirmation so focus stays
    // inside the inspector for Tab, Enter and Escape.
    final confirming = _draft != null;
    Widget option(bool adjust, String label) => Expanded(
      flex: confirming
          ? 1
          : adjust
          ? 7
          : 5,
      child: Semantics(
        selected: confirming ? null : choice == adjust,
        child: _button(
          confirming ? (adjust ? 'Отмена' : 'Сохранить') : label,
          () {
            if (_saving) return;
            if (confirming) {
              if (adjust) {
                _back();
              } else {
                _save();
              }
            } else if (choice != adjust) {
              setState(() => _draft = adjust);
            }
          },
          autofocus: adjust,
          primary: confirming && !adjust,
          selected: !confirming && choice == adjust,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.node['title']?.toString() ?? '',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
            height: 1.3,
          ),
        ),
        if (review.scope != null) _label(review.scope!),
        const SizedBox(height: 10),
        _label('Критерий'),
        Text(
          basis.criterion.trim().isEmpty ? 'Не задан' : basis.criterion,
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        const SizedBox(height: 6),
        _label('Фактический результат'),
        Text(
          basis.actual.trim().isEmpty ? 'Не указан' : basis.actual,
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        if (previous is String && previous.isNotEmpty)
          _label('Было · $previous'),
        const SizedBox(height: 10),
        Semantics(
          liveRegion: true,
          child: Text(
            _saving
                ? 'Сохранение…'
                : _draft != null
                ? (_draft!
                      ? 'Нужна корректировка?'
                      : 'Оставить план без изменений?')
                : state == ReviewState.unset
                ? 'Что делать с планом?'
                : _reviewLabel(state),
            style: TextStyle(
              fontSize: 12.5,
              color: state == ReviewState.unset || state == ReviewState.keep
                  ? _secondary
                  : _accent,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 5),
        Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: confirming
                  ? Colors.transparent
                  : _color(VectorColor.stroke2),
            ),
            borderRadius: BorderRadius.circular(5),
          ),
          padding: const EdgeInsets.all(2),
          child: Row(
            children: [option(true, 'Нужны правки'), option(false, 'Оставить')],
          ),
        ),
        const SizedBox(height: 12),
        Divider(height: 1, color: _color(VectorColor.stroke2)),
        const SizedBox(height: 10),
        _label('Следующие шаги'),
        if (review.note != null)
          Text(review.note!, style: TextStyle(fontSize: 12.5, color: _accent)),
        if (review.steps.isEmpty && review.note == null)
          _label('Нет связанных этапов и открытых действий'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 750;
    final inset = compact ? 10.0 : 14.0;
    final steps = widget.review.steps;
    return FocusScope(
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          _back();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Container(
        decoration: BoxDecoration(
          color: _color(VectorColor.bg1),
          border: Border(left: BorderSide(color: _color(VectorColor.stroke1))),
        ),
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                inset - 4,
                compact ? 6 : 10,
                inset,
                6,
              ),
              child: Row(
                children: [
                  _smallIcon(Icons.arrow_back, 'К параметрам узла', _back),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'Пересмотр плана',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                primary: false,
                padding: EdgeInsets.fromLTRB(inset, 2, inset, 12),
                itemCount: steps.length + 1,
                itemBuilder: (_, index) =>
                    index == 0 ? _comparison() : _step(steps[index - 1]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
