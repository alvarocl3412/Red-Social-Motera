import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/clubs_service.dart';
import '../../data/uploads.dart';
import '../../data/demo.dart';
import '../../data/feed_service.dart' show monthsShort;
import '../../data/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/chat.dart';
import '../../widgets/ui.dart';
import '../meetups/meetup_detail_screen.dart';
import 'club_screen.dart';

/// 4d · Chat del club (solo miembros).
class ClubChatScreen extends StatefulWidget {
  const ClubChatScreen({super.key, required this.club});

  final Club club;

  /// Cada cuánto se buscan mensajes nuevos con la pantalla abierta.
  static Duration pollEvery = const Duration(seconds: 10);

  @override
  State<ClubChatScreen> createState() => _ClubChatScreenState();
}

class _ClubChatScreenState extends State<ClubChatScreen> {
  /// Del más nuevo al más antiguo (la lista se pinta al revés).
  final List<ClubMessage> _msgs = [];
  String? _cursor;
  bool _loading = true;
  bool _loadingOlder = false;
  String? _error;
  DemoMeetup? _next;
  Timer? _poll;

  String get _id => widget.club.id;

  @override
  void initState() {
    super.initState();
    Session.me().then((_) {
      if (mounted) setState(() {});
    }).ignore();
    _load();
    ClubsApi.meetups(_id)
        .then((p) {
          if (mounted && p.items.isNotEmpty) {
            setState(() => _next = p.items.first);
          }
        })
        .catchError((_) {});
    _poll = Timer.periodic(ClubChatScreen.pollEvery, (_) => _newer());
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
      final page = await ClubsApi.messages(_id);
      if (!mounted) return;
      setState(() {
        _msgs
          ..clear()
          ..addAll(page.items);
        _cursor = page.nextCursor;
        _loading = false;
      });
      ClubsApi.markRead(_id).catchError((_) {});
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = errorText(e, 'No se ha podido cargar el chat.');
      });
    }
  }

  /// Mensajes llegados desde la última carga.
  Future<void> _newer() async {
    if (_loading || _error != null) return;
    try {
      final page = await ClubsApi.messages(_id);
      if (!mounted) return;
      final known = _msgs.map((m) => m.id).toSet();
      final fresh = page.items.where((m) => !known.contains(m.id)).toList();
      if (fresh.isEmpty) return;
      setState(() => _msgs.insertAll(0, fresh));
      ClubsApi.markRead(_id).catchError((_) {});
    } catch (_) {}
  }

  Future<void> _older() async {
    final cursor = _cursor;
    if (cursor == null || _loadingOlder) return;
    setState(() => _loadingOlder = true);
    try {
      final page = await ClubsApi.messages(_id, cursor: cursor);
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
    final t = text.trim();
    if (t.isEmpty) return;
    try {
      final m = await ClubsApi.send(_id, t);
      if (mounted) setState(() => _msgs.insert(0, m));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e, 'No se ha podido enviar.'));
    }
  }

  Future<void> _sendPhoto(ImageSource source) async {
    try {
      final photo = await Uploads.pickPhoto(source: source);
      if (photo == null) return;
      final key = await Uploads.upload('message_image', photo.bytes);
      final m = await ClubsApi.sendPhoto(_id, key);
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
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(t.year, t.month, t.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'Hoy';
    if (diff == 1) return 'Ayer';
    return '${t.day} ${monthsShort[t.month - 1]}';
  }

  @override
  Widget build(BuildContext context) {
    final club = widget.club;
    final me = Session.cached?.id;
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: Material(
          color: RColors.sheet,
          child: SafeArea(
            bottom: false,
            child: Container(
              height: 64,
              padding: const EdgeInsets.only(left: 4, right: 12),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  const RBackButton(),
                  InkWell(
                    onTap: () => push(
                      context,
                      ClubScreen(clubId: club.id, initial: club),
                    ),
                    child: ClubLogo(
                      initials: club.initials,
                      size: 40,
                      round: true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          club.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle(context, 16),
                        ),
                        Text(
                          'Chat del club · ${club.memberCount == 1 ? '1 miembro' : '${club.memberCount} miembros'}',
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
        ),
      ),
      body: Column(
        children: [
          if (_next != null) _nextMeetup(context, _next!),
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
                  return const Center(
                    child: StatusView(
                      icon: Icons.forum_outlined,
                      title: 'Aún no hay mensajes',
                      text: '¡Saluda al resto del club!',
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
                      final mine = m.senderId == me;
                      return Column(
                        children: [
                          if (newDay) DayDivider(_day(m.at)),
                          ChatBubble(
                            text: m.text,
                            time: _time(m.at),
                            mine: mine,
                            author: mine ? null : m.sender,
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
          ChatComposer(
            hint: 'Escribe al club…',
            onSend: _send,
            onPhoto: _sendPhoto,
          ),
        ],
      ),
    );
  }

  Widget _nextMeetup(BuildContext context, DemoMeetup m) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
    child: RCard(
      color: RColors.accentSoft,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: () =>
          push(context, MeetupDetailScreen(meetupId: m.id, initial: m)),
      child: Row(
        children: [
          const Icon(Icons.event_outlined, color: AppColors.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PRÓXIMA QUEDADA DEL CLUB',
                  style: bodyStyle(
                    context,
                    10.5,
                    color: RColors.accentLight,
                    weight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${m.title} · ${m.when}, ${m.day} ${m.month}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: bodyStyle(context, 13.5, weight: FontWeight.w600),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: RColors.accentLight),
        ],
      ),
    ),
  );
}
