import 'package:flutter/material.dart';

import '../../data/clubs_service.dart';
import '../../data/feed_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';
import '../../data/api_client.dart';
import 'club_screen.dart';

/// 4f · Nuevo club.
class CreateClubScreen extends StatefulWidget {
  const CreateClubScreen({super.key});

  @override
  State<CreateClubScreen> createState() => _CreateClubScreenState();
}

class _CreateClubScreenState extends State<CreateClubScreen> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  bool _private = false;
  bool _sending = false;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() => _nameError = null));
  }

  Future<void> _create() async {
    setState(() => _sending = true);
    try {
      final club = await ClubsApi.create(
        name: _name.text.trim(),
        description: _desc.text.trim(),
        isPrivate: _private,
      );
      contentChanged.value++;
      if (!mounted) return;
      showSnack(context, 'Club creado. ¡Eres su presidente!');
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ClubScreen(clubId: club.id, initial: club),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        if (e.code != 'ALREADY_IN_CLUB' && e.status == 409) {
          _nameError = 'Ya existe un club con ese nombre';
        }
      });
      showSnack(context, e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      showSnack(context, errorText(e));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  String get _initials {
    final words = _name.text
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 2 || RegExp(r'^[A-ZÁÉÍÓÚ]').hasMatch(w));
    final ini = words.take(2).map((w) => w[0].toUpperCase()).join();
    return ini.isEmpty ? '?' : ini;
  }

  @override
  Widget build(BuildContext context) {
    final t = _name.text.trim();
    final ok = t.length >= 3 && _nameError == null;
    final avail = t.isEmpty
        ? null
        : t.length < 3
        ? 'Mínimo 3 letras'
        : _nameError;
    return Scaffold(
      appBar: RHeader(
        title: 'Nuevo club',
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: FilledButton(
              onPressed: ok && !_sending ? _create : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                disabledBackgroundColor: RColors.disabled,
                shape: const StadiumBorder(),
              ),
              child: _sending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Crear'),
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
              Center(child: ClubLogo(initials: _initials, size: 96)),
              const SizedBox(height: 8),
              Center(
                child: TextButton.icon(
                  onPressed: () =>
                      showSnack(context, 'Los logos llegarán con las fotos.'),
                  icon: const Icon(Icons.photo_camera_outlined, size: 18),
                  label: const Text('Subir logo'),
                ),
              ),
              const SizedBox(height: 8),
              LabeledField(
                label: 'Nombre del club',
                trailing: Text(
                  '${_name.text.length} / 60',
                  style: bodyStyle(context, 12, color: AppColors.textMuted),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _name,
                      maxLength: 60,
                      decoration: rInput(
                        context,
                        'Ej.: Curvas de Liébana',
                      ).copyWith(counterText: ''),
                    ),
                    if (avail != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          avail,
                          style: bodyStyle(
                            context,
                            12.5,
                            color: RColors.danger,
                            weight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              LabeledField(
                label: 'Descripción',
                child: TextField(
                  controller: _desc,
                  minLines: 3,
                  maxLines: 6,
                  maxLength: 300,
                  decoration: rInput(
                    context,
                    'Salidas de domingo por la costa y los puertos de Liébana. Todas las motos y todos los ritmos.',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Tipo de club',
                style: bodyStyle(context, 14, weight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              for (final (p, label, sub) in const [
                (
                  false,
                  'Público',
                  'Cualquiera puede unirse y ver el muro y las quedadas.',
                ),
                (
                  true,
                  'Privado',
                  'Hay que pedir entrar. Solo los miembros ven su contenido.',
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: AppColors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: _private == p
                            ? AppColors.accent
                            : AppColors.border,
                        width: _private == p ? 1.5 : 1,
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => setState(() => _private = p),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Icon(
                              _private == p
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                              color: _private == p
                                  ? AppColors.accent
                                  : RColors.disabled,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    label,
                                    style: bodyStyle(
                                      context,
                                      15,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    sub,
                                    style: bodyStyle(
                                      context,
                                      13,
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
              const SizedBox(height: 8),
              const InfoNote(
                icon: Icons.shield_outlined,
                text:
                    'Serás el presidente del club. Solo puedes estar en un club: si ahora estás en otro, '
                    'tendrás que salir de él antes de crear este.',
              ),
            ],
          );
        },
      ),
    );
  }
}
