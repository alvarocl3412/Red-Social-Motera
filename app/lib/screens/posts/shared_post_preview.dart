import 'package:flutter/material.dart';

import '../../data/media_route.dart';

import '../../data/demo.dart';
import '../../data/posts_service.dart';
import '../../data/share_links.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';
import 'post_detail_screen.dart';

/// Id de la publicación si [text] es solo un enlace de MotoVerse a una.
String? sharedPostId(String? text) {
  final t = text?.trim();
  if (t == null || t.isEmpty || t.contains(RegExp(r'\s'))) return null;
  final uri = Uri.tryParse(t);
  final target = uri == null ? null : parseShareLink(uri);
  return target?.kind == ShareKind.post ? target!.id : null;
}

/// Publicación enviada por chat: miniatura, autor y texto. Al tocarla se
/// abre la publicación.
class SharedPostPreview extends StatefulWidget {
  const SharedPostPreview({super.key, required this.postId});
  final String postId;

  static final _cache = <String, Future<DemoPost>>{};

  @override
  State<SharedPostPreview> createState() => _SharedPostPreviewState();
}

class _SharedPostPreviewState extends State<SharedPostPreview> {
  late final Future<DemoPost> _post = SharedPostPreview._cache.putIfAbsent(
    widget.postId,
    () => PostsApi.get(widget.postId),
  );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DemoPost>(
      future: _post,
      builder: (context, snap) {
        final p = snap.data;
        final failed = snap.hasError;
        return Material(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: failed
                ? null
                : () => push(
                    context,
                    PostDetailScreen(postId: widget.postId, initial: p),
                  ),
            child: SizedBox(
              width: 220,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (p?.image != null && p!.image!.startsWith('http'))
                    Image(
                      image: MediaImage.sized(p.image!, cacheWidth: 500),
                      height: 160,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(height: 0),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                    child: failed
                        ? Text(
                            'Esta publicación ya no está disponible.',
                            style: bodyStyle(
                              context,
                              13,
                              color: AppColors.textSecondary,
                            ),
                          )
                        : p == null
                        ? const SizedBox(
                            height: 36,
                            child: Center(
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Avatar(
                                    name: p.author,
                                    image: p.avatarUrl,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      p.author,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: bodyStyle(
                                        context,
                                        13,
                                        weight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (p.text != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  p.text!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: bodyStyle(context, 13, height: 1.35),
                                ),
                              ],
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
