import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/coach_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/pwa_ui.dart';

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key, this.ticketId});
  final int? ticketId;
  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  List<Json> tickets = [];
  Json ticket = {};
  String? error;
  bool loading = true, sending = false;
  final input = TextEditingController();
  Timer? timer;
  @override
  void initState() {
    super.initState();
    load();
    if (widget.ticketId != null) {
      timer = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted) load(silent: true);
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    super.dispose();
  }

  Future<void> load({bool silent = false}) async {
    try {
      final result = await context.read<CoachStore>().api.get(
        '/support/tickets${widget.ticketId == null ? '' : '/${widget.ticketId}'}',
      );
      if (mounted) {
        setState(() {
          if (widget.ticketId == null) {
            tickets = objects(result);
          } else {
            ticket = object(result);
          }
          loading = false;
          error = null;
        });
      }
    } catch (e) {
      if (mounted && !silent) {
        setState(() {
          loading = false;
          error = e.toString();
        });
      }
    }
  }

  Future<void> send() async {
    if (sending || input.text.trim().isEmpty) return;
    setState(() => sending = true);
    final store = context.read<CoachStore>();
    await perform(context, () async {
      final path = widget.ticketId == null
          ? '/support/tickets'
          : '/support/tickets/${widget.ticketId}/messages';
      await store.api.post(path, {'body': input.text.trim()});
      input.clear();
      await load();
      await store.badges();
    });
    if (mounted) setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = colorsOf(context);
    return StandalonePage(
      title: tr(context, 'support.title'),
      body: PageBody(
        refresh: load,
        children: [
          if (loading) const LinearProgressIndicator(minHeight: 2),
          if (error != null)
            PwaCard(
              child: Column(
                children: [
                  Text(error!, style: TextStyle(color: c.red)),
                  TextButton(onPressed: load, child: const Text('Повторить')),
                ],
              ),
            ),
          if (widget.ticketId == null) ...[
            for (final t in tickets)
              PwaCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.forum_outlined,
                    color: t['has_unread'] == true ? c.brand : c.text3,
                  ),
                  title: Text(
                    t['preview']?.toString() ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    fmtDate(context, t['created_at']) +
                        (t['status'] == 'open' ? ' · Открыто' : ' · Закрыто'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            SupportScreen(ticketId: number(t['id']).toInt()),
                      ),
                    );
                    if (mounted) load();
                  },
                ),
              ),
          ] else ...[
            PwaCard(
              child: Text(
                ticket['status'] == 'closed'
                    ? 'Обращение закрыто'
                    : 'Обращение открыто',
                style: TextStyle(
                  color: ticket['status'] == 'closed' ? c.text3 : c.green,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            for (final message in objects(ticket['messages']))
              PwaCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${message['is_staff'] == true ? 'Поддержка' : 'Вы'} · ${fmtDate(context, message['created_at'], 'd MMM HH:mm')}',
                      style: TextStyle(fontSize: 10, color: c.text3),
                    ),
                    const SizedBox(height: 8),
                    SelectableText(message['body']?.toString() ?? ''),
                  ],
                ),
              ),
          ],
          if (widget.ticketId == null || ticket['status'] == 'open')
            PwaCard(
              title: widget.ticketId == null ? 'Новое обращение' : 'Ваш ответ',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: input,
                    maxLines: 5,
                    maxLength: 5000,
                    decoration: InputDecoration(
                      hintText: tr(context, 'support.replyPlaceholder'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: sending ? null : send,
                    child: Text(
                      sending ? 'Отправляем…' : tr(context, 'support.send'),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
