import 'package:material_ui/material_ui.dart';

import '../../shared/vector_dialog.dart';
import '../../shared/vector_icon.dart';
import 'local_model.dart';

class ModelPicker extends StatefulWidget {
  const ModelPicker({super.key, required this.create, required this.current});
  final LocalModel Function() create;
  final String? current;
  @override
  State<ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<ModelPicker> {
  LocalModel? client;
  List<String>? names;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    client?.close();
    super.dispose();
  }

  Future<void> load() async {
    final api = client = widget.create();
    setState(() {
      failed = false;
      names = null;
    });
    try {
      final models = await api.models();
      if (mounted) setState(() => names = models);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    } finally {
      api.close();
      client = null;
    }
  }

  @override
  Widget build(BuildContext context) => VectorDialog(
    title: const Text('Локальная модель'),
    icon: Icons.auto_awesome_outlined,
    confirmLabel: 'Обновить',
    onConfirm: client != null ? null : load,
    cancelLabel: 'Закрыть',
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Ollama   ·   127.0.0.1:11434',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        const Text(
          'Выбор действует в этой вкладке. После отправки сервис получит вопрос, выбранные названия и статусы. Проверьте, что доверяете локальному сервису.',
        ),
        const SizedBox(height: 14),
        if (failed)
          const Text(
            'Нет связи с Ollama. Запустите приложение Ollama на компьютере и нажмите «Обновить».',
          )
        else if (names == null)
          const LinearProgressIndicator()
        else if (names!.isEmpty)
          const Text(
            'Локальные модели не найдены. Установите текстовую модель в Ollama и обновите список.',
          )
        else
          for (final name in names!)
            TextButton.icon(
              onPressed: () => Navigator.pop(context, name),
              icon: VectorIcon(
                name == widget.current ? Icons.check : Icons.arrow_forward,
                size: 16,
              ),
              label: Text(name, overflow: TextOverflow.ellipsis),
            ),
        if (widget.current != null)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Отключить модель'),
          ),
      ],
    ),
  );
}
