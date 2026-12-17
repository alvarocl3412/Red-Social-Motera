import 'package:flutter/material.dart';

import '../data/demo.dart';
import '../theme/app_theme.dart';
import 'ui.dart';

/// Photo post in the feed: author, photo, like/comment and caption.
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
  final VoidCallback? onOpen;
  final VoidCallback? onAuthor;
  final VoidCallback? onMore;

  /// Se llama al dar o quitar «me gusta» (true = me gusta). Si falla, se
  /// deshace el cambio.
  final Future<void> Function(bool liked)? onLike;

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  late bool _liked = widget.post.likedByMe;

  // Al recargar (p. ej. el perfil tras dar «me gusta» en Inicio) llega la
  // publicación nueva con la misma clave: hay que coger su estado.
  @override
  void didUpdateWidget(PostCard old) {
    super.didUpdateWidget(old);
    // Se compara el objeto, no los valores: si di «me gusta» aquí y lo
    // quité en otra pantalla, la recarga trae los mismos valores de antes
    // pero mi estado local ya no vale.
    if (!identical(old.post, widget.post)) _liked = widget.post.likedByMe;
  }

  /// Número de «me gusta» sin contar el mío.
  int get _othersLikes => widget.post.likes - (widget.post.likedByMe ? 1 : 0);

  Future<void> _setLiked(bool liked) async {
    if (liked == _liked) return;
    setState(() => _liked = liked);
    try {
      await widget.onLike?.call(liked);
    } catch (_) {
      if (!mounted) return;
      setState(() => _liked = !liked);
      showSnack(context, 'No se ha podido guardar el «me gusta».');
    }
  }

  int _page = 0;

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
      Positioned(
        left: 0,
        right: 0,
        bottom: 10,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < photos.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == _page ? 8 : 6,
                height: i == _page ? 8 : 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == _page ? AppColors.accent : Colors.white70,
                ),
              ),
          ],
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

  @override
  Widget build(BuildContext context) {
    final p = widget.post;
    return RCard(
      radius: 18,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            child: Row(
              children: [
                Avatar(name: p.author, image: p.avatarUrl, size: 40),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    onTap: widget.onAuthor,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.author,
                          style: bodyStyle(
                            context,
                            15,
                            weight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${p.place} · ${p.ago}',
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
              onTap: widget.onOpen,
              onDoubleTap: () => _setLiked(true),
              child: AspectRatio(
                aspectRatio: 4 / 3.4,
                child: p.photos.length > 1
                    ? _carousel(p.photos)
                    : _photo(p.image),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: () => _setLiked(!_liked),
                      style: TextButton.styleFrom(
                        foregroundColor: _liked
                            ? Colors.red
                            : AppColors.textPrimary,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: Icon(
                        _liked ? Icons.two_wheeler : Icons.two_wheeler_outlined,
                        size: 22,
                      ),
                      label: Text(
                        '${_othersLikes + (_liked ? 1 : 0)}',
                        style: bodyStyle(context, 14, weight: FontWeight.w600),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: widget.onOpen,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.mode_comment_outlined, size: 21),
                      label: Text(
                        '${p.comments}',
                        style: bodyStyle(context, 14, weight: FontWeight.w600),
                      ),
                    ),
                    Expanded(
                      child: p.routeKm == null
                          ? const SizedBox.shrink()
                          : Align(
                              alignment: Alignment.centerRight,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: RColors.accentSoft,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'Ruta adjunta · ${p.routeKm} km',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: bodyStyle(
                                    context,
                                    12,
                                    color: RColors.accentLight,
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
                if (p.text != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 8, top: 4),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${p.author} ',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          TextSpan(text: p.text),
                        ],
                      ),
                      style: bodyStyle(context, 14, height: 1.45),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
