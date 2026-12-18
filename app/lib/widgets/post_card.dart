import 'package:flutter/material.dart';

import '../data/demo.dart';
import '../theme/app_theme.dart';
import 'send_post_sheet.dart';
import 'ui.dart';

/// Publicación al estilo Instagram: cabecera, foto(s) a todo el ancho,
/// acciones, «N me gusta», texto que se despliega con «más» y enlace a los
/// comentarios. Tocar la foto no abre nada; doble toque = «me gusta».
class PostCard extends StatefulWidget {
  const PostCard({
    super.key,
    required this.post,
    this.onOpen,
    this.onAuthor,
    this.onMore,
    this.onLike,
  });

  final DemoPost post;

  /// Abre los comentarios (icono de comentario y «Ver los N comentarios»).
  final VoidCallback? onOpen;
  final VoidCallback? onAuthor;
  final VoidCallback? onMore;

  /// Se llama al dar o quitar «me gusta» (true = me gusta). Si devuelve un
  /// número, es el total real del servidor y se enseña ese. Si falla, se
  /// deshace el cambio.
  final Future<int?> Function(bool liked)? onLike;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard>
    with SingleTickerProviderStateMixin {
  late bool _liked = widget.post.likedByMe;
  late int _likes = widget.post.likes;
  bool _expanded = false;
  int _page = 0;

  /// Proporción (ancho / alto) de la primera foto, entre 4:5 y 1,91:1 como
  /// en Instagram. Hasta saberla se usa 4:5.
  double _ratio = 4 / 5;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  late final AnimationController _pop;

  @override
  void initState() {
    super.initState();
    _pop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
  }

  // Al recargar (p. ej. el perfil tras dar «me gusta» en Inicio) llega la
  // publicación nueva con la misma clave: hay que coger su estado.
  @override
  void didUpdateWidget(PostCard old) {
    super.didUpdateWidget(old);
    // Se compara el objeto, no los valores: si di «me gusta» aquí y lo
    // quité en otra pantalla, la recarga trae los mismos valores de antes
    // pero mi estado local ya no vale.
    if (!identical(old.post, widget.post)) {
      _liked = widget.post.likedByMe;
      _likes = widget.post.likes;
    }
    if (old.post.image != widget.post.image) {
      _page = 0;
      _resolveRatio();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) _resolveRatio();
  }

  void _resolveRatio() {
    _stopListening();
    final image = widget.post.image;
    if (image == null) return;
    final provider = image.startsWith('http')
        ? NetworkImage(image) as ImageProvider
        : AssetImage(image);
    _stream = provider.resolve(createLocalImageConfiguration(context));
    _listener = ImageStreamListener((info, _) {
      final w = info.image.width, h = info.image.height;
      if (!mounted || w == 0 || h == 0) return;
      final r = (w / h).clamp(4 / 5, 1.91);
      if (r != _ratio) setState(() => _ratio = r);
    }, onError: (_, _) {});
    _stream!.addListener(_listener!);
  }

  void _stopListening() {
    if (_stream != null && _listener != null) {
      _stream!.removeListener(_listener!);
    }
  }

  @override
  void dispose() {
    _stopListening();
    _pop.dispose();
    super.dispose();
  }

  Future<void> _setLiked(bool liked) async {
    if (liked == _liked) return;
    final before = _likes;
    setState(() {
      _liked = liked;
      _likes = (before + (liked ? 1 : -1)).clamp(0, 1 << 31);
    });
    try {
      final real = await widget.onLike?.call(liked);
      // El servidor manda: si ya lo había dado en otro móvil, el total no
      // sube y aquí se corrige.
      if (real != null && mounted) setState(() => _likes = real);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _liked = !liked;
        _likes = before;
      });
      showSnack(context, 'No se ha podido guardar el «me gusta».');
    }
  }

  void _doubleTapLike() {
    _pop.forward(from: 0);
    _setLiked(true);
  }

  /// Varias fotos: se pasan deslizando, con puntos y «2/5» arriba.
  Widget _carousel(List<String> photos) => Stack(
    fit: StackFit.expand,
    children: [
      PageView.builder(
        itemCount: photos.length,
        onPageChanged: (i) => setState(() => _page = i),
        itemBuilder: (_, i) => _photo(photos[i]),
      ),
      Positioned(
        top: 10,
        right: 10,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: Colors.black54,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '${_page + 1}/${photos.length}',
            style: const TextStyle(color: Colors.white, fontSize: 12),
          ),
        ),
      ),
    ],
  );

  /// Puntos debajo de la foto, como en Instagram.
  Widget _dots(int count) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (var i = 0; i < count; i++)
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(horizontal: 2.5),
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: i == _page ? AppColors.accent : AppColors.textMuted,
          ),
        ),
    ],
  );

  Widget _photo(String? image) {
    Widget placeholder() => Container(
      color: AppColors.surface,
      alignment: Alignment.center,
      child: const Icon(
        Icons.two_wheeler,
        size: 56,
        color: AppColors.textMuted,
      ),
    );
    if (image == null) return placeholder();
    if (image.startsWith('http')) {
      // Se decodifica al tamaño de la pantalla, no al de la foto original.
      final mq = MediaQuery.of(context);
      return Image.network(
        image,
        fit: BoxFit.cover,
        cacheWidth: (mq.size.width * mq.devicePixelRatio).round(),
        errorBuilder: (_, _, _) => placeholder(),
        loadingBuilder: (_, child, progress) =>
            progress == null ? child : placeholder(),
      );
    }
    return Image.asset(image, fit: BoxFit.cover);
  }

  /// Moto grande que aparece y se desvanece al dar doble toque.
  Widget _likePop() => IgnorePointer(
    child: AnimatedBuilder(
      animation: _pop,
      builder: (_, _) {
        final t = _pop.value;
        if (t == 0 || t == 1) return const SizedBox.shrink();
        final scale = t < .25 ? 0.6 + t / .25 * 0.6 : 1.2 - (t - .25) * 0.3;
        final opacity = t < .7 ? 1.0 : (1 - (t - .7) / .3);
        return Center(
          child: Opacity(
            opacity: opacity.clamp(0, 1),
            child: Transform.scale(
              scale: scale,
              child: const Icon(
                Icons.two_wheeler,
                size: 110,
                color: Colors.white,
                shadows: [Shadow(blurRadius: 18, color: Colors.black54)],
              ),
            ),
          ),
        );
      },
    ),
  );

  /// «autor texto» en 2 líneas; si no cabe, «… más» lo despliega aquí mismo.
  Widget _caption(BuildContext context, DemoPost p) {
    final style = bodyStyle(context, 14, height: 1.4);
    final span = TextSpan(
      style: style,
      children: [
        TextSpan(
          text: '${p.author} ',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        TextSpan(text: p.text),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) {
        final painter = TextPainter(
          text: span,
          maxLines: 2,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: c.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();
        if (_expanded || !overflows) return Text.rich(span);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _expanded = true),
          child: Stack(
            children: [
              Text.rich(span, maxLines: 2, overflow: TextOverflow.clip),
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  color: AppColors.background,
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    '… más',
                    style: bodyStyle(
                      context,
                      14,
                      height: 1.4,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.post;
    final likes = _likes;
    final multi = p.photos.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 2, 8),
          child: Row(
            children: [
              GestureDetector(
                onTap: widget.onAuthor,
                child: Avatar(name: p.author, image: p.avatarUrl, size: 34),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: widget.onAuthor,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.author,
                        style: bodyStyle(context, 14, weight: FontWeight.w700),
                      ),
                      if (p.place.isNotEmpty)
                        Text(
                          p.place,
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
              ),
              IconButton(
                tooltip: 'Más opciones',
                onPressed: widget.onMore,
                icon: const Icon(
                  Icons.more_horiz,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        // Publicación solo con texto: sin hueco de foto.
        if (p.image != null)
          GestureDetector(
            onDoubleTap: _doubleTapLike,
            child: AspectRatio(
              aspectRatio: _ratio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  multi ? _carousel(p.photos) : _photo(p.image),
                  _likePop(),
                ],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 12, 0),
          child: SizedBox(
            height: 44,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: _liked ? 'Quitar «me gusta»' : 'Me gusta',
                      onPressed: () => _setLiked(!_liked),
                      icon: Icon(
                        _liked ? Icons.two_wheeler : Icons.two_wheeler_outlined,
                        size: 26,
                        color: _liked ? Colors.red : AppColors.textPrimary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Comentarios',
                      onPressed: widget.onOpen,
                      icon: const Icon(
                        Icons.mode_comment_outlined,
                        size: 23,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    if (p.id != null)
                      IconButton(
                        tooltip: 'Enviar por chat',
                        onPressed: () => sendPostToChat(context, p),
                        icon: Transform.rotate(
                          angle: -0.5,
                          child: const Icon(
                            Icons.send_outlined,
                            size: 22,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                    const Spacer(),
                    if (p.routeKm != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: RColors.accentSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Ruta · ${p.routeKm} km',
                          maxLines: 1,
                          style: bodyStyle(
                            context,
                            12,
                            color: RColors.accentLight,
                          ),
                        ),
                      ),
                  ],
                ),
                if (multi && p.image != null) _dots(p.photos.length),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (likes > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    likes == 1 ? '1 me gusta' : '$likes me gusta',
                    style: bodyStyle(context, 14, weight: FontWeight.w700),
                  ),
                ),
              if (p.text != null && p.text!.trim().isNotEmpty)
                _caption(context, p),
              if (p.comments > 0)
                GestureDetector(
                  onTap: widget.onOpen,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      p.comments == 1
                          ? 'Ver el comentario'
                          : 'Ver los ${p.comments} comentarios',
                      style: bodyStyle(
                        context,
                        14,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 6),
                child: Text(
                  p.ago,
                  style: bodyStyle(context, 12, color: AppColors.textMuted),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
