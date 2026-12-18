import 'package:flutter/material.dart';

import '../../data/media_actions.dart';
import '../../data/demo.dart';
import '../../data/feed_service.dart';
import '../../data/posts_service.dart';
import '../../data/session.dart';
import '../../theme/app_theme.dart';
import '../../widgets/own_content_menu.dart';
import '../../widgets/report_sheet.dart';
import '../../widgets/ui.dart';
import '../profile/other_profile_screen.dart';

/// 2e · Detalle de publicación: fotos, me gusta y comentarios.
///
/// Devuelve `true` al cerrar si la publicación se ha borrado.
class PostDetailScreen extends StatefulWidget {
  const PostDetailScreen({super.key, this.postId, this.initial});

  /// Id de la publicación en la API.
  final String? postId;

  /// Lo que ya se conoce (de la tarjeta del inicio) mientras carga.
  final DemoPost? initial;

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  late DemoPost? _post = widget.initial;
  final List<PostComment> _comments = [];
  String? _cursor;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  bool _sending = false;
  late bool _liked = widget.initial?.likedByMe ?? false;
  late int _likes = widget.initial?.likes ?? 0;
  int _i = 0;
  final _draft = TextEditingController();

  String? get _id => widget.postId ?? widget.initial?.id;
  bool get _mine =>
      _post?.authorId != null && _post?.authorId == Session.cached?.id;

  @override
  void initState() {
    super.initState();
    Session.me().ignore();
    _load();
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = _id;
    if (id == null) {
      setState(() {
        _loading = false;
        _error = 'Esta publicación no está disponible.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        PostsApi.get(id),
        PostsApi.comments(id),
      ]);
      if (!mounted) return;
      final page = results[1] as Paged<PostComment>;
      setState(() {
        _post = results[0] as DemoPost;
        _liked = _post!.likedByMe;
        _likes = _post!.likes;
        _comments
          ..clear()
          ..addAll(page.items);
        _cursor = page.nextCursor;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = errorText(e, 'No se ha podido cargar la publicación.');
      });
    }
  }

  Future<void> _moreComments() async {
    final cursor = _cursor;
    if (cursor == null || _loadingMore) {
      return;
    }
    setState(() => _loadingMore = true);
    try {
      final page = await PostsApi.comments(_id!, cursor: cursor);
      if (!mounted) return;
      setState(() {
        _comments.addAll(page.items);
        _cursor = page.nextCursor;
      });
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _toggleLike() async {
    final like = !_liked;
    final before = _likes;
    setState(() {
      _liked = like;
      _likes = (before + (like ? 1 : -1)).clamp(0, 1 << 31);
    });
    try {
      // El servidor devuelve el total real: si ya lo había dado desde otro
      // móvil, no se suma dos veces.
      final real = await PostsApi.like(_id!, like);
      if (real != null && mounted) setState(() => _likes = real);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _liked = !like;
        _likes = before;
      });
      showSnack(context, 'No se ha podido guardar el «me gusta».');
    }
  }

  Future<void> _send() async {
    final t = _draft.text.trim();
    if (t.isEmpty || _sending || _id == null) return;
    setState(() => _sending = true);
    try {
      final c = await PostsApi.addComment(_id!, t);
      if (!mounted) return;
      _draft.clear();
      FocusScope.of(context).unfocus();
      setState(() => _comments.add(c));
    } catch (e) {
      if (mounted) {
        showSnack(context, errorText(e, 'No se ha podido publicar.'));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _deleteComment(PostComment c) async {
    final ok = await confirmAction(
      context,
      title: 'Borrar comentario',
      message: 'Se borrará para siempre.',
      confirm: 'Borrar',
    );
    if (!ok || !mounted) return;
    try {
      await PostsApi.deleteComment(c.id);
      if (mounted) setState(() => _comments.remove(c));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _more() async {
    final p = _post;
    if (p == null) return;
    if (!_mine) {
      await showReportMenu(
        context,
        user: '@${p.username}',
        firstName: p.author,
        shareText: () => postShareText(p.author, p.username, p.text, id: _id),
      );
      return;
    }
    await showOwnContentMenu(
      context,
      what: 'publicación',
      media: [for (final u in p.photos) MediaItem(u)],
      shareText: ownPostShareText(p.text, _id),
      onDelete: _deletePost,
    );
  }

  Future<void> _deletePost() async {
    final ok = await confirmAction(
      context,
      title: 'Borrar publicación',
      message: 'Se borrarán también sus comentarios y «me gusta».',
      confirm: 'Borrar',
    );
    if (!ok || !mounted) return;
    try {
      await PostsApi.delete(_id!);
      contentChanged.value++;
      if (!mounted) return;
      showSnack(context, 'Publicación borrada');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  int get _commentCount =>
      _comments.length > (_post?.comments ?? 0) || _cursor == null
      ? _comments.length
      : _post!.comments;

  @override
  Widget build(BuildContext context) {
    final p = _post;
    return Scaffold(
      appBar: RHeader(
        title: 'Publicación',
        actions: [
          if (p != null)
            IconButton(
              tooltip: 'Más opciones',
              onPressed: _more,
              icon: const Icon(Icons.more_horiz, color: AppColors.textPrimary),
            ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, c) {
          final side = sidePadding(c.maxWidth, base: 16);
          if (p == null) {
            return _loading
                ? const StatusView.loading()
                : Center(
                    child: StatusView.error(
                      message: _error ?? 'No se ha podido cargar.',
                      onAction: _load,
                    ),
                  );
          }
          final photoW = c.maxWidth - (side == 16 ? 0 : side * 2);
          final likes = _likes;
          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  color: AppColors.accent,
                  onRefresh: _load,
                  child: ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      _authorRow(context, p, side),
                      if (p.photos.isNotEmpty) _photos(context, p, photoW, c),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: side - 8),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: _liked ? 'Quitar me gusta' : 'Me gusta',
                              onPressed: _toggleLike,
                              icon: Icon(
                                _liked
                                    ? Icons.two_wheeler
                                    : Icons.two_wheeler_outlined,
                                color: _liked
                                    ? Colors.red
                                    : AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              '$likes',
                              style: bodyStyle(
                                context,
                                14,
                                weight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Icon(
                              Icons.chat_bubble_outline,
                              color: AppColors.textPrimary,
                              size: 22,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$_commentCount',
                              style: bodyStyle(
                                context,
                                14,
                                weight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: side),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (p.text != null)
                              Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '${p.author} ',
                                      style: bodyStyle(
                                        context,
                                        14.5,
                                        weight: FontWeight.w700,
                                      ),
                                    ),
                                    TextSpan(text: p.text),
                                  ],
                                ),
                                style: bodyStyle(context, 14.5, height: 1.45),
                              ),
                            const SizedBox(height: 18),
                            const SectionLabel('Comentarios'),
                            const SizedBox(height: 6),
                            if (_loading && _comments.isEmpty)
                              const StatusView.loading()
                            else if (_error != null)
                              StatusView.error(
                                message: _error!,
                                onAction: _load,
                              )
                            else if (_comments.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                                child: Text(
                                  'Aún no hay comentarios. ¡Sé el primero!',
                                  style: bodyStyle(
                                    context,
                                    14,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                            for (final cm in _comments) _comment(context, cm),
                            if (_cursor != null)
                              Center(
                                child: _loadingMore
                                    ? const Padding(
                                        padding: EdgeInsets.all(8),
                                        child: CircularProgressIndicator(
                                          color: AppColors.accent,
                                        ),
                                      )
                                    : TextButton(
                                        onPressed: _moreComments,
                                        child: const Text(
                                          'Ver más comentarios',
                                        ),
                                      ),
                              ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _composer(context, side),
            ],
          );
        },
      ),
    );
  }

  Widget _authorRow(BuildContext context, DemoPost p, double side) => Padding(
    padding: EdgeInsets.fromLTRB(side, 12, side, 10),
    child: Row(
      children: [
        Avatar(name: p.author, image: p.avatarUrl, size: 40),
        const SizedBox(width: 10),
        Expanded(
          child: InkWell(
            onTap: p.authorId == null || _mine
                ? null
                : () => push(context, OtherProfileScreen(userId: p.authorId)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.author,
                  style: bodyStyle(context, 15, weight: FontWeight.w600),
                ),
                Text(
                  '${p.place} · ${p.ago}',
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
      ],
    ),
  );

  Widget _photos(
    BuildContext context,
    DemoPost p,
    double photoW,
    BoxConstraints c,
  ) {
    final n = p.photos.length;
    return Column(
      children: [
        Center(
          child: SizedBox(
            width: photoW,
            height: (photoW * 1.1).clamp(240.0, c.maxHeight * .62).toDouble(),
            child: Stack(
              children: [
                PageView(
                  onPageChanged: (i) => setState(() => _i = i),
                  children: [
                    for (final url in p.photos)
                      Image.network(
                        url,
                        fit: BoxFit.cover,
                        cacheWidth: screenCacheWidth(context),
                        errorBuilder: (_, _, _) => Container(
                          color: AppColors.surface,
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.two_wheeler,
                            size: 56,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                  ],
                ),
                if (n > 1)
                  Positioned(
                    right: 10,
                    top: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.background.withValues(alpha: .75),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${_i + 1} / $n',
                        style: bodyStyle(context, 12, weight: FontWeight.w600),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (n > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var k = 0; k < n; k++)
                Container(
                  width: k == _i ? 16 : 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: k == _i ? AppColors.accent : RColors.disabled,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _comment(BuildContext context, PostComment cm) {
    final me = Session.cached?.id;
    final canDelete = me != null && (cm.authorId == me || _mine);
    return InkWell(
      onLongPress: canDelete ? () => _deleteComment(cm) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Avatar(name: cm.author, image: cm.avatarUrl, size: 32),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${cm.username} ',
                          style: bodyStyle(
                            context,
                            14,
                            weight: FontWeight.w700,
                          ),
                        ),
                        TextSpan(text: cm.text),
                      ],
                    ),
                    style: bodyStyle(context, 14, height: 1.4),
                  ),
                  Text(
                    cm.ago,
                    style: bodyStyle(context, 12, color: AppColors.textMuted),
                  ),
                ],
              ),
            ),
            if (canDelete)
              IconButton(
                tooltip: 'Borrar comentario',
                visualDensity: VisualDensity.compact,
                onPressed: () => _deleteComment(cm),
                icon: const Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _composer(BuildContext context, double side) => Container(
    decoration: const BoxDecoration(
      color: RColors.sheet,
      border: Border(top: BorderSide(color: AppColors.border)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(side, 8, side - 6, 8),
        child: Row(
          children: [
            Avatar(
              name: Session.cached?.name ?? '?',
              image: Session.cached?.avatarUrl,
              size: 32,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _draft,
                maxLength: 500,
                enabled: _post?.id != null || widget.postId != null,
                onSubmitted: (_) => _send(),
                decoration: rInput(
                  context,
                  'Añade un comentario…',
                ).copyWith(counterText: ''),
              ),
            ),
            _sending
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.accent,
                      ),
                    ),
                  )
                : TextButton(onPressed: _send, child: const Text('Publicar')),
          ],
        ),
      ),
    ),
  );
}
