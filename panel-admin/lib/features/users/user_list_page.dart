import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/format.dart';
import '../../core/log.dart';
import '../../core/theme.dart';
import '../../widgets/common.dart';
import '../admin/admin_api.dart';
import '../admin/admin_pages.dart' show confirmBan, confirmDeleteUser, run;
import 'users_api.dart';

/// Abre la lista de usuarios de una tarjeta (totales, activos, nuevos…).
void openUserList(BuildContext context, UsersApi api, UserSegment segment) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => UserListPage(api: api, segment: segment),
    ),
  );
}

class UserListPage extends StatefulWidget {
  const UserListPage({
    super.key,
    required this.api,
    required this.segment,
    this.embedded = false,
  });
  final UsersApi api;
  final UserSegment segment;

  /// Dentro del menú Administrador: sin barra superior y con acciones de
  /// suspender / quitar suspensión en la ficha.
  final bool embedded;

  @override
  State<UserListPage> createState() => _UserListPageState();
}

class _UserListPageState extends State<UserListPage> {
  static const _pageSize = 50;
  late UserSegment _segment = widget.segment;
  final _search = TextEditingController();
  Timer? _debounce;
  final List<AdminUser> _users = [];
  int _total = 0;
  bool _emails = true;
  bool _loading = false;
  Object? _error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    _users.clear();
    _total = 0;
    await _more();
  }

  Future<void> _more() async {
    final req = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final p = await widget.api.list(
        _segment,
        query: _search.text.trim(),
        offset: _users.length,
        limit: _pageSize,
      );
      if (req != _request || !mounted) return;
      setState(() {
        _users.addAll(p.users);
        _total = p.total;
        _emails = p.emailsAvailable;
      });
    } catch (e) {
      OpLog.error('Lista de usuarios', e);
      if (req == _request && mounted) setState(() => _error = e);
    } finally {
      if (req == _request && mounted) setState(() => _loading = false);
    }
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _reload);
  }

  @override
  Widget build(BuildContext context) {
    final list = _body(context);
    if (!widget.embedded) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: PColors.bg,
          title: Text(_segment.title),
          actions: [
            IconButton(
              tooltip: 'Actualizar',
              onPressed: _loading ? null : _reload,
              icon: const Icon(Icons.refresh),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: list,
      );
    }
    return list;
  }

  Future<void> _openUser(AdminUser u) async {
    final changed = await showUserDetail(
      context,
      u,
      admin: widget.embedded ? AdminApi(widget.api) : null,
    );
    if (changed) _reload();
  }

  Widget _body(BuildContext context) {
    return ListView(
      padding: EdgeInsets.fromLTRB(32, widget.embedded ? 32 : 8, 32, 32),
      children: [
        if (widget.embedded)
          PageHeader(
            title: 'Usuarios',
            subtitle: _loading && _users.isEmpty
                ? 'Cargando…'
                : '${fmtInt(_total)} · pulsa uno para ver su ficha, suspenderlo o quitarle la suspensión',
            actions: [
              OutlinedButton.icon(
                onPressed: _loading ? null : _reload,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Actualizar'),
              ),
            ],
          ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 320,
              child: TextField(
                controller: _search,
                onChanged: _onSearch,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Buscar por nombre o usuario',
                  isDense: true,
                ),
              ),
            ),
            DropdownButton<UserSegment>(
              value: _segment,
              underline: const SizedBox.shrink(),
              items: [
                for (final s in UserSegment.values)
                  DropdownMenuItem(value: s, child: Text(s.title)),
              ],
              onChanged: (s) {
                if (s == null) return;
                setState(() => _segment = s);
                _reload();
              },
            ),
            Text(
              _loading && _users.isEmpty
                  ? 'Cargando…'
                  : '${fmtInt(_total)} usuarios',
              style: muted,
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (!_emails)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Notice(
              message:
                  'No se han podido leer los correos de Firebase. El resto de '
                  'datos sí está al día.',
            ),
          ),
        if (_error != null)
          Notice(message: '$_error', action: 'Reintentar', onAction: _more),
        if (_users.isEmpty && !_loading && _error == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 48),
            child: Center(
              child: Text('No hay usuarios en este grupo.', style: muted),
            ),
          ),
        if (_users.isNotEmpty)
          PCard(
            padding: 0,
            child: Column(
              children: [
                const _HeaderRow(),
                for (final u in _users) ...[
                  const Divider(height: 1, color: PColors.border),
                  _UserRow(user: u, onTap: () => _openUser(u)),
                ],
              ],
            ),
          ),
        if (_users.length < _total) ...[
          const SizedBox(height: 16),
          Center(
            child: OutlinedButton(
              onPressed: _loading ? null : _more,
              child: Text(
                _loading
                    ? 'Cargando…'
                    : 'Cargar más (${fmtInt(_total - _users.length)} restantes)',
              ),
            ),
          ),
        ],
        if (_loading && _users.isEmpty)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          ),
      ],
    );
  }
}

const _cols = [3, 3, 2, 2, 1];

class _HeaderRow extends StatelessWidget {
  const _HeaderRow();
  @override
  Widget build(BuildContext context) {
    const labels = ['Usuario', 'Correo', 'Alta', 'Última actividad', 'Km'];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              flex: _cols[i],
              child: Text(
                labels[i],
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: PColors.textMuted,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _UserRow extends StatelessWidget {
  const _UserRow({required this.user, required this.onTap});
  final AdminUser user;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = user;
    return InkWell(
      onTap: onTap,
      hoverColor: PColors.cardHover,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            Expanded(
              flex: _cols[0],
              child: Row(
                children: [
                  _Initials(u.name),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                u.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (u.isAdmin) const _Tag('Admin', PColors.accent),
                            if (u.bannedUntil != null &&
                                u.bannedUntil!.isAfter(DateTime.now()))
                              const _Tag('Suspendido', PColors.red),
                          ],
                        ),
                        Text(
                          '@${u.username}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: PColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: _cols[1],
              child: Text(
                u.email ?? '—',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: PColors.textSecondary),
              ),
            ),
            Expanded(
              flex: _cols[2],
              child: Text(
                u.createdAt == null ? '—' : fmtDayLong(u.createdAt!),
                style: const TextStyle(color: PColors.textSecondary),
              ),
            ),
            Expanded(
              flex: _cols[3],
              child: Text(
                u.lastActive == null ? 'Sin datos' : ago(u.lastActive!),
                style: const TextStyle(color: PColors.textSecondary),
              ),
            ),
            Expanded(
              flex: _cols[4],
              child: Text(
                fmtInt(u.km.round()),
                style: const TextStyle(color: PColors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Initials extends StatelessWidget {
  const _Initials(this.name);
  final String name;
  @override
  Widget build(BuildContext context) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final ini = parts.take(2).map((p) => p[0].toUpperCase()).join();
    return CircleAvatar(
      radius: 17,
      backgroundColor: PColors.accent.withValues(alpha: .15),
      child: Text(
        ini.isEmpty ? '?' : ini,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: PColors.accent,
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 8),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .15),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(text, style: TextStyle(fontSize: 11, color: color)),
  );
}

/// Ficha con todos los datos de un usuario.
Future<bool> showUserDetail(
  BuildContext context,
  AdminUser u, {
  AdminApi? admin,
}) async {
  final suspended =
      u.bannedUntil != null && u.bannedUntil!.isAfter(DateTime.now());
  String date(DateTime? d) => d == null ? '—' : fmtDateTime(d);
  final rows = <(String, String)>[
    ('Correo', u.email ?? '—'),
    if (u.emailVerified != null)
      ('Correo verificado', u.emailVerified! ? 'Sí' : 'No'),
    ('Entra con', u.signIn ?? '—'),
    ('Usuario', '@${u.username}'),
    ('Provincia', u.province ?? '—'),
    ('Edad', u.age == null ? '—' : '${u.age} años'),
    ('Perfil', u.isPrivate ? 'Privado' : 'Público'),
    ('Alta', date(u.createdAt)),
    (
      'Última actividad',
      u.lastActive == null
          ? 'Sin datos'
          : '${date(u.lastActive)} (${ago(u.lastActive!)})',
    ),
    ('Último inicio de sesión', date(u.lastLogin)),
    ('Publicaciones', fmtInt(u.posts)),
    ('Salidas grabadas', fmtInt(u.rides)),
    ('Kilómetros', fmtInt(u.km.round())),
    ('Quedadas', fmtInt(u.meetups)),
    (
      'Seguidores / siguiendo',
      '${fmtInt(u.followers)} / ${fmtInt(u.following)}',
    ),
    (
      'Suspensiones',
      '${u.banCount}${u.bannedUntil != null && u.bannedUntil!.isAfter(DateTime.now()) ? ' · suspendido hasta ${date(u.bannedUntil)}' : ''}',
    ),
    if (u.disabled) ('Cuenta', 'Desactivada en Firebase'),
    ('ID', u.id),
  ];
  final changed = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Row(
        children: [
          _Initials(u.name),
          const SizedBox(width: 12),
          Expanded(child: Text(u.name, overflow: TextOverflow.ellipsis)),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (u.bio != null && u.bio!.isNotEmpty) ...[
                Text(
                  u.bio!,
                  style: const TextStyle(color: PColors.textSecondary),
                ),
                const SizedBox(height: 16),
              ],
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 190, child: Text(r.$1, style: muted)),
                      Expanded(child: SelectableText(r.$2)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (admin != null && !u.isAdmin && !suspended)
          OutlinedButton.icon(
            onPressed: () async {
              final ok = await confirmBan(
                c,
                admin,
                userId: u.id,
                name: u.name,
                banCount: u.banCount,
              );
              if (ok && c.mounted) Navigator.pop(c, true);
            },
            icon: const Icon(Icons.block, size: 18),
            label: Text(
              u.banCount >= 2
                  ? 'Suspender…'
                  : 'Suspender ${u.banCount == 0 ? 15 : 30} días',
            ),
            style: OutlinedButton.styleFrom(foregroundColor: PColors.red),
          ),
        if (admin != null && u.banCount > 0)
          OutlinedButton.icon(
            onPressed: () async {
              final ok = await run(
                c,
                'Quitar la última suspensión de ${u.name}',
                () => admin.unban(u.id),
              );
              if (ok && c.mounted) Navigator.pop(c, true);
            },
            icon: const Icon(Icons.undo, size: 18),
            label: Text(
              suspended ? 'Quitar suspensión' : 'Borrar última suspensión',
            ),
            style: OutlinedButton.styleFrom(foregroundColor: PColors.green),
          ),
        if (admin != null && !u.isAdmin)
          TextButton.icon(
            onPressed: () async {
              final ok = await confirmDeleteUser(
                c,
                admin,
                userId: u.id,
                name: u.name,
                username: u.username,
              );
              if (ok && c.mounted) Navigator.pop(c, true);
            },
            icon: const Icon(Icons.delete_outline, size: 18),
            label: const Text('Eliminar cuenta'),
            style: TextButton.styleFrom(foregroundColor: PColors.red),
          ),
        if (u.email != null)
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: u.email!));
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('Correo copiado')));
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copiar correo'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cerrar'),
        ),
      ],
    ),
  );
  return changed ?? false;
}
