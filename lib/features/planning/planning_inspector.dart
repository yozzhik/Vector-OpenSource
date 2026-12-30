part of 'planning_page.dart';

extension _PlanningInspector on _PlanningPageState {
  Widget _inspector(JsonObject node, List<JsonObject> path) {
    final id = _selected!;
    final due = node['due']?.toString() ?? '';
    final day = planDay(due);
    final done = node['done'] == true;
    final compact = MediaQuery.sizeOf(context).height < 750;
    final root = node['parent'] == null;
    final goal = path.length < 2 ? null : path.last;
    final projectLink = planningProjectLink(_data, node);
    final description = projectLink?.target?['desc']?.toString().trim() ?? '';
    // Show the nearest branch as context only. Never assign its project to
    // a task or infer an active link through a deleted parent.
    final branch = projectLink == null
        ? path
              .skip(1)
              .where((n) => n['projectId'] is String && n['projectId'] != '')
              .firstOrNull
        : null;
    final parentProject = branch == null
        ? null
        : planningProjectLink(_data, branch)?.target;
    final reason = branch?['purpose']?.toString().trim() ?? '';
    final inherited = parentProject != null && branch != goal;
    final contextReason = reason.isNotEmpty
        ? reason
        : parentProject?['desc']?.toString().trim() ?? '';
    void toggle() => _change(
      () =>
          setPlanningNodeDone(_data, spaceId: _space, nodeId: id, done: !done),
    );
    Widget field(String label, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: _color(VectorColor.text2)),
        ),
        const SizedBox(height: 5),
        child,
      ],
    );
    Widget input(
      String name,
      TextEditingController controller,
      FocusNode focus,
      int lines, {
      String? hint,
    }) {
      OutlineInputBorder border(VectorColor color) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(4),
        borderSide: BorderSide(color: _color(color)),
      );
      return TextField(
        key: ValueKey('plan-$name'),
        controller: controller,
        focusNode: focus,
        minLines: 1,
        maxLines: lines == 1 ? 3 : 5,
        textInputAction: lines == 1
            ? TextInputAction.done
            : TextInputAction.newline,
        inputFormatters: lines == 1
            ? [FilteringTextInputFormatter.singleLineFormatter]
            : null,
        style: lines == 1
            ? const TextStyle(
                fontSize: 15,
                height: 1.28,
                fontWeight: FontWeight.w600,
              )
            : const TextStyle(fontSize: 13, height: 1.5),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintMaxLines: lines,
          hintStyle: TextStyle(
            color: _color(VectorColor.text3),
            fontSize: 13,
            height: 1.5,
          ),
          filled: true,
          fillColor: _color(VectorColor.bg0),
          contentPadding: const EdgeInsets.all(8),
          enabledBorder: border(VectorColor.stroke2),
          focusedBorder: border(VectorColor.accent),
        ),
        onChanged: _draft,
        onSubmitted: lines == 1
            ? (_) {
                _commitDraft();
                _keyboard.requestFocus();
              }
            : null,
      );
    }

    final taskLink = planningTaskLink(_data, node);
    final task = taskLink?.target;
    final contextTask = task == null ? null : planningTaskContext(_data, task);
    final stage = contextTask?.stage;
    final projectId = contextTask?.project?['id'];
    final stageId = stage?['id'];
    String? blocker;
    if (projectId is String && stageId is String) {
      final ref = (projectId: projectId, stageId: stageId);
      blocker = StageDependencies(_data, ref).blocker(ref);
    }
    Widget link(bool project) {
      final status = project ? projectLink : taskLink;
      final target = status?.target;
      final label = status == null
          ? (project && inherited ? 'Указать отдельно' : 'Нет')
          : !status.available
          ? 'Недоступно · ${status.id}'
          : '${target?['title'] ?? ''}${status.archived ? ' · Архив' : ''}';
      final picker = _picker(label, Icons.expand_more, () async {
        final value = await _pickLink(project: project, current: status?.id);
        if (value == null || !mounted || _selected != id || !_active) return;
        _change(
          () => project
              ? setPlanningNodeProject(
                  _data,
                  spaceId: _space,
                  nodeId: id,
                  projectId: value,
                )
              : setPlanningNodeTask(
                  _data,
                  spaceId: _space,
                  nodeId: id,
                  taskId: value,
                ),
        );
      }, warning: status != null && !status.available);
      if (target == null || widget.openLinked == null) return picker;
      final hint = project ? 'Открыть проект' : 'Открыть задачу';
      return Row(
        children: [
          Expanded(
            child: Tooltip(message: label, child: picker),
          ),
          const SizedBox(width: 4),
          SizedBox.square(
            dimension: 30,
            child: IconButton(
              tooltip: hint,
              padding: EdgeInsets.zero,
              icon: VectorIcon(
                Icons.arrow_outward,
                size: 16,
                color: _color(VectorColor.accent),
              ),
              onPressed: () =>
                  _openLink(project ? _LinkKind.project : _LinkKind.task),
            ),
          ),
        ],
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: _color(VectorColor.bg1),
        border: Border(left: BorderSide(color: _color(VectorColor.stroke1))),
      ),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              compact ? 10 : 14,
              compact ? 8 : 12,
              compact ? 10 : 14,
              compact ? 6 : 8,
            ),
            child: Row(
              children: [
                VectorIcon(
                  _symbol(node),
                  size: 16,
                  color: _color(VectorColor.accent),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    _kind(node),
                    style: TextStyle(
                      color: _color(VectorColor.accent),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                _smallIcon(Icons.close, 'Закрыть панель', () => _select(null)),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              key: ValueKey(id),
              padding: EdgeInsets.fromLTRB(
                compact ? 10 : 14,
                2,
                compact ? 10 : 14,
                compact ? 10 : 14,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: compact ? 6 : 10,
                children: [
                  if (_fromReview != null &&
                      _fromReview == node['parent'] &&
                      _nodes.containsKey(_fromReview))
                    _jumpLink(
                      icon: Icons.arrow_back,
                      label: 'К пересмотру плана',
                      hint: 'Вернуться',
                      onTap: () {
                        final id = _fromReview!;
                        _select(id, animate: true, review: true);
                      },
                    ),
                  Semantics(
                    label: 'Название',
                    child: input(
                      'title',
                      _title,
                      _titleFocus,
                      1,
                      hint: 'Название',
                    ),
                  ),
                  if (taskLink != null) field('Связанная задача', link(false)),
                  if (stage != null && widget.openLinked != null)
                    _jumpLink(
                      icon: Icons.flag_outlined,
                      label: stage['title']?.toString() ?? '',
                      hint: 'Открыть этап',
                      contextLabel: contextTask?.project?['title']?.toString(),
                      onTap: () => _openLink(_LinkKind.stage),
                    ),
                  if (blocker != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        VectorIcon(
                          Icons.lock_outline,
                          size: 15,
                          color: _color(VectorColor.warn),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            blocker,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.3,
                              color: _color(VectorColor.warn),
                            ),
                          ),
                        ),
                      ],
                    ),
                  if (branch != null &&
                      parentProject != null &&
                      branch != goal) ...[
                    _jumpLink(
                      icon: Icons.layers_outlined,
                      label: parentProject['title']?.toString() ?? '',
                      hint: 'К ветви проекта',
                      onTap: () =>
                          _select(branch['id'] as String, animate: true),
                    ),
                    if (contextReason.isNotEmpty)
                      Tooltip(
                        message: contextReason,
                        child: Text(
                          contextReason,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _color(VectorColor.text2),
                            fontSize: 12.5,
                            height: 1.35,
                          ),
                        ),
                      ),
                  ],
                  if (root)
                    Row(
                      children: [
                        Expanded(
                          child: _button(
                            '+ Проект',
                            () => _addProject(id),
                            filled: true,
                            hint: 'Добавить проект к цели',
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _button(
                            '+ Действие',
                            () => _add(id),
                            filled: true,
                            hint: 'Добавить действие',
                          ),
                        ),
                      ],
                    ),
                  field(
                    'Срок',
                    _picker(
                      day == null
                          ? (due.isEmpty ? 'Без срока' : due)
                          : due.split('-').reversed.join('.'),
                      Icons.calendar_month_outlined,
                      () async {
                        final initial = day == null
                            ? DateTime.now()
                            : DateTime.parse(due);
                        final date = await showDatePicker(
                          context: context,
                          initialDate: initial,
                          firstDate: DateTime(math.min(1900, initial.year)),
                          lastDate: DateTime(
                            math.max(2200, initial.year),
                            12,
                            31,
                          ),
                          helpText: 'Срок',
                          cancelText: 'Отмена',
                          confirmText: 'Выбрать',
                          fieldLabelText: 'Дата',
                        );
                        if (date != null &&
                            mounted &&
                            _selected == id &&
                            _active) {
                          _due(id, planISO(planToday(date)));
                        }
                      },
                      clear: due.isEmpty ? null : () => _due(id, ''),
                      warning: due.isNotEmpty && day == null,
                    ),
                  ),
                  field(
                    root
                        ? 'Прямая связь с проектом'
                        : inherited
                        ? 'Проект действия'
                        : 'Связанный проект',
                    link(true),
                  ),
                  if (projectLink != null || _purpose.text.isNotEmpty)
                    field(
                      'Зачем нужен проект',
                      input(
                        'purpose',
                        _purpose,
                        _purposeFocus,
                        2,
                        hint: description.isEmpty
                            ? 'Какую проблему решаем?'
                            : description,
                      ),
                    ),
                  field(
                    'Критерий результата',
                    input(
                      'result',
                      _result,
                      _resultFocus,
                      2,
                      hint: 'Как поймём, что готово?',
                    ),
                  ),
                  field(
                    'Фактический результат',
                    input(
                      'actual',
                      _actual,
                      _actualFocus,
                      2,
                      hint: 'Что получилось?',
                    ),
                  ),
                  _reviewButton(node),
                  if (taskLink == null) field('Связанная задача', link(false)),
                  InkWell(
                    onTap: toggle,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 18,
                          height: 20,
                          child: Checkbox(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(3),
                            ),
                            value: done,
                            onChanged: (_) => toggle(),
                          ),
                        ),
                        const SizedBox(width: 9),
                        const Text('Выполнено', style: TextStyle(fontSize: 13)),
                      ],
                    ),
                  ),
                  if (!root)
                    _button('Добавить действие', () => _add(id), filled: true),
                  _button('Удалить', _delete, danger: true),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

extension _InspectorControls on State<StatefulWidget> {
  Widget _jumpLink({
    required IconData icon,
    required String label,
    required String hint,
    required VoidCallback onTap,
    String? contextLabel,
  }) {
    final accent = context.appearance.color(VectorColor.accent);
    final title = label.trim().isEmpty ? 'Без названия' : label;
    return Tooltip(
      message: [hint, ?contextLabel, title].join(' · '),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          hoverColor: context.appearance.color(VectorColor.accentSoft),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Row(
              children: [
                VectorIcon(icon, size: 15, color: accent),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: accent,
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                VectorIcon(Icons.chevron_right, size: 14, color: accent),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _smallIcon(IconData icon, String hint, VoidCallback action) =>
      SizedBox.square(
        dimension: 24,
        child: IconButton(
          tooltip: hint,
          onPressed: action,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 24, height: 24),
          icon: VectorIcon(
            icon,
            size: 14,
            color: context.appearance.color(VectorColor.text3),
          ),
        ),
      );

  Widget _picker(
    String label,
    IconData icon,
    VoidCallback open, {
    VoidCallback? clear,
    bool warning = false,
  }) {
    return Material(
      color: context.appearance.color(VectorColor.bg0),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(4),
        side: BorderSide(color: context.appearance.color(VectorColor.stroke2)),
      ),
      child: InkWell(
        onTap: open,
        child: SizedBox(
          height: 35,
          child: Row(
            children: [
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.appearance.color(
                      warning ? VectorColor.warn : VectorColor.text1,
                    ),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (clear != null) _smallIcon(Icons.close, 'Снять срок', clear),
              VectorIcon(
                icon,
                size: 15,
                color: context.appearance.color(VectorColor.text2),
              ),
              const SizedBox(width: 9),
            ],
          ),
        ),
      ),
    );
  }
}
