import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/feed_service.dart' show monthsShort;
import '../../data/messages_service.dart';
import '../../data/uploads.dart';
import '../../data/session.dart';
import '../../data/users_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/chat.dart';
import '../../widgets/ui.dart';
import '../posts/shared_post_preview.dart';
import '../profile/other_profile_screen.dart';

/// 7b · Conversación privada. Se abre con un chat que ya existe o con la
/// persona a la que quiero escribir (entonces se crea o recupera el chat).
class ConversationScreen extends StatefulWidget {
  const ConversationScreen({super.key, this.conversation, this.user})
    : assert(conversation != null || user != null);

  final Conversation? conversation;
  final UserSummary? user;

  /// Cada cuánto se buscan mensajes nuevos con la pantalla abierta.
  static Duration pollEvery = const Duration(seconds: 8);

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  late Conversation? _conv = widget.conversation;
  late final UserSummary _other = widget.conversation?.other ?? widget.user!;

  /// Del más nuevo al más antiguo (la lista se pinta al revés).
  final List<DirectMessage> _msgs = [];
  String? _cursor;
  bool _loading = true;
  bool _loadingOlder = false;
  String? _error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    Session.me().then((_) {
      if (mounted) setState(() {});
    }).ignore();
    _load();
    _poll = Timer.periodic(ConversationScreen.pollEvery, (_) => _newer());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final conv = _conv ??= await MessagesApi.open(_other.id);
      final page = await MessagesApi.messages(conv.id);
      if (!mounted) return;
      setState(() {
        _msgs
          ..clear()
          ..addAll(page.items);
        _cursor = page.nextCursor;
        _loading = false;
      });
      MessagesApi.markRead(conv.id).catchError((_) {});
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = errorText(e, 'No se ha podido abrir el chat.');
      });
    }
  }

  Future<void> _newer() async {
    final conv = _conv;
    if (conv == null || _loading || _error != null) return;
    try {
      final page = await MessagesApi.messages(conv.id);
      if (!mounted) return;
      final known = _msgs.map((m) => m.id).toSet();
      final fresh = page.items.where((m) => !known.contains(m.id)).toList();
      if (fresh.isEmpty) return;
      setState(() => _msgs.insertAll(0, fresh));
      MessagesApi.markRead(conv.id).catchError((_) {});
    } catch (_) {}
  }

  Future<void> _older() async {
    final conv = _conv;
    final cursor = _cursor;
    if (conv == null || cursor == null || _loadingOlder) return;
    setState(() => _loadingOlder = true);
    try {
      final page = await MessagesApi.messages(conv.id, cursor: cursor);
      if (!mounted) return;
      setState(() {
        _msgs.addAll(page.items);
        _cursor = page.nextCursor;
      });
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _send(String text) async {
    final conv = _conv;
    final t = text.trim();
    if (conv == null || t.isEmpty) return;
    try {
      final m = await MessagesApi.send(conv.id, t);
      if (mounted) setState(() => _msgs.insert(0, m));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e, 'No se ha podido enviar.'));
    }
  }

  Future<void> _sendPhoto(ImageSource source) async {
    final conv = _conv;
    if (conv == null) return;
    try {
      final photo = await Uploads.pickPhoto(source: source);
      if (photo == null) return;
      final key = await Uploads.upload('message_image', photo.bytes);
      final m = await MessagesApi.sendPhoto(conv.id, key);
      if (mounted) setState(() => _msgs.insert(0, m));
    } catch (e) {
      if (mounted) {
        showSnack(context, errorText(e, 'No se ha podido enviar la foto.'));
      }
    }
  }

  String _time(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  String _day(DateTime t) {
    final now = DateTime.now();
    final diff = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(t.year, t.month, t.day)).inDays;
    if (diff == 0) return 'Hoy';
    if (diff == 1) return 'Ayer';
    return '${t.day} ${monthsShort[t.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final me = Session.cached?.id;
    final u = _other;
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: Material(
          color: RColors.sheet,
          child: SafeArea(
            bottom: false,
            child: Container(
              height: 64,
              padding: const EdgeInsets.only(left: 4, right: 4),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  const RBackButton(),
                  Expanded(
                    child: InkWell(
                      onTap: () =>
                          push(context, OtherProfileScreen(userId: u.id)),
                      child: Row(
                        children: [
                          Avatar(name: u.name, image: u.avatarUrl, size: 40),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  u.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: titleStyle(context, 16),
                                ),
                                Text(
                                  '@${u.username}',
                                  style: bodyStyle(
                                    context,
                                    12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) {
                final side = sidePadding(c.maxWidth, base: 12);
                if (_loading) return const StatusView.loading();
                if (_error != null) {
                  return Center(
                    child: StatusView.error(message: _error!, onAction: _load),
                  );
                }
                if (_msgs.isEmpty) {
                  return Center(
                    child: StatusView(
                      icon: Icons.chat_bubble_outline,
                      title: 'Aún no habéis hablado',
                      text:
                          'Escribe a ${u.name.split(' ').first} para empezar.',
                    ),
                  );
                }
                return NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n.metrics.extentAfter < 300) _older();
                    return false;
                  },
                  child: ListView.builder(
                    reverse: true,
                    padding: EdgeInsets.fromLTRB(side, 10, side, 12),
                    itemCount: _msgs.length + (_cursor != null ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i == _msgs.length) {
                        return const Padding(
                          padding: EdgeInsets.all(12),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: AppColors.accent,
                            ),
                          ),
                        );
                      }
                      final m = _msgs[i];
                      final older = i + 1 < _msgs.length ? _msgs[i + 1] : null;
                      final newDay =
                          older == null || _day(older.at) != _day(m.at);
                      return Column(
                        children: [
                          if (newDay) DayDivider(_day(m.at)),
                          ChatBubble(
                            text: sharedPostId(m.text) == null
                                ? m.text ?? ''
                                : '',
                            attachment: sharedPostId(m.text) == null
                                ? null
                                : SharedPostPreview(
                                    postId: sharedPostId(m.text)!,
                                  ),
                            time: _time(m.at),
                            mine: m.senderId == me,
                            photo: m.imageUrl,
                          ),
                        ],
                      );
                    },
                  ),
                );
              },
            ),
          ),
          if (_conv != null && _error == null)
            ChatComposer(onSend: _send, onPhoto: _sendPhoto),
        ],
      ),
    );
  }
}
