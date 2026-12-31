part of 'updates.dart';

enum _Step {
  notes('Что изменилось'),
  checksum('Получение контрольной суммы'),
  download('Скачивание обновления'),
  verify('Проверка SHA-256'),
  saving('Сохранение данных'),
  restart('Подготовка перезапуска');

  const _Step(this.label);
  final String label;
}

String _channel(UpdateManifest m) =>
    m.channel == 'preview' ? 'Preview' : 'Stable';

Widget _primary(
  BuildContext context,
  String label,
  VoidCallback action, {
  bool autofocus = false,
}) => FilledButton(
  onPressed: action,
  autofocus: autofocus,
  style: FilledButton.styleFrom(
    backgroundColor: context.appearance.color(VectorColor.accent),
    foregroundColor: context.appearance.color(VectorColor.onAccent),
    overlayColor: context.appearance.color(VectorColor.onAccent),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    minimumSize: const Size(0, 34),
    visualDensity: VisualDensity.standard,
    textStyle: const TextStyle(
      fontFamily: 'Segoe UI',
      fontWeight: FontWeight.w600,
      fontSize: 14,
    ),
  ),
  child: Text(label),
);

Widget _close(BuildContext context, String hint, VoidCallback onPressed) =>
    IconButton(
      tooltip: hint,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(32),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      icon: VectorIcon(
        Icons.close,
        size: 16,
        color: context.appearance.color(VectorColor.text2),
      ),
    );

Widget _wait(BuildContext context) => MediaQuery.disableAnimationsOf(context)
    ? VectorIcon(
        Icons.hourglass_empty,
        size: 18,
        color: context.appearance.color(VectorColor.accent),
      )
    : RepaintBoundary(
        child: SizedBox.square(
          dimension: 16,
          child: CircularProgressIndicator(
            color: context.appearance.color(VectorColor.accent),
            strokeWidth: 2,
          ),
        ),
      );

class VectorUpdateActions extends StatelessWidget {
  const VectorUpdateActions({super.key, required this.updates});
  final VectorUpdates updates;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: updates,
    builder: (context, _) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: updates.checking
              ? 'Проверяем обновления…'
              : 'Проверить обновления',
          onPressed:
              updates.manualChecking ||
                  updates.installing ||
                  updates.changingChannel
              ? null
              : () => updates.check(manual: true),
          icon: updates.checking
              ? _wait(context)
              : const VectorIcon(Icons.refresh),
        ),
        PopupMenuButton<bool>(
          popUpAnimationStyle: VectorMotion.menu(context),
          clipBehavior: Clip.antiAlias,
          tooltip: 'Канал обновлений',
          enabled:
              !updates.checking &&
              !updates.installing &&
              !updates.changingChannel,
          icon: const VectorIcon(Icons.expand_more),
          color: context.appearance.color(VectorColor.bg3),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(
              color: context.appearance.color(VectorColor.stroke3),
            ),
          ),
          onSelected: updates.changeChannel,
          itemBuilder: (_) => [
            for (final preview in [false, true])
              PopupMenuItem(
                value: preview,
                height: 38,
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: updates.preview == preview
                          ? VectorIcon(
                              Icons.check,
                              size: 16,
                              color: context.appearance.color(
                                VectorColor.accent,
                              ),
                            )
                          : null,
                    ),
                    Text(
                      preview ? 'Preview + Stable' : 'Stable',
                      style: TextStyle(
                        color: context.appearance.color(VectorColor.text1),
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

class VectorUpdateBanner extends StatelessWidget {
  const VectorUpdateBanner({super.key, required this.updates});
  final VectorUpdates updates;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: updates,
    builder: (context, _) {
      final offer = updates.visibleUpdate;
      final checking = updates.manualChecking && offer == null;
      final message = checking ? 'Проверяем обновления…' : updates.message;
      if (updates.installing || (offer == null && message == null)) {
        return const SizedBox.shrink();
      }
      final retry = offer == null && !checking && updates.lookupFailed;
      final color = retry
          ? context.appearance.color(VectorColor.danger)
          : context.appearance.color(VectorColor.accent);
      final action = offer != null
          ? _primary(context, 'Обновить', () => updates.openUpdate(context))
          : retry
          ? _primary(context, 'Повторить', () => updates.check(manual: true))
          : null;
      final body = Semantics(
        liveRegion: true,
        child: offer == null
            ? Text(
                message!,
                style: TextStyle(
                  fontSize: 14,
                  color: context.appearance.color(VectorColor.text1),
                ),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Доступно обновление',
                    style: TextStyle(
                      fontSize: 13,
                      color: context.appearance.color(VectorColor.text2),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Vector  '),
                        TextSpan(
                          text: '#${offer.build}',
                          style: TextStyle(
                            color: context.appearance.color(VectorColor.accent),
                          ),
                        ),
                        TextSpan(
                          text: '   ${_channel(offer)}',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.appearance.color(VectorColor.text3),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: context.appearance.color(VectorColor.text1),
                    ),
                  ),
                ],
              ),
      );
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Align(
            alignment: Alignment.bottomRight,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 448),
              child: Material(
                color: context.appearance.color(VectorColor.bg3),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(
                    color: context.appearance.color(VectorColor.stroke3),
                  ),
                ),
                elevation: 6,
                surfaceTintColor: Colors.transparent,
                clipBehavior: Clip.antiAlias,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final stack =
                        box.maxWidth < 370 ||
                        MediaQuery.textScalerOf(context).scale(14) > 17;
                    return Container(
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(color: color, width: 3),
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(14, 12, 9, 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              if (checking)
                                _wait(context)
                              else
                                VectorIcon(
                                  offer != null
                                      ? Icons.downloading_outlined
                                      : retry
                                      ? Icons.error_outline
                                      : Icons.info_outline,
                                  size: 23,
                                  color: color,
                                ),
                              const SizedBox(width: 12),
                              Expanded(child: body),
                              if (!stack && action != null) ...[
                                const SizedBox(width: 10),
                                action,
                              ],
                              if (!checking) ...[
                                const SizedBox(width: 8),
                                _close(
                                  context,
                                  'Закрыть уведомление',
                                  updates.dismiss,
                                ),
                              ],
                            ],
                          ),
                          if (stack && action != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 10, right: 4),
                              child: action,
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

String _mb(int bytes) =>
    (bytes / 1048576).toStringAsFixed(1).replaceFirst('.', ',');

extension _UpdateViews on _DownloadDialogState {
  Widget _panel(BuildContext context) {
    final manifest = widget.manifest;
    final failed = problem != null;
    final review = step == _Step.notes;
    final title = failed ? 'Обновление остановлено' : step.label;
    final caption =
        problem ??
        switch (step) {
          _Step.checksum =>
            'Сверяем имя файла и контрольную сумму с данными выпуска.',
          _Step.download =>
            total > 0
                ? '${_mb(received)} из ${_mb(total)} МБ'
                : 'Загружено ${_mb(received)} МБ',
          _Step.verify =>
            'Сравниваем скачанный файл с контрольной суммой выпуска.',
          _Step.saving =>
            'Файл проверен. Сохраняем рабочее пространство перед перезапуском.',
          _Step.restart => 'Данные сохранены. Ждём ответа помощника установки.',
          _Step.notes =>
            widget.canInstall
                ? 'Посмотрите изменения. После установки Vector перезапустится.'
                : linkCopied
                ? 'Ссылка на выпуск скопирована. Скачайте новый установщик вручную.'
                : 'Портативная или нестандартная установка. Скачайте выпуск вручную: приложение не заменит эти файлы автоматически.',
        };
    final fraction = step == _Step.download && total > 0
        ? received / total
        : null;
    return Dialog(
      elevation: 0,
      backgroundColor: context.appearance.color(VectorColor.bg2),
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: context.appearance.color(VectorColor.stroke3)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 504),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        VectorIcon(
                          Icons.system_update_alt_outlined,
                          color: context.appearance.color(VectorColor.accent),
                          size: 18,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'ОБНОВЛЕНИЕ ВЕКТОРА',
                            style: TextStyle(
                              letterSpacing: 1.35,
                              fontSize: 11.5,
                              color: context.appearance.color(
                                VectorColor.accent,
                              ),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (review) _close(context, 'Закрыть', close),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      children: [
                        if (widget.installed > 0) ...[
                          Text(
                            '#${widget.installed}',
                            style: TextStyle(
                              fontWeight: FontWeight.w500,
                              fontSize: 22,
                              color: context.appearance.color(
                                VectorColor.text3,
                              ),
                            ),
                          ),
                          VectorIcon(
                            Icons.arrow_forward,
                            size: 18,
                            color: context.appearance.color(VectorColor.text3),
                          ),
                        ],
                        Text(
                          '#${manifest.build}',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 30,
                            height: 1.2,
                            color: context.appearance.color(VectorColor.text1),
                          ),
                        ),
                        Text(
                          _channel(manifest),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: context.appearance.color(VectorColor.accent),
                          ),
                        ),
                      ],
                    ),
                    Divider(
                      height: 30,
                      color: context.appearance.color(VectorColor.stroke2),
                    ),
                    Semantics(
                      liveRegion: true,
                      header: true,
                      child: Row(
                        children: [
                          if (failed) ...[
                            VectorIcon(
                              Icons.error_outline,
                              size: 19,
                              color: context.appearance.color(
                                VectorColor.danger,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              title,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: context.appearance.color(
                                  failed
                                      ? VectorColor.danger
                                      : VectorColor.text1,
                                ),
                              ),
                            ),
                          ),
                          if (!failed && fraction != null)
                            Text(
                              '${(fraction * 100).floor()}%',
                              style: TextStyle(
                                color: context.appearance.color(
                                  VectorColor.accent,
                                ),
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (review) ...[
                      const SizedBox(height: 8),
                      Text(
                        _notes(manifest.notes),
                        style: TextStyle(
                          color: context.appearance.color(VectorColor.text2),
                          fontSize: 14,
                          height: 1.55,
                        ),
                      ),
                    ],
                    if (busy &&
                        (fraction != null ||
                            !MediaQuery.disableAnimationsOf(context)))
                      Padding(
                        padding: const EdgeInsets.only(top: 16, bottom: 3),
                        child: RepaintBoundary(
                          child: LinearProgressIndicator(
                            value: fraction,
                            minHeight: 5,
                            color: context.appearance.color(VectorColor.accent),
                            backgroundColor: context.appearance.color(
                              VectorColor.stroke3,
                            ),
                            borderRadius: BorderRadius.circular(2),
                            semanticsLabel: title,
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Text(
                      caption,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.4,
                        color: context.appearance.color(
                          review ? VectorColor.text3 : VectorColor.text2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (canClose)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 13,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: context.appearance.color(VectorColor.stroke2),
                    ),
                  ),
                ),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    TextButton(
                      autofocus: !failed,
                      style: TextButton.styleFrom(
                        foregroundColor: context.appearance.color(
                          VectorColor.text2,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                      onPressed: close,
                      child: Text(
                        review
                            ? 'Позже'
                            : failed
                            ? 'Закрыть'
                            : 'Отменить',
                      ),
                    ),
                    if (review && !widget.canInstall)
                      _primary(context, 'Скопировать ссылку', copyReleaseLink)
                    else if (widget.canInstall &&
                        (review || failed && !_helperStarted))
                      _primary(
                        context,
                        review ? 'Установить' : 'Повторить',
                        start,
                        autofocus: failed,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _notes(String notes) {
    final text = notes.trim();
    if (text.isEmpty) return 'Новая сборка Windows';
    return text
        .replaceAll(RegExp(r'^#{1,3} +', multiLine: true), '')
        .replaceAll(RegExp(r'^- +', multiLine: true), '• ');
  }
}
