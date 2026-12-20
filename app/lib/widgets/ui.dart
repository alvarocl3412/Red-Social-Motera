import 'package:flutter/material.dart';

import '../data/media_route.dart';

import '../data/api_client.dart';
import '../theme/app_theme.dart';

/// Shared building blocks so every screen looks the same and adapts to
/// any phone size (small, large or tablet).

const double kMaxContentWidth = 480;

/// Extra colors used across screens.
class RColors {
  RColors._();
  static const Color sheet = Color(0xFF15181D);
  static const Color card = Color(0xFF121419);
  static const Color cardBorder = Color(0xFF181B21);
  static const Color inputBorder = Color(0xFF2E333D);
  static const Color accentSoft = Color(0xFF2A2017);
  static const Color accentLight = Color(0xFFFFB27F);
  static const Color success = Color(0xFF4ADE80);
  static const Color successBorder = Color(0xFF2E6B3F);
  static const Color danger = Color(0xFFFF6B6B);
  static const Color disabled = Color(0xFF3A404B);
  static const Color blue = Color(0xFF6FA8FF);
  static const Color yellow = Color(0xFFF5C451);
}

/// Horizontal padding that keeps content phone-width on tablets.
double sidePadding(double width, {double base = 24}) =>
    width > kMaxContentWidth + base * 2 ? (width - kMaxContentWidth) / 2 : base;

/// Muestra un mensaje corto abajo (errores, avisos).
void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
}

/// Shows a short "coming soon" note for features not wired yet.
void comingSoon(BuildContext context, String what) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('$what: disponible pronto'),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

Future<T?> push<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => page));

TextStyle titleStyle(BuildContext context, double size) =>
    (Theme.of(context).textTheme.headlineMedium ?? const TextStyle()).copyWith(
      fontSize: size,
      fontWeight: FontWeight.w700,
      color: AppColors.textPrimary,
      height: 1.2,
    );

TextStyle bodyStyle(
  BuildContext context,
  double size, {
  Color color = AppColors.textPrimary,
  FontWeight weight = FontWeight.w400,
  double? height,
}) => (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
  fontSize: size,
  color: color,
  fontWeight: weight,
  height: height,
);

/// Page body that scrolls when it does not fit, keeps [bottom] pinned to
/// the bottom when there is room, and limits the width on tablets.
class FormPage extends StatelessWidget {
  const FormPage({
    super.key,
    required this.content,
    this.bottom = const [],
    this.top = 0,
    this.paddingBottom = 28,
  });

  final List<Widget> content;
  final List<Widget> bottom;
  final double top;
  final double paddingBottom;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final side = sidePadding(c.maxWidth);
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(side, top, side, paddingBottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (c.maxHeight - top - paddingBottom).clamp(
                0,
                double.infinity,
              ),
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...content,
                  if (bottom.isNotEmpty) ...[
                    const Spacer(),
                    const SizedBox(height: 20),
                    ...bottom,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Top bar: back arrow, title and optional actions, with a hairline below.
class RHeader extends StatelessWidget implements PreferredSizeWidget {
  const RHeader({
    super.key,
    required this.title,
    this.actions = const [],
    this.showBack = true,
    this.border = true,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final bool showBack;
  final bool border;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Container(
        height: 64,
        padding: const EdgeInsets.only(left: 4, right: 8),
        decoration: BoxDecoration(
          border: border
              ? const Border(bottom: BorderSide(color: AppColors.border))
              : null,
        ),
        child: Row(
          children: [
            if (showBack) const RBackButton() else const SizedBox(width: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle(context, 20),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: bodyStyle(
                        context,
                        12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

class RBackButton extends StatelessWidget {
  const RBackButton({super.key, this.onPressed, this.background});

  final VoidCallback? onPressed;
  final Color? background;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Volver',
      onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
      style: background == null
          ? null
          : IconButton.styleFrom(backgroundColor: background),
      icon: const Icon(Icons.arrow_back_ios_new, size: 20),
      color: AppColors.textPrimary,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    );
  }
}

/// Filled orange button, 56 high.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.height = 56,
    this.icon,
    this.enabled = true,
    this.loading = false,
  });

  /// Muestra un indicador de carga y desactiva el botón.
  final bool loading;

  final String label;
  final VoidCallback? onPressed;
  final double height;
  final IconData? icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: FilledButton(
        onPressed: loading ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: enabled ? AppColors.accent : RColors.disabled,
          foregroundColor: enabled
              ? AppColors.background
              : AppColors.textSecondary,
          disabledBackgroundColor: RColors.disabled,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: bodyStyle(context, 16, weight: FontWeight.w600),
        ),
        child: loading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: AppColors.textSecondary,
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20),
                    const SizedBox(width: 8),
                  ],
                  Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
                ],
              ),
      ),
    );
  }
}

/// Outlined button (orange border by default).
class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.height = 52,
    this.icon,
    this.borderColor = AppColors.accent,
    this.foreground = AppColors.textPrimary,
    this.padding = 16,
  });

  final String label;
  final VoidCallback? onPressed;
  final double height;
  final IconData? icon;
  final Color borderColor;
  final Color foreground;

  /// Horizontal padding; smaller lets three buttons share a narrow row.
  final double padding;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: foreground,
          side: BorderSide(color: borderColor, width: 1.5),
          padding: EdgeInsets.symmetric(horizontal: padding),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: bodyStyle(context, 15, weight: FontWeight.w600),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: 8),
            ],
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
    );
  }
}

/// Input decoration shared by all text fields.
InputDecoration rInput(
  BuildContext context,
  String hint, {
  Widget? suffix,
  Color? borderColor,
  Widget? prefixIcon,
  bool error = false,
}) {
  if (error) borderColor = RColors.danger;
  OutlineInputBorder b(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color),
  );
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(color: AppColors.textMuted),
    filled: true,
    fillColor: AppColors.surface,
    isDense: false,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    suffixIcon: suffix,
    prefixIcon: prefixIcon,
    enabledBorder: b(borderColor ?? AppColors.border),
    focusedBorder: b(borderColor ?? AppColors.accent),
    errorBorder: b(RColors.danger),
    focusedErrorBorder: b(RColors.danger),
    errorStyle: const TextStyle(color: RColors.danger),
  );
}

/// Label above a field, with optional help text below.
class LabeledField extends StatelessWidget {
  const LabeledField({
    super.key,
    required this.label,
    required this.child,
    this.help,
    this.trailing,
  });

  final String label;
  final Widget child;
  final String? help;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: bodyStyle(
                  context,
                  13,
                  color: AppColors.textSecondary,
                  weight: FontWeight.w500,
                ),
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
        const SizedBox(height: 6),
        child,
        if (help != null) ...[
          const SizedBox(height: 6),
          Text(
            help!,
            style: bodyStyle(context, 12, color: AppColors.textSecondary),
          ),
        ],
      ],
    );
  }
}

/// Password field with show/hide eye.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.hint,
    this.validator,
    this.onChanged,
    this.textInputAction = TextInputAction.next,
  });

  final TextEditingController controller;
  final String hint;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final TextInputAction textInputAction;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      obscureText: _hidden,
      validator: widget.validator,
      onChanged: widget.onChanged,
      textInputAction: widget.textInputAction,
      decoration: rInput(
        context,
        widget.hint,
        suffix: IconButton(
          tooltip: _hidden ? 'Mostrar contraseña' : 'Ocultar contraseña',
          onPressed: () => setState(() => _hidden = !_hidden),
          icon: Icon(
            _hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            size: 20,
            color: AppColors.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Segmented progress bar (e.g. sign-up steps or password strength).
class SegmentBar extends StatelessWidget {
  const SegmentBar({
    super.key,
    required this.total,
    required this.filled,
    this.gap = 6,
    this.color = AppColors.accent,
  });

  final int total;
  final int filled;
  final double gap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < total; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(
            child: Container(
              height: 4,
              decoration: BoxDecoration(
                color: i < filled ? color : AppColors.borderStrong,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Grey box with an orange icon and a short note.
class InfoNote extends StatelessWidget {
  const InfoNote({super.key, required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppColors.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: bodyStyle(
                context,
                13,
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Rounded pill used for tags and filters.
class RChip extends StatelessWidget {
  const RChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onTap,
    this.icon,
    this.height = 34,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.accent : Colors.transparent,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected ? AppColors.accent : AppColors.borderStrong,
        ),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Container(
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 16,
                  color: selected ? Colors.white : AppColors.textSecondary,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: bodyStyle(
                  context,
                  13,
                  weight: FontWeight.w500,
                  color: selected ? Colors.white : AppColors.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Small uppercase section label.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            text.toUpperCase(),
            style: bodyStyle(
              context,
              11,
              color: AppColors.textMuted,
              weight: FontWeight.w700,
            ).copyWith(letterSpacing: 11 * .08),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}

/// Bottom sheet with the app's style (handle + title + close).
Future<T?> showRSheet<T>(
  BuildContext context, {
  required String title,
  required Widget Function(BuildContext) builder,
  double heightFactor = 0.75,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: RColors.sheet,
    constraints: const BoxConstraints(maxWidth: 560),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      side: BorderSide(color: AppColors.border),
    ),
    builder: (ctx) => FractionallySizedBox(
      heightFactor: heightFactor,
      child: Column(
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            decoration: BoxDecoration(
              color: RColors.disabled,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 10, 8),
            child: Row(
              children: [
                Expanded(child: Text(title, style: titleStyle(ctx, 20))),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          Expanded(child: builder(ctx)),
        ],
      ),
    ),
  );
}

/// Round avatar with initials (or photo when available).
class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.name,
    this.size = 40,
    this.image,
    this.ring = false,
    this.color,
  });

  final String name;
  final double size;
  final String? image;
  final bool ring;
  final Color? color;

  static const _palette = [
    Color(0xFF3B4A6B),
    Color(0xFF6B3B4A),
    Color(0xFF3B6B55),
    Color(0xFF6B5A3B),
    Color(0xFF4F3B6B),
    Color(0xFF3B636B),
  ];

  @override
  Widget build(BuildContext context) {
    final initials = name
        .split(RegExp(r'[\s_]+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p[0].toUpperCase())
        .join();
    final bg = color ?? _palette[name.hashCode.abs() % _palette.length];
    final inner = ClipOval(
      child: image != null && image!.startsWith('http')
          ? Image(
              image: MediaImage.sized(
                image!,
                cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .round(),
              ),
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => SizedBox(
                width: size,
                height: size,
                child: ColoredBox(color: bg),
              ),
            )
          : image != null
          ? Image.asset(image!, width: size, height: size, fit: BoxFit.cover)
          : Container(
              width: size,
              height: size,
              color: bg,
              alignment: Alignment.center,
              child: Text(
                initials,
                style: bodyStyle(context, size * .36, weight: FontWeight.w600),
              ),
            ),
    );
    if (!ring) return inner;
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.accent,
      ),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.background,
        ),
        child: inner,
      ),
    );
  }
}

/// Dark card with a barely visible border (as in the feed).
class RCard extends StatelessWidget {
  const RCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
    this.color = RColors.card,
    this.radius = 16,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color color;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: color,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: const BorderSide(color: RColors.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Underlined text tabs (as in Club and Perfil).
class UnderlineTabs extends StatelessWidget {
  const UnderlineTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: InkWell(
                onTap: () => onChanged(i),
                child: Container(
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: i == index
                            ? AppColors.accent
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: Text(
                    labels[i],
                    style: bodyStyle(
                      context,
                      14,
                      weight: FontWeight.w600,
                      color: i == index
                          ? AppColors.textPrimary
                          : AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Pide confirmación antes de algo que no se puede deshacer.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  bool danger = true,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: RColors.sheet,
      title: Text(title, style: bodyStyle(ctx, 18, weight: FontWeight.w600)),
      content: Text(
        message,
        style: bodyStyle(ctx, 14.5, color: AppColors.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          style: TextButton.styleFrom(foregroundColor: AppColors.textSecondary),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          style: TextButton.styleFrom(
            foregroundColor: danger ? RColors.danger : AppColors.accent,
          ),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Estado de carga, vacío o error de una pantalla que pide datos a la API.
class StatusView extends StatelessWidget {
  const StatusView.loading({super.key})
    : icon = null,
      title = null,
      text = null,
      action = null,
      onAction = null;

  const StatusView({
    super.key,
    required IconData this.icon,
    required String this.title,
    this.text,
    this.action,
    this.onAction,
  });

  /// Error con botón de reintentar.
  const StatusView.error({
    super.key,
    required String message,
    required VoidCallback this.onAction,
  }) : icon = Icons.cloud_off_outlined,
       title = 'No se ha podido cargar',
       text = message,
       action = 'Reintentar';

  final IconData? icon;
  final String? title;
  final String? text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    if (icon == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(
          child: CircularProgressIndicator(color: AppColors.accent),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 46, color: AppColors.textMuted),
          const SizedBox(height: 12),
          Text(
            title!,
            textAlign: TextAlign.center,
            style: bodyStyle(context, 17, weight: FontWeight.w600),
          ),
          if (text != null) ...[
            const SizedBox(height: 6),
            Text(
              text!,
              textAlign: TextAlign.center,
              style: bodyStyle(
                context,
                14,
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
          ],
          if (action != null && onAction != null) ...[
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: onAction,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.accent,
                side: const BorderSide(color: AppColors.accent),
              ),
              child: Text(action!),
            ),
          ],
        ],
      ),
    );
  }
}

/// Mensaje legible de un error de la API (o genérico).
String errorText(
  Object e, [
  String fallback = 'Algo ha fallado. Inténtalo de nuevo.',
]) => e is ApiException ? e.message : fallback;

/// Ancho en píxeles de la pantalla, para descodificar las fotos a ese tamaño
/// (cacheWidth) y no a su tamaño original: menos memoria y menos tirones.
int screenCacheWidth(BuildContext context) =>
    (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context))
        .round();
