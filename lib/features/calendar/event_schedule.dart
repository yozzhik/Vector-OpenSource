part of 'event_dialog.dart';

extension _EventSchedule on _EventDialogState {
  Widget _overlapHint() {
    if (!available ||
        zone == null ||
        eventClock(begin.text) == null ||
        eventClock(finish.text) == null ||
        (localChoice ??
                (event == null ? 'UNKNOWN' : eventAvailability(event!))) ==
            'TRANSPARENT') {
      return const SizedBox.shrink();
    }
    // Changing the note or title never re-runs the zone conversion. Only
    // the civil hours go to the local isolate. Never reuse a previous result.
    final value = hours;
    if (_previewHours != value) {
      _previewHours = value;
      _preview = resolveEventHours(value);
    }
    return FutureBuilder<JsonObject>(
      future: _preview,
      builder: (context, snapshot) {
        if (!available ||
            snapshot.connectionState != ConnectionState.done ||
            !snapshot.hasData) {
          return const SizedBox.shrink();
        }
        final clash = firstCalendarConflict(
          snapshot.requireData,
          visibleCalendarEvents(widget.store.document.data),
          exclude: widget.edit.id,
        );
        if (clash == null) return const SizedBox.shrink();
        final text = [
          'Пересечение',
          if ((clash['time'] ?? '') != '') clash['time'],
          clash['title'],
        ].join(' · ');
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Semantics(
            liveRegion: true,
            child: Tooltip(
              message: text,
              child: Text(
                text,
                key: const ValueKey('event-overlap'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: _c(VectorColor.warn),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  String _dateLabel(String value) {
    final parsed = DateTime.tryParse('${value}T00:00:00Z');
    if (parsed == null) return 'Указать дату';
    const days = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    return '${days[parsed.weekday - 1]}, ${shortCalendarDate(value, value)}';
  }

  String get _summary {
    final date = shortCalendarDate(start, '');
    if (!editingTime && source != null) return '$date · Время из ICS';
    if (allDay) {
      final last = end == start ? '' : ' — ${shortCalendarDate(end, '')}';
      return '$date$last · Весь день';
    }
    final a = eventClock(begin.text), b = eventClock(finish.text);
    final to = end == start ? '' : '${shortCalendarDate(end, start)} ';
    return '$date · ${a ?? '––:––'} → $to${b ?? '––:––'}';
  }

  String? get _tomorrow {
    final date = DateTime.tryParse('${start}T00:00:00Z')
        ?.add(const Duration(days: 1));
    return date == null || date.year > 2099
        ? null
        : date.toIso8601String().substring(0, 10);
  }

  Future<void> _duration(int minutes) async {
    if (calculating || saving || leaving || !available) return;
    final value = hours;
    _calculating(true);
    try {
      final next = await calculateEventEnd(value, minutes);
      if (!mounted || value != hours || !available) return;
      change(() {
        end = next.end;
        finish.text = next.finish;
      });
    } on FormatException catch (e) {
      if (mounted && hours == value) {
        _showScheduleError(e.message);
        if (eventClock(begin.text) == null) _beginFocus.requestFocus();
      }
    } catch (_) {
      if (mounted && hours == value) {
        _showScheduleError(
          'Не удалось рассчитать окончание. Укажите его вручную.',
        );
      }
    } finally {
      if (mounted) _calculating(false);
    }
  }

  Widget _clock(bool first) {
    final field = first ? begin : finish;
    final label = first ? 'Начало' : 'Конец';
    return SizedBox(
      width: 76,
      child: TextField(
        key: ValueKey(first ? 'event-begin' : 'event-finish'),
        controller: field,
        focusNode: first ? _beginFocus : null,
        textAlign: TextAlign.center,
        decoration: InputDecoration(
          labelText: label,
          hintText: 'ЧЧ:ММ',
          floatingLabelBehavior: FloatingLabelBehavior.always,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 6,
            vertical: 10,
          ),
        ),
        keyboardType: TextInputType.datetime,
        onChanged: (_) => change(),
        onEditingComplete: () => FocusScope.of(context).nextFocus(),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp('[0-9:]')),
          LengthLimitingTextInputFormatter(5),
        ],
      ),
    );
  }

  Widget _endpoint(bool first) {
    final raw = first ? start : end;
    final hint = first
        ? 'Начало'
        : allDay
        ? 'Последний день'
        : 'Окончание';
    final label = _dateLabel(raw);
    final day = OutlinedButton.icon(
      key: ValueKey(first ? 'event-start' : 'event-end'),
      onPressed: () => pickDate(first),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        foregroundColor: _c(VectorColor.text1),
        backgroundColor: _c(VectorColor.bg1),
        side: BorderSide(color: _c(VectorColor.stroke3)),
      ),
      icon: VectorIcon(
        Icons.calendar_today_outlined,
        size: 14,
        color: _c(VectorColor.accent),
      ),
      label: Text(
        label,
        semanticsLabel: '$hint $raw',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
    );
    return Row(
      children: [
        Expanded(
          child: Tooltip(
            message: '$hint · ${raw.split('-').reversed.join('.')}',
            child: day,
          ),
        ),
        if (!allDay) ...[const SizedBox(width: 6), _clock(first)],
      ],
    );
  }

  Widget _dates() {
    final c = context.appearance.color;
    final next = _tomorrow;
    final quick = vectorActionStyle(appearance: context.appearance).copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(0, 30)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 8),
      ),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 11),
      decoration: BoxDecoration(
        color: c(VectorColor.bg3),
        border: Border.all(color: c(VectorColor.stroke2)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runSpacing: 6,
            children: [
              VectorViewToggle(
                first: 'Весь день',
                second: 'По времени',
                showSecond: !allDay,
                onChanged: (timed) {
                  change(() => allDay = !timed);
                  if (timed) _beginFocus.requestFocus();
                },
              ),
              if (allDay)
                Text('Последний день включён', style: _quiet)
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final minutes in [30, 60, 120])
                      Tooltip(
                        message: 'От начала · $minutes мин',
                        child: TextButton(
                          key: ValueKey('event-duration-$minutes'),
                          style: quick,
                          onPressed: calculating
                              ? null
                              : () => _duration(minutes),
                          child: Text(
                            minutes == 30 ? '+30 мин' : '+${minutes ~/ 60} ч',
                          ),
                        ),
                      ),
                  ],
                ),
            ],
          ),
          if (event != null &&
              local == null &&
              source == null &&
              oldTime.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Ранее указано «$oldTime». Уточните интервал или выберите весь день.',
                style: _quiet,
              ),
            ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (ctx, box) {
              final narrow =
                  !allDay &&
                  box.maxWidth < 394 * MediaQuery.textScalerOf(ctx).scale(1);
              if (narrow) {
                return Column(
                  children: [
                    _endpoint(true),
                    const SizedBox(height: 10),
                    _endpoint(false),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: _endpoint(true)),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    child: VectorIcon(
                      Icons.arrow_forward,
                      size: 15,
                      color: c(VectorColor.text3),
                    ),
                  ),
                  Expanded(child: _endpoint(false)),
                ],
              );
            },
          ),
          if (!allDay) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: const ValueKey('event-zone'),
                    isExpanded: true,
                    initialValue: calendarZones.containsKey(zone) ? zone : null,
                    decoration: const InputDecoration(
                      labelText: 'Часовой пояс',
                      hintText: 'Выберите пояс',
                      prefixIcon: VectorIcon(Icons.public, size: 16),
                      prefixIconConstraints: BoxConstraints(minWidth: 32),
                    ),
                    items: [
                      for (final z in calendarZones.keys)
                        DropdownMenuItem(
                          value: z,
                          child: Text(z, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => change(() => zone = v),
                  ),
                ),
                if (next != null) ...[
                  const SizedBox(width: 6),
                  TextButton(
                    key: const ValueKey('event-overnight'),
                    style: quick,
                    onPressed: () =>
                        change(() => end = end == next ? start : next),
                    child: Text(
                      end == next ? 'В тот же день' : 'На следующий день',
                    ),
                  ),
                ],
              ],
            ),
            _overlapHint(),
          ],
        ],
      ),
    );
  }
}
