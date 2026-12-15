import 'package:flutter/material.dart';

import '../../data/feed_service.dart';
import '../../data/users_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/paged_list.dart';
import '../../widgets/ui.dart';
import '../profile/other_profile_screen.dart';

/// 5g · Solicitudes de seguimiento.
class FollowRequestsScreen extends StatefulWidget {
  const FollowRequestsScreen({super.key});

  @override
  State<FollowRequestsScreen> createState() => _FollowRequestsScreenState();
}

class _FollowRequestsScreenState extends State<FollowRequestsScreen> {
  /// accepted | rejected | busy por usuario.
  final _state = <String, String>{};

  Future<void> _answer(UserSummary u, bool accept) async {
    setState(() => _state[u.id] = 'busy');
    try {
      if (accept) {
        await UsersApi.acceptRequest(u.id);
      } else {
        await UsersApi.rejectRequest(u.id);
      }
      if (mounted) {
        setState(() => _state[u.id] = accept ? 'accepted' : 'rejected');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _state.remove(u.id));
      showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (_, _) {
        // El perfil recalcula seguidores al volver.
        if (_state.values.contains('accepted')) contentChanged.value++;
      },
      child: Scaffold(
        appBar: const RHeader(
          title: 'Solicitudes',
          subtitle: 'Tu cuenta es privada: tú decides quién te sigue',
        ),
        body: LayoutBuilder(
          builder: (context, c) {
            final side = sidePadding(c.maxWidth, base: 16);
            return PagedList<FollowRequest>(
              load: (cursor) => UsersApi.followRequests(cursor: cursor),
              padding: EdgeInsets.fromLTRB(side, 10, side, 24),
              errorText: 'No se han podido cargar las solicitudes.',
              empty: const StatusView(
                icon: Icons.people_outline,
                title: 'No tienes solicitudes',
                text: 'Cuando alguien quiera seguirte aparecerá aquí.',
              ),
              itemBuilder: (context, r) {
                if (_state[r.user.id] == 'rejected') {
                  return const SizedBox.shrink();
                }
                return _row(context, r);
              },
            );
          },
        ),
      ),
    );
  }

  Widget _row(BuildContext context, FollowRequest r) {
    final u = r.user;
    final st = _state[u.id];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          InkWell(
            onTap: () => push(context, OtherProfileScreen(userId: u.id)),
            child: Avatar(name: u.name, image: u.avatarUrl, size: 46),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              onTap: () => push(context, OtherProfileScreen(userId: u.id)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    u.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: bodyStyle(context, 15, weight: FontWeight.w600),
                  ),
                  Text(
                    '@${u.username} · ${timeAgo(r.at)}',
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
          ),
          const SizedBox(width: 8),
          if (st == 'accepted')
            Text(
              '✓ Ahora te sigue',
              style: bodyStyle(
                context,
                13,
                color: RColors.success,
                weight: FontWeight.w600,
              ),
            )
          else ...[
            SizedBox(
              height: 36,
              child: FilledButton(
                onPressed: st == 'busy' ? null : () => _answer(u, true),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('Aceptar'),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              height: 36,
              child: OutlinedButton(
                onPressed: st == 'busy' ? null : () => _answer(u, false),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textSecondary,
                  side: const BorderSide(color: RColors.disabled),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: const Text('Eliminar'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
