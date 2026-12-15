import 'package:flutter/material.dart';

import '../../data/auth_service.dart';
import '../../data/catalog.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';
import '../main_shell.dart';
import 'sign_up_profile_screen.dart';

/// 1e · Crear cuenta, paso 3 de 3: pública/privada, etiquetas y condiciones.
class SignUpStyleScreen extends StatefulWidget {
  const SignUpStyleScreen({super.key, required this.profile});

  /// Datos del paso 2 (nombre, usuario, nacimiento, provincia).
  final SignUpProfile profile;

  /// Cómo se crea el perfil en la API. Los tests lo sustituyen.
  static RegisterProfile register = registerProfile;

  @override
  State<SignUpStyleScreen> createState() => _SignUpStyleScreenState();
}

class _SignUpStyleScreenState extends State<SignUpStyleScreen> {
  bool _private = false;
  bool _terms = false;
  bool _termsMissing = false;
  final Set<String> _tags = {};
  bool _loading = false;

  void _toggle(String slug) {
    setState(() {
      if (_tags.contains(slug)) {
        _tags.remove(slug);
      } else if (_tags.length < kMaxRiderTags) {
        _tags.add(slug);
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('Máximo 5 etiquetas')));
      }
    });
  }

  Future<void> _create() async {
    if (_loading) return;
    if (!_terms) {
      setState(() => _termsMissing = true);
      return;
    }
    setState(() => _loading = true);
    try {
      await SignUpStyleScreen.register(
        widget.profile.copyWith(isPrivate: _private, tagSlugs: _tags.toList()),
      );
    } on SignUpFailure catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      if (e.field != null) {
        // Usuario cogido o menor de 16: se corrige en el paso 2.
        Navigator.of(context).pop(e);
      } else {
        showSnack(context, e.message);
      }
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      showSnack(
        context,
        'No se ha podido crear la cuenta. Inténtalo de nuevo.',
      );
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const MainShell()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = _tags.length;
    return Scaffold(
      body: SafeArea(
        child: FormPage(
          top: 12,
          content: [
            const StepsHeader(step: 3),
            const SizedBox(height: 18),
            Text('Casi listo', style: titleStyle(context, 28)),
            const SizedBox(height: 6),
            Text(
              'Elige quién ve tu perfil y cómo eres como motero.',
              style: bodyStyle(
                context,
                15,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              '¿Quién puede ver tu perfil?',
              style: bodyStyle(
                context,
                13,
                color: AppColors.textSecondary,
                weight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 9),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _PrivacyOption(
                      icon: Icons.public,
                      title: 'Pública',
                      text: 'Cualquiera ve tus fotos y rutas y puede seguirte.',
                      selected: !_private,
                      onTap: () => setState(() => _private = false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PrivacyOption(
                      icon: Icons.lock_outline,
                      title: 'Privada',
                      text:
                          'Solo tus seguidores aprobados ven lo que publicas.',
                      selected: _private,
                      onTap: () => setState(() => _private = true),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Tus etiquetas de motero',
                    style: bodyStyle(
                      context,
                      13,
                      color: AppColors.textSecondary,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                Text(
                  '$count/$kMaxRiderTags',
                  style: bodyStyle(
                    context,
                    12,
                    color: count >= kMaxRiderTags
                        ? AppColors.accent
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            const SectionLabel('Tu moto'),
            const SizedBox(height: 9),
            _tagWrap(kBikeTags),
            const SizedBox(height: 13),
            const SectionLabel('Tu estilo'),
            const SizedBox(height: 9),
            _tagWrap(kStyleTags),
          ],
          bottom: [
            InkWell(
              onTap: () => setState(() {
                _terms = !_terms;
                _termsMissing = false;
              }),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: _terms ? AppColors.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: _termsMissing
                              ? RColors.danger
                              : AppColors.accent,
                          width: 1.5,
                        ),
                      ),
                      child: _terms
                          ? const Icon(
                              Icons.check,
                              size: 16,
                              color: AppColors.background,
                            )
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: const [
                            TextSpan(text: 'Acepto las '),
                            TextSpan(
                              text: 'condiciones',
                              style: TextStyle(color: AppColors.accent),
                            ),
                            TextSpan(text: ' y la '),
                            TextSpan(
                              text: 'política de privacidad',
                              style: TextStyle(color: AppColors.accent),
                            ),
                            TextSpan(text: '. Tengo 16 años o más.'),
                          ],
                        ),
                        style: bodyStyle(
                          context,
                          13,
                          height: 1.45,
                          color: _termsMissing
                              ? RColors.danger
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            PrimaryButton(
              label: 'Crear cuenta',
              onPressed: _create,
              loading: _loading,
            ),
          ],
        ),
      ),
    );
  }

  Widget _tagWrap(List<RiderTag> tags) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final t in tags)
        RChip(
          label: t.name,
          selected: _tags.contains(t.slug),
          onTap: () => _toggle(t.slug),
        ),
    ],
  );
}

class _PrivacyOption extends StatelessWidget {
  const _PrivacyOption({
    required this.icon,
    required this.title,
    required this.text,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? AppColors.accent : AppColors.border,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: selected
                        ? AppColors.accent
                        : AppColors.textSecondary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    title,
                    style: bodyStyle(context, 15, weight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                text,
                style: bodyStyle(
                  context,
                  12,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
