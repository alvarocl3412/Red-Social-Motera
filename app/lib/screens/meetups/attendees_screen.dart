import 'package:flutter/material.dart';

import '../../data/demo.dart';
import '../../data/meetups_service.dart';
import '../../data/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';
import '../profile/other_profile_screen.dart';
import '../routes/routes_screen.dart' show SegmentedTabs;

/// 4g · Apuntados: quién va y quién ha dicho «Quizá».
class AttendeesScreen extends StatefulWidget {
  const AttendeesScreen({super.key, required this.meetup});

  final DemoMeetup meetup;

  @override
  State<AttendeesScreen> createState() => _AttendeesScreenState();
}

class _AttendeesScreenState extends State<AttendeesScreen> {
  int _tab = 0;
  String _q = '';
  final List<Attendee> _all = [];
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await MeetupsApi.attendees(widget.meetup.id);
      if (!mounted) return;
      setState(() {
        _all
          ..clear()
          ..addAll(page.items);
        _cursor = page.nextCursor;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = errorText(e, 'No se han podido cargar los apuntados.');
      });
    }
  }

  Future<void> _more() async {
    final cursor = _cursor;
    if (cursor == null || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await MeetupsApi.attendees(widget.meetup.id, cursor: cursor);
      if (!mounted) return;
      setState(() {
        _all.addAll(page.items);
        _cursor = page.nextCursor;
      });
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.meetup;
    final going = _all.where((a) => !a.maybe).toList();
    final maybe = _all.where((a) => a.maybe).toList();
    final q = _q.trim().toLowerCase();
    final list = (_tab == 0 ? going : maybe)
        .where(
          (a) =>
              q.isEmpty ||
              '${a.name} ${a.username} ${a.bike ?? ''}'.toLowerCase().contains(
                q,
              ),
        )
        .toList();
    final max = m.maxAttendees;
    return Scaffold(
      appBar: RHeader(
        title: 'Apuntados',
        subtitle: '${m.title} · ${m.when}, ${m.day} ${m.month}',
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          return RefreshIndicator(
            color: AppColors.accent,
            onRefresh: _load,
            child: ListView(
              padding: EdgeInsets.fromLTRB(side, 14, side, 24),
              children: [
                RCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${m.going}',
                            style: titleStyle(context, 30).copyWith(height: 1),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              max == null ? 'van' : 'van de $max plazas',
                              style: bodyStyle(
                                context,
                                13,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                          if (max != null)
                            Text(
                              'Quedan ${(max - m.going).clamp(0, 1000)}',
                              style: bodyStyle(
                                context,
                                13,
                                color: AppColors.accent,
                                weight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      if (max != null) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (m.going / max).clamp(0, 1).toDouble(),
                            minHeight: 8,
                            color: AppColors.accent,
                            backgroundColor: AppColors.border,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SegmentedTabs(
                  labels: ['Van (${going.length})', 'Quizá (${maybe.length})'],
                  index: _tab,
                  onChanged: (i) => setState(() => _tab = i),
                ),
                const SizedBox(height: 12),
                TextField(
                  onChanged: (v) => setState(() => _q = v),
                  decoration: rInput(
                    context,
                    'Buscar por nombre o moto',
                    prefixIcon: const Icon(
                      Icons.search,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (_loading)
                  const StatusView.loading()
                else if (_error != null)
                  StatusView.error(message: _error!, onAction: _load)
                else if (list.isEmpty)
                  StatusView(
                    icon: Icons.group_outlined,
                    title: q.isNotEmpty
                        ? 'Nadie coincide con «$_q»'
                        : _tab == 0
                        ? 'Aún no va nadie'
                        : 'Nadie ha dicho «quizá»',
                  )
                else
                  for (final a in list) _personRow(context, a),
                if (_cursor != null)
                  Center(
                    child: _loadingMore
                        ? const CircularProgressIndicator(
                            color: AppColors.accent,
                          )
                        : TextButton(
                            onPressed: _more,
                            child: const Text('Ver más'),
                          ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _personRow(BuildContext context, Attendee a) {
    final me = a.id == Session.cached?.id;
    final organizer = a.id == widget.meetup.organizerId;
    return InkWell(
      onTap: me
          ? null
          : () => push(
              context,
              OtherProfileScreen(userId: a.id, isPrivate: a.isPrivate),
            ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Avatar(name: a.name, image: a.avatarUrl, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        me ? 'Tú' : a.name,
                        style: bodyStyle(context, 15, weight: FontWeight.w600),
                      ),
                      if (a.isPrivate)
                        const Icon(
                          Icons.lock_outline,
                          size: 14,
                          color: AppColors.textSecondary,
                        ),
                      if (organizer)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: RColors.accentSoft,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            'ORGANIZA',
                            style: bodyStyle(
                              context,
                              10,
                              color: RColors.accentLight,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  Text(
                    a.bike == null
                        ? '@${a.username}'
                        : '@${a.username} · ${a.bike}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle(
                      context,
                      12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (!me)
              const Icon(Icons.chevron_right, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}
