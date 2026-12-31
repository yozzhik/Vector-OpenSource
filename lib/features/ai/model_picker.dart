import 'package:material_ui/material_ui.dart';

import '../../shared/vector_dialog.dart';
import '../../shared/vector_icon.dart';
import '../../shared/vector_palette.dart';
import 'local_model.dart';
import 'chatgpt.dart';

class ModelPicker extends StatefulWidget {
  const ModelPicker({super.key, required this.create, required this.current});
  final LocalModel Function() create;
  final AssistantChoice? current;
  @override
  State<ModelPicker> createState() => _ModelPickerState();
}

class _ModelPickerState extends State<ModelPicker> {
  ProviderKind mode = ProviderKind.local;
  final link = TextEditingController(), secret = TextEditingController();
  LocalModel? client;
  List<String>? names;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    mode = widget.current?.kind ?? ProviderKind.local;
    link.text = widget.current?.chatUrl ?? '';
    if (mode == ProviderKind.local) load();
  }

  @override
  void dispose() {
    link.dispose();
    secret.dispose();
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
    title: const Text('Подключение ИИ'),
    icon: Icons.auto_awesome_outlined,
    confirmLabel: switch (mode) {
      ProviderKind.chat => 'Выбрать чат',
      ProviderKind.api => 'Использовать API',
      _ => 'Обновить',
    },
    onConfirm: switch (mode) {
      ProviderKind.chat =>
        chatAddress(link.text) == null
            ? null
            : () => Navigator.pop(
                context,
                AssistantChoice.chat(chatAddress(link.text)!),
              ),
      ProviderKind.api =>
        !RegExp(r'^sk-[a-zA-Z0-9_-]{16,512}$').hasMatch(secret.text.trim())
            ? null
            : () => Navigator.pop(
                context,
                AssistantChoice.api(secret.text.trim()),
              ),
      _ => client != null ? null : load,
    },
    cancelLabel: 'Закрыть',
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final option in {
              ProviderKind.chat: 'Алиса · ChatGPT',
              ProviderKind.api: 'OpenAI API',
              ProviderKind.local: 'Ollama',
            }.entries)
              Semantics(
                selected: mode == option.key,
                child: TextButton(
                  style: vectorActionStyle(
                    appearance: context.appearance,
                    primary: mode == option.key,
                  ),
                  onPressed: () {
                    setState(() {
                      mode = option.key;
                      if (mode != ProviderKind.api) secret.clear();
                    });
                    if (mode == ProviderKind.local &&
                        client == null &&
                        names == null) {
                      load();
                    }
                  },
                  child: Text(option.value),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (mode == ProviderKind.chat) ...[
          const Text(
            'Открыть вашу Алису в ChatGPT',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'Откройте нужный диалог или GPT и скопируйте адрес из строки браузера. Оставьте поле пустым для главной страницы ChatGPT.',
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('ai-chat-url'),
            controller: link,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Ссылка на чат или GPT',
              hintText: 'https://chatgpt.com/c/…',
              errorText: chatAddress(link.text) == null
                  ? 'Нужна прямая ссылка chatgpt.com/c/… или /g/…'
                  : null,
              errorMaxLines: 2,
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Vector скопирует вопрос в буфер обмена и откроет ChatGPT. Вставьте текст и отправьте его сами. Ответ будет в вашем чате.',
          ),
        ] else if (mode == ProviderKind.api) ...[
          const Text(
            'Алиса в Vector   ·   gpt-4.1-mini',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          const Text(
            'Ответ придёт в Vector. Это отдельный помощник без памяти и настроек вашего чата. Запросы оплачиваются отдельно от подписки ChatGPT.',
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('ai-api-key'),
            controller: secret,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            autofillHints: null,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Личный ключ OpenAI API',
              hintText: 'sk-…',
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Ключ остаётся в памяти этой страницы и проверяется при первом запросе. Его можно отключить в этом окне. Не вставляйте ключ в вопрос.',
          ),
        ] else ...[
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
                onPressed: () =>
                    Navigator.pop(context, AssistantChoice.local(name)),
                icon: VectorIcon(
                  name == widget.current?.label
                      ? Icons.check
                      : Icons.arrow_forward,
                  size: 16,
                ),
                label: Text(name, overflow: TextOverflow.ellipsis),
              ),
        ],
        if (widget.current != null)
          TextButton(
            onPressed: () =>
                Navigator.pop(context, const AssistantChoice.off()),
            child: const Text('Отключить модель'),
          ),
      ],
    ),
  );
}
