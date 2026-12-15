import 'package:flutter/material.dart';

import '../../data/api_client.dart';
import '../../data/catalog.dart';
import '../../data/feed_service.dart';
import '../../data/session.dart';
import '../../data/uploads.dart';
import '../../data/users_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/chat.dart' show pickPhotoSource;
import '../../widgets/setting_switch.dart';
import '../../widgets/ui.dart';

/// Carga mi perfil y abre la edición (desde Ajustes).
Future<void> openEditProfile(BuildContext context) async {
  try {
    final p = await UsersApi.me();
    if (!context.mounted) return;
    final fresh = await Navigator.of(context).push<UserProfile>(
      MaterialPageRoute(builder: (_) => EditProfileScreen(profile: p)),
    );
    if (fresh != null) contentChanged.value++;
  } catch (e) {
    if (context.mounted) showSnack(context, errorText(e));
  }
}

/// 5c · Editar perfil.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, required this.profile});

  /// Perfil actual; al guardar se devuelve el nuevo con Navigator.pop.
  final UserProfile profile;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late final UserProfile _orig = widget.profile;
  late final _name = TextEditingController(text: _orig.name);
  late final _user = TextEditingController(text: _orig.username);
  late final _bio = TextEditingController(text: _orig.bio ?? '');
  late String? _province = _orig.province;
  late final _tags = <String>{..._orig.tagSlugs};
  late bool _private = _orig.isPrivate;
  bool _saving = false;

  /// Foto actual (URL) y si se está subiendo una nueva. La foto se guarda en
  /// cuanto se elige, sin esperar a «Guardar».
  late String? _avatar = _orig.avatarUrl;
  bool _avatarBusy = false;
  bool _avatarChanged = false;

  Future<void> _changeAvatar() async {
    final source = await pickPhotoSource(
      context,
      onRemove: _avatar == null ? null : () => _setAvatar(null),
    );
    if (source == null) return;
    try {
      final photo = await Uploads.pickPhoto(source: source, maxSide: 800);
      if (photo == null) return;
      setState(() => _avatarBusy = true);
      final key = await Uploads.upload('avatar', photo.bytes);
      await _setAvatar(key);
    } catch (e) {
      if (mounted) {
        showSnack(context, errorText(e, 'No se ha podido cambiar la foto.'));
      }
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  Future<void> _setAvatar(String? key) async {
    setState(() => _avatarBusy = true);
    try {
      final fresh = await UsersApi.updateMe({'avatar_key': key});
      Session.clear();
      Session.me().ignore();
      contentChanged.value++;
      _avatarChanged = true;
      if (mounted) setState(() => _avatar = fresh.avatarUrl);
    } catch (e) {
      if (mounted) {
        showSnack(context, errorText(e, 'No se ha podido cambiar la foto.'));
      }
    } finally {
      if (mounted) setState(() => _avatarBusy = false);
    }
  }

  /// Usuario que la API ha dicho que ya existe.
  String? _taken;

  @override
  void initState() {
    super.initState();
    _user.addListener(() => setState(() {}));
    _name.addListener(() => setState(() {}));
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final user = _user.text.trim().toLowerCase();
    final bio = _bio.text.trim();
    final changes = <String, Object?>{
      if (name != _orig.name) 'display_name': name,
      if (user != _orig.username) 'username': user,
      if (bio != (_orig.bio ?? '')) 'bio': bio.isEmpty ? null : bio,
      if (_private != _orig.isPrivate) 'is_private': _private,
      if (_province != null && _province != _orig.province)
        'province_id': kProvinceIds[_province],
    };
    final tagsChanged =
        _tags.length != _orig.tagSlugs.length ||
        !_tags.containsAll(_orig.tagSlugs);
    if (changes.isEmpty && !tagsChanged) {
      Navigator.of(context).pop(_avatarChanged ? await UsersApi.me() : null);
      return;
    }
    setState(() => _saving = true);
    try {
      if (tagsChanged) await UsersApi.setTags(_tags);
      final fresh = changes.isEmpty
          ? await UsersApi.me()
          : await UsersApi.updateMe(changes);
      if (!mounted) return;
      showSnack(context, 'Perfil guardado');
      Navigator.of(context).pop(fresh);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'USERNAME_TAKEN') {
        setState(() => _taken = user);
      } else {
        showSnack(context, e.message);
      }
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _user.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _pickProvince() async {
    final p = await showRSheet<String>(
      context,
      title: 'Provincia',
      builder: (ctx) => ListView(
        children: [
          for (final p in kProvinces)
            ListTile(
              title: Text(p),
              trailing: p == _province
                  ? const Icon(Icons.check, color: AppColors.accent)
                  : null,
              onTap: () => Navigator.of(ctx).pop(p),
            ),
        ],
      ),
    );
    if (p != null) setState(() => _province = p);
  }

  Future<void> _pickTags() async {
    await showRSheet<void>(
      context,
      title: 'Tus etiquetas',
      heightFactor: .8,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          Widget group(String title, List<RiderTag> tags) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionLabel(title),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in tags)
                    RChip(
                      label: t.name,
                      selected: _tags.contains(t.slug),
                      onTap: () {
                        setState(() {
                          if (_tags.contains(t.slug)) {
                            _tags.remove(t.slug);
                          } else if (_tags.length < kMaxRiderTags) {
                            _tags.add(t.slug);
                          }
                        });
                        setSheet(() {});
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              Text(
                'Elige hasta $kMaxRiderTags · ${_tags.length} de $kMaxRiderTags',
                style: bodyStyle(ctx, 13, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 12),
              group('Tu moto', kBikeTags),
              group('Tu estilo', kStyleTags),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = _user.text.trim().toLowerCase();
    final bad = !RegExp(r'^[a-z0-9_.]{3,30}$').hasMatch(u);
    final taken = _taken == u;
    final ok = !bad && !taken && _name.text.trim().isNotEmpty && !_saving;
    final names = [
      for (final t in [...kBikeTags, ...kStyleTags])
        if (_tags.contains(t.slug)) t.name,
    ];
    return Scaffold(
      appBar: RHeader(
        title: 'Editar perfil',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: FilledButton(
              onPressed: ok ? _save : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                disabledBackgroundColor: RColors.disabled,
                shape: const StadiumBorder(),
              ),
              child: Text(_saving ? 'Guardando…' : 'Guardar'),
            ),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 20);
          return ListView(
            padding: EdgeInsets.fromLTRB(side, 18, side, 32),
            children: [
              Center(
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Avatar(
                      name: _orig.name,
                      image: _avatar,
                      size: 92,
                      ring: true,
                    ),
                    if (_avatarBusy)
                      const SizedBox(
                        width: 92,
                        height: 92,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      ),
                  ],
                ),
              ),
              Center(
                child: TextButton.icon(
                  onPressed: _avatarBusy ? null : _changeAvatar,
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: Text(_avatar == null ? 'Poner foto' : 'Cambiar foto'),
                ),
              ),
              const SizedBox(height: 8),
              LabeledField(
                label: 'Nombre',
                child: TextField(
                  controller: _name,
                  maxLength: 50,
                  decoration: rInput(
                    context,
                    'Tu nombre',
                  ).copyWith(counterText: ''),
                ),
              ),
              const SizedBox(height: 14),
              LabeledField(
                label: 'Usuario',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _user,
                      maxLength: 30,
                      autocorrect: false,
                      onChanged: (v) {
                        if (v.contains('@')) _user.text = v.replaceAll('@', '');
                      },
                      decoration:
                          rInput(
                            context,
                            'usuario',
                            prefixIcon: Padding(
                              padding: const EdgeInsets.only(
                                left: 14,
                                right: 2,
                              ),
                              child: Text(
                                '@',
                                style: bodyStyle(
                                  context,
                                  15,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ).copyWith(
                            counterText: '',
                            prefixIconConstraints: const BoxConstraints(
                              minWidth: 0,
                              minHeight: 0,
                            ),
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      bad
                          ? 'De 3 a 30 letras, números, _ o .'
                          : taken
                          ? 'Ese usuario ya existe'
                          : u == _orig.username
                          ? 'Tu usuario actual'
                          : 'Se comprobará al guardar',
                      style: bodyStyle(
                        context,
                        12.5,
                        color: bad || taken
                            ? RColors.danger
                            : AppColors.textSecondary,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              LabeledField(
                label: 'Sobre ti',
                child: TextField(
                  controller: _bio,
                  minLines: 2,
                  maxLines: 5,
                  maxLength: 160,
                  decoration: rInput(context, 'Cuéntanos qué te gusta rodar'),
                ),
              ),
              const SizedBox(height: 6),
              LabeledField(
                label: 'Provincia',
                child: Material(
                  color: AppColors.surface,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: AppColors.border),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _pickProvince,
                    child: SizedBox(
                      height: 52,
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              _province ?? 'Elige tu provincia',
                              style: bodyStyle(context, 15),
                            ),
                          ),
                          const Icon(
                            Icons.chevron_right,
                            color: AppColors.textMuted,
                          ),
                          const SizedBox(width: 8),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Etiquetas · ${_tags.length} de $kMaxRiderTags',
                      style: bodyStyle(context, 14, weight: FontWeight.w600),
                    ),
                  ),
                  TextButton(
                    onPressed: _pickTags,
                    child: const Text('Cambiar ›'),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final n in names)
                    RChip(label: n, selected: true, onTap: _pickTags),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(color: AppColors.border),
              SettingSwitch(
                title: 'Cuenta privada',
                subtitle: _private
                    ? 'Solo tus seguidores ven tus publicaciones y rutas. Tendrás que aceptar a quien te siga.'
                    : 'Cualquiera puede ver tus publicaciones y rutas públicas.',
                value: _private,
                onChanged: (v) => setState(() => _private = v),
              ),
              const Divider(color: AppColors.border),
              const SizedBox(height: 10),
              const InfoNote(
                icon: Icons.lock_outline,
                text:
                    'Tu fecha de nacimiento no se puede cambiar y nunca se muestra.',
              ),
            ],
          );
        },
      ),
    );
  }
}
