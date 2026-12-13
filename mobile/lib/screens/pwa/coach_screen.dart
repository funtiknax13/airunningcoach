import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../state/app_settings.dart';
import '../../state/coach_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/pwa_ui.dart';

class CoachScreen extends StatefulWidget {
  const CoachScreen({super.key, required this.onOpenPlan});
  final VoidCallback onOpenPlan;
  @override
  State<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends State<CoachScreen> {
  final text = TextEditingController(), scroll = ScrollController();
  bool confirming = false;
  @override
  void dispose() {
    text.dispose();
    scroll.dispose();
    super.dispose();
  }

  void bottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && scroll.hasClients) {
      scroll.animateTo(
        scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  });
  Future<void> send() async {
    final value = text.text.trim();
    final store = context.read<CoachStore>();
    if (value.isEmpty || store.sending || store.loading.contains('chat')) {
      return;
    }
    text.clear();
    bottom();
    final sending = store.send(value, context.read<AppSettings>().language);
    bottom();
    await perform(context, () => sending);
    bottom();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<CoachStore>();
    final c = colorsOf(context);
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: store.loadMessages,
            child: ListView(
              controller: scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              children: [
                PwaCard(
                  title: tr(context, 'chat.title'),
                  icon: Icons.smart_toy_outlined,
                  padding: 14,
                  child: Column(
                    children: [
                      LoadNotice('chat', retry: store.loadMessages),
                      if (store.messages.isEmpty)
                        _bubble(context, {
                          'role': 'ai',
                          'content': tr(context, 'chat.greeting'),
                        }),
                      for (final message in store.messages)
                        _bubble(context, message),
                      if (store.sending)
                        Container(
                          margin: const EdgeInsets.only(top: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: c.surface2,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Row(
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Тренер готовит ответ…',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                if (store.limits.isNotEmpty)
                  PwaCard(
                    title: 'Доступные запросы',
                    icon: Icons.speed_outlined,
                    child: Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [
                        for (final key in ['chat', 'plan'])
                          Text(
                            '${key == 'chat' ? 'Чат: ' : 'Планы: '}${(number(object(store.limits[key])['limit']) - number(object(store.limits[key])['used'])).clamp(0, double.infinity).toInt()} / ${object(store.limits[key])['limit']}',
                            style: TextStyle(color: c.text2, fontSize: 12),
                          ),
                      ],
                    ),
                  ),
                if (store.insights['ai_insights'] is List)
                  PwaCard(
                    title: tr(context, 'ai.title'),
                    icon: Icons.lightbulb_outline,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final insight
                            in store.insights['ai_insights'] as List)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text(
                              insight.toString(),
                              style: TextStyle(fontSize: 13, color: c.text2),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: c.surface,
            border: Border(top: BorderSide(color: c.border)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: text,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => send(),
                  decoration: InputDecoration(
                    hintText: tr(context, 'chat.placeholder'),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: store.sending || store.loading.contains('chat')
                    ? null
                    : send,
                tooltip: 'Отправить',
                icon: const Icon(Icons.send_rounded, size: 20),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _bubble(BuildContext context, Json message) {
    final c = colorsOf(context), store = context.read<CoachStore>();
    final user = message['role'] == 'user';
    final draft = object(message['plan_draft']);
    final state = message['context_type'];
    return Align(
      alignment: user ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(maxWidth: 620),
        decoration: BoxDecoration(
          color: user ? c.brand : c.surface2,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (user)
              Text(
                message['content']?.toString() ?? '',
                style: const TextStyle(color: Colors.white, fontSize: 13),
              )
            else
              MarkdownBody(
                data: message['content']?.toString() ?? '',
                selectable: true,
                styleSheet: MarkdownStyleSheet(
                  p: TextStyle(color: c.text, fontSize: 13, height: 1.55),
                ),
                onTapLink: (_, href, _) {
                  final uri = Uri.tryParse(href ?? '');
                  if (uri == null) return;
                  if (uri.host == 'airunningcoach.pro' &&
                      uri.path == '/training') {
                    widget.onOpenPlan();
                    return;
                  }
                  if (['https', 'http'].contains(uri.scheme)) {
                    launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
              ),
            if (message['failed'] == true)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Ответ не получен. Потяните историю вниз для обновления.',
                  style: TextStyle(color: Colors.white, fontSize: 10),
                ),
              ),
            if (state == 'plan_generated' || state == 'plan_proposal_confirmed')
              TextButton(
                onPressed: widget.onOpenPlan,
                child: const Text('📅 Открыть план тренировок →'),
              ),
            if (draft.isNotEmpty &&
                [
                  'plan_proposal',
                  'plan_proposal_confirmed',
                  'plan_proposal_superseded',
                ].contains(state)) ...[
              const SizedBox(height: 14),
              Text(
                '${fmtDate(context, draft['start'], 'd MMM')} · Предложение недели',
                style: TextStyle(color: c.brand, fontWeight: FontWeight.w800),
              ),
              for (var i = 0; i < objects(draft['workouts']).length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 52,
                        child: Text(
                          fmtDate(
                            context,
                            dateOf(draft['start'])!
                                .add(Duration(days: i))
                                .toIso8601String(),
                            'E d',
                          ),
                          style: TextStyle(fontSize: 10, color: c.text3),
                        ),
                      ),
                      Expanded(
                        child: WorkoutContent(
                          objects(draft['workouts'])[i],
                          compact: true,
                        ),
                      ),
                    ],
                  ),
                ),
              if (state == 'plan_proposal' &&
                  identical(message, store.messages.last))
                FilledButton(
                  onPressed: confirming
                      ? null
                      : () async {
                          setState(() => confirming = true);
                          await perform(
                            context,
                            () => store.confirm(message),
                            success: 'План сохранён',
                          );
                          if (mounted) setState(() => confirming = false);
                          bottom();
                        },
                  child: Text(
                    confirming ? 'Сохраняем…' : tr(context, 'chat.confirmWeek'),
                  ),
                ),
              if (state == 'plan_proposal_superseded')
                Text(
                  'Предложение обновлено',
                  style: TextStyle(fontSize: 11, color: c.text3),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
