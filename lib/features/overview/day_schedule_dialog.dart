part of 'day_plan_dialog.dart';

/// The same calendar controls as single-task planning. Nothing is written
/// until the user accepts the complete list of new blocks.
class DayScheduleDialog extends StatefulWidget {
  const DayScheduleDialog({super.key, required this.store});
  final WorkspaceStore store;
  @override
  State<DayScheduleDialog> createState() => _DayScheduleState();
}

class _DayScheduleState extends State<DayScheduleDialog>
    with _WindowControls<DayScheduleDialog> {
  late final data = widget.store.document.data;
  late final space = data['activeWs'];
  late final StreamSubscription<void> changes;
  final search = TextEditingController();
  final editFocus = FocusNode();
  final order = <String>[];
  final lengths = <String, TextEditingController>{};
  final ids = <String, String>{};
  final candidates = ScrollController(), selected = ScrollController();
  final names = <Object?, String>{};
  final available = <String, JsonObject>{};
  List<String> visible = [];
  DaySchedule? draft;
  String? error;
  bool checking = false, saving = false;
  int generation = 0;
  PointerDownEvent? lastDown;
  bool repeatedTap = false;

  bool get valid =>
      identical(data, widget.store.document.data) && space == data['activeWs'];

  @override
  void initState() {
    super.initState();
    _refresh();
    changes = widget.store.changes.listen((_) {
      if (!mounted || saving) return;
      setState(() {
        _refresh();
        _invalidate(
          'Список задач или календарь изменился. Проверьте выбор и пересчитайте план.',
        );
      });
    });
  }

  void _invalidate(String? message) {
    generation++;
    checking = false;
    draft = null;
    error = message;
  }

  void _refresh() {
    available.clear();
    names.clear();
    if (valid) {
      for (final p in calendarProjects(data)) {
        names[p['id']] = p['title']?.toString() ?? 'Проект';
      }
      for (final t in unplannedTasks(data)) {
        available[t['id'] as String] = t;
      }
    }
    _filter();
  }

  void _filter() {
    final q = search.text.trim().toLowerCase();
    visible = [
      for (final e in available.entries)
        if (q.isEmpty ||
            e.value['title'].toString().toLowerCase().contains(q) ||
            _project(e.value).toLowerCase().contains(q))
          e.key,
    ];
  }

  @override
  void dispose() {
    changes.cancel();
    for (final value in lengths.values) {
      value.dispose();
    }
    search.dispose();
    editFocus.dispose();
    candidates.dispose();
    selected.dispose();
    super.dispose();
  }

  @override
  void calculate() => setState(() => _invalidate(null));

  List<DayRequest> _requests() {
    final result = <DayRequest>[];
    for (final id in order) {
      final task = available[id];
      if (task == null) {
        throw const FormatException('Уберите недоступные задачи из плана.');
      }
      result.add((task: task, minutes: int.tryParse(lengths[id]!.text) ?? 0));
    }
    return result;
  }

  DaySchedule _place(DayReview r) {
    final requests = _requests();
    return DaySchedule.preview(
      data,
      r,
      avoid,
      requests,
      (key) => ids.putIfAbsent(key, () => newEntityId('ev')),
    );
  }

  @override
  void markerChanged(DayReview r) {
    try {
      draft = _place(r);
    } on FormatException catch (e) {
      _refresh();
      _invalidate(e.message);
    }
  }

  Future<void> _preview() async {
    if (checking || saving || !valid || order.isEmpty) return;
    final from = parse(begin.text), until = parse(end.text);
    if (from == null || until == null || from >= until) {
      setState(() => error = 'Укажите начало и конец окна в формате ЧЧ:ММ.');
      return;
    }
    final token = ++generation;
    setState(() {
      checking = true;
      error = null;
    });
    try {
      final r = await reviewDay(data, (
        day: isoDay(date),
        zone: zone,
        start: from,
        end: until,
        minutes: 1,
      ));
      if (!mounted || token != generation || !valid) return;
      final proposal = _place(r);
      setState(() => draft = proposal);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && draft == proposal) editFocus.requestFocus();
      });
    } on Object catch (e) {
      if (mounted && token == generation) {
        setState(() {
          _refresh();
          error = e is FormatException
              ? e.message
              : 'Не удалось проверить план. Повторите попытку.';
        });
      }
    } finally {
      if (mounted && token == generation) setState(() => checking = false);
    }
  }

  Future<void> _confirm() async {
    final current = draft;
    if (current == null || saving || current.placed.isEmpty || !valid) return;
    setState(() => saving = true);
    try {
      final events = await current.confirm(widget.store);
      if (mounted) Navigator.pop(context, events.length);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        _refresh();
        _invalidate(
          e is FormatException
              ? e.message
              : 'Не удалось сохранить план. Повторите проверку.',
        );
      });
    }
  }

  void _toggle(String id) {
    if (!order.contains(id) && order.length >= DaySchedule.limit) return;
    final add = !order.contains(id);
    setState(() {
      _invalidate(null);
      if (add) {
        order.add(id);
        lengths.putIfAbsent(id, () => TextEditingController(text: '25'));
      } else {
        order.remove(id);
      }
    });
    if (add) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && selected.hasClients) {
          selected.jumpTo(selected.position.maxScrollExtent);
        }
      });
    }
  }

  void _move(int index, int shift) {
    setState(() {
      _invalidate(null);
      order.insert(index + shift, order.removeAt(index));
    });
    if (selected.hasClients) {
      final pos = selected.position, top = (index + shift) * 66.0;
      if (top < pos.pixels || top + 66 > pos.pixels + pos.viewportDimension) {
        selected.jumpTo(
          (top < pos.pixels ? top : top + 66 - pos.viewportDimension).clamp(
            0,
            pos.maxScrollExtent,
          ),
        );
      }
    }
  }

  String _project(JsonObject t) => names[t['projectId']] ?? 'Личные';
  bool _late(JsonObject t) {
    final due = t['due']?.toString() ?? '';
    return DateTime.tryParse(due) != null && due.compareTo(isoDay(date)) < 0;
  }

  String _details(JsonObject t, {bool compact = false}) {
    final due = t['due']?.toString() ?? '';
    return [
      if (due.isNotEmpty)
        '${_late(t) ? "После срока" : "До"} ${due.split("-").reversed.take(compact && due.startsWith('${date.year}-') ? 2 : 3).join(".")}',
      if (t['priority'] == 'high') compact ? 'Высокая' : 'Высокая важность',
      if (t['priority'] == 'med') compact ? 'Средняя' : 'Средняя важность',
      if (t['priority'] == 'low') compact ? 'Низкая' : 'Низкая важность',
      _project(t),
    ].join(' · ');
  }

  Widget _label(JsonObject? t, {int? lines = 1}) {
    if (t == null) return Text('Недоступна · уберите из плана', style: _warn);
    final detail = _details(t);
    return Tooltip(
      message: '${t['title']}\n$detail',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            t['title'],
            maxLines: lines,
            overflow: lines == null
                ? TextOverflow.visible
                : TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w500, height: 1.18),
          ),
          const SizedBox(height: 3),
          Text(
            lines == null ? detail : _details(t, compact: true),
            maxLines: lines == null ? null : 1,
            overflow: lines == null
                ? TextOverflow.visible
                : TextOverflow.ellipsis,
            style: _late(t) ? _warn : _quiet,
          ),
        ],
      ),
    );
  }

  TextStyle get _warn => _quiet.copyWith(color: _c(VectorColor.warn));
  Widget _icon(IconData icon, String label, VoidCallback? action) => IconButton(
    tooltip: label,
    icon: VectorIcon(icon, size: 17),
    style: IconButton.styleFrom(
      padding: EdgeInsets.zero,
      minimumSize: const Size(28, 32),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      focusColor: _c(VectorColor.accentSoft),
      foregroundColor: _c(VectorColor.text2),
    ),
    onPressed: action,
  );
  Widget _candidate(String id) {
    final chosen = order.indexOf(id);
    return Material(
      color: chosen >= 0 ? _c(VectorColor.accentSoft) : Colors.transparent,
      child: Semantics(
        selected: chosen >= 0,
        button: true,
        child: InkWell(
          focusColor: _c(VectorColor.accentLine),
          onTap: chosen >= 0 || order.length < DaySchedule.limit
              ? () => _toggle(id)
              : null,
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  child: Center(
                    child: chosen < 0
                        ? VectorIcon(
                            Icons.add,
                            size: 16,
                            color: _c(VectorColor.text3),
                          )
                        : Text(
                            '${chosen + 1}',
                            style: TextStyle(
                              color: _c(VectorColor.accent),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                  ),
                ),
                Expanded(child: _label(available[id])),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(int i) {
    final id = order[i], task = available[id];
    return Container(
      key: ValueKey(id),
      height: 66,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: _c(VectorColor.stroke2))),
      ),
      child: Row(
        children: [
          SizedBox(width: 24, child: Text('${i + 1}', style: _quiet)),
          Expanded(child: _label(task, lines: 2)),
          const SizedBox(width: 6),
          SizedBox(
            width: 60,
            child: TextField(
              controller: lengths[id],
              selectAllOnFocus: true,
              onTap: () {
                final controller = lengths[id]!;
                controller.selection = TextSelection(
                  baseOffset: 0,
                  extentOffset: controller.text.length,
                );
              },
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              onChanged: (_) {
                if (checking || error != null) calculate();
              },
              decoration: const InputDecoration(
                labelText: 'Мин',
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 10,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          _icon(
            Icons.keyboard_arrow_up,
            'Выше · ${i + 1}',
            i == 0 ? null : () => _move(i, -1),
          ),
          _icon(
            Icons.keyboard_arrow_down,
            'Ниже · ${i + 1}',
            i + 1 == order.length ? null : () => _move(i, 1),
          ),
          _icon(Icons.close, 'Исключить · ${i + 1}', () => _toggle(id)),
        ],
      ),
    );
  }

  Widget _edit(bool wide) {
    final height = (MediaQuery.sizeOf(context).height - (wide ? 333 : 375))
        .clamp(218.0, 398.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _window(inline: wide),
        Divider(height: 26, color: _c(VectorColor.stroke3)),
        SizedBox(
          height: height,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: search,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: 'Готовые задачи · ${available.length}',
                        hintText: 'Название или проект',
                        prefixIcon: const VectorIcon(Icons.search, size: 17),
                        suffixIcon: search.text.isEmpty
                            ? null
                            : _icon(Icons.close, 'Очистить поиск', () {
                                search.clear();
                                setState(_filter);
                              }),
                      ),
                      onChanged: (_) {
                        setState(_filter);
                        if (candidates.hasClients) candidates.jumpTo(0);
                      },
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: visible.isEmpty
                          ? Text(
                              available.isEmpty
                                  ? 'Нет готовых задач без плана.'
                                  : 'Нет совпадений',
                              style: _quiet,
                            )
                          : ListView.builder(
                              controller: candidates,
                              itemExtent: 54,
                              itemCount: visible.length,
                              itemBuilder: (_, i) => _candidate(visible[i]),
                            ),
                    ),
                  ],
                ),
              ),
              VerticalDivider(width: 32, color: _c(VectorColor.stroke3)),
              Expanded(
                flex: 6,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Порядок на день',
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        Text(
                          '${order.length} / ${DaySchedule.limit}',
                          style: _quiet,
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      order.length == DaySchedule.limit
                          ? 'Достигнут предел в 20 задач.'
                          : 'Выше в списке — раньше в плане. Задачи не делятся.',
                      style: _quiet,
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: order.isEmpty
                          ? Center(
                              child: Text(
                                'Выберите задачи слева и задайте минуты.',
                                style: _quiet,
                              ),
                            )
                          : ListView.builder(
                              controller: selected,
                              itemExtent: 66,
                              scrollCacheExtent: const ScrollCacheExtent.pixels(
                                50,
                              ),
                              itemCount: order.length,
                              findChildIndexCallback: (key) {
                                final index = order.indexOf(
                                  (key as ValueKey<String>).value,
                                );
                                return index < 0 ? null : index;
                              },
                              itemBuilder: (_, i) => _row(i),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          error ??
              'Сроки, важность и существующие блоки останутся без изменений.',
          style: error == null ? _quiet : _warn,
        ),
      ],
    );
  }

  Widget _diff(DaySchedule proposal) {
    final r = proposal.review, w = r.window;
    final blocked = r.blockers.isNotEmpty || r.markers.any(avoid.contains);
    final planned = proposal.placed.toList();
    final skipped = proposal.skipped.toList();
    final total = planned.fold(0, (n, b) => n + b.request.minutes);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${w.day.split("-").reversed.join(".")}   ·   ${planClock(w.start)}–${planClock(w.end)}   ·   ${w.zone}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton.icon(
              style: vectorActionStyle(appearance: context.appearance),
              focusNode: editFocus,
              onPressed: calculate,
              icon: const VectorIcon(Icons.arrow_back, size: 16),
              label: const Text('Изменить'),
            ),
          ],
        ),
        ..._calendarInfo(r),
        if (r.blockers.isNotEmpty)
          Text(r.blockers.join('\n'), style: _warn)
        else if (blocked)
          Text('День исключён по выбранной отметке.', style: _warn)
        else if (r.earliest >= w.end)
          Text('Окно уже прошло. Выберите другое время.', style: _warn),
        Divider(height: 22, color: _c(VectorColor.stroke3)),
        if (planned.isNotEmpty) ...[
          Text(
            'Добавится в календарь · ${planned.length}   /   $total мин',
            style: TextStyle(
              color: _c(VectorColor.accent),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 5),
          for (final (i, block) in planned.indexed)
            _proposed(
              block.request,
              block.range,
              block.range.start == w.start
                  ? 'Начало окна'
                  : i > 0 && planned[i - 1].range.end == block.range.start
                  ? 'По очереди'
                  : r.busy.any((span) => span.end == block.range.start)
                  ? 'После занятости'
                  : 'С текущего времени',
            ),
        ],
        if (skipped.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Вне плана · ${skipped.length}',
            style: _warn.copyWith(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          Text(
            blocked ? 'День недоступен для подбора.' : 'Нет непрерывного места в этом порядке. Измените очередь, окно или минуты.',
            style: _quiet,
          ),
          for (final row in skipped) _proposed(row, null, 'Не добавится'),
        ],
        const SizedBox(height: 12),
        Text(
          'Будут добавлены только указанные блоки. Существующие события и задачи сохранятся без изменений.',
          style: _quiet,
        ),
      ],
    );
  }

  Widget _proposed(DayRequest line, MinuteRange? range, String why) =>
      Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: _c(VectorColor.stroke2))),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 120,
              child: Text(
                range == null ? '—' : planRange(range),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: _c(
                    range == null ? VectorColor.text3 : VectorColor.accent,
                  ),
                ),
              ),
            ),
            Expanded(child: _label(line.task, lines: null)),
            SizedBox(
              width: 70,
              child: Text('${line.minutes} мин', textAlign: TextAlign.end),
            ),
            SizedBox(
              width: 138,
              child: Text(why, style: _quiet, textAlign: TextAlign.end),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (saving) {
      return const PopScope(
        canPop: false,
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: Text('Сохранение плана…'),
          ),
        ),
      );
    }
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final plan = draft;
    final count = plan?.placed.length ?? 0;
    final VoidCallback? action = !valid || checking || order.isEmpty
        ? null
        : plan == null
        ? _preview
        : count == 0
        ? null
        : _confirm;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.enter,
          control: true,
          includeRepeats: false,
        ): ?action,
      },
      child: Listener(
        onPointerDown: (event) {
          // A double click on Review must never also accept the new view.
          final before = lastDown;
          repeatedTap =
              draft != null &&
              before != null &&
              (event.position - before.position).distance < 12 &&
              event.timeStamp - before.timeStamp <
                  const Duration(milliseconds: 300);
          lastDown = event;
        },
        child: VectorDialog(
          title: Text(plan == null ? 'План дня' : 'Проверка плана'),
          contentWidth: 916,
          content: !valid
              ? const Text(
                  'Рабочее пространство изменилось. Откройте план заново.',
                )
              : plan == null
              ? _edit(wide)
              : _diff(plan),
          confirmLabel: checking
              ? 'Проверяем…'
              : plan == null
              ? (error == null ? 'Проверить план' : 'Пересчитать')
              : count == 0
              ? 'Нет интервалов'
              : 'Добавить в календарь · $count',
          onConfirm: action == null
              ? null
              : () {
                  if (!repeatedTap || plan == null) action();
                  repeatedTap = false;
                },
        ),
      ),
    );
  }
}
