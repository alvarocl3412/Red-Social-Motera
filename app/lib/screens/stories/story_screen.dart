import 'package:flutter/material.dart';

import '../../data/media_route.dart';
import 'package:video_player/video_player.dart';

import '../../data/media_actions.dart';
import '../../data/api_client.dart';
import '../../data/feed_service.dart' show timeAgo;
import '../../data/session.dart';
import '../../data/stories_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/own_content_menu.dart';
import '../../widgets/report_sheet.dart';
import '../../widgets/ui.dart';
import 'story_editor_screen.dart' show StoryFilter;

/// 2c · Ver historias (24 h). Toca a la derecha/izquierda para pasar,
/// mantén pulsado para pausar, desliza hacia abajo para cerrar.
class StoryScreen extends StatefulWidget {
  const StoryScreen({super.key, required this.groups, this.startGroup = 0});

  final List<StoryGroup> groups;
  final int startGroup;

  @override
  State<StoryScreen> createState() => _StoryScreenState();
}

class _StoryScreenState extends State<StoryScreen>
    with SingleTickerProviderStateMixin {
  late int _g = widget.startGroup;
  int _i = 0;
  // «preserve»: el tiempo de cada historia no es una animación decorativa;
  // si el móvil tiene las animaciones quitadas (accesibilidad u opciones de
  // desarrollador), Flutter las acortaría al 5 % y la foto duraría 0,3 s.
  late final AnimationController _bar =
      AnimationController(
        vsync: this,
        animationBehavior: AnimationBehavior.preserve,
      )..addStatusListener((s) {
        if (s == AnimationStatus.completed) _go(1);
      });
  VideoPlayerController? _video;
  bool _ready = false;
  bool _failed = false;
  int _token = 0;
  double _dragDown = 0;

  StoryGroup get _group => widget.groups[_g];
  StoryItem get _story => _group.stories[_i];
  bool get _mine => _group.user.id == Session.cached?.id;

  @override
  void initState() {
    super.initState();
    // Empieza por la primera sin ver de esa persona.
    final firstUnseen = _group.stories.indexWhere((s) => !s.seen);
    _i = firstUnseen < 0 ? 0 : firstUnseen;
    WidgetsBinding.instance.addPostFrameCallback((_) => _show());
  }

  @override
  void dispose() {
    _bar.dispose();
    _video?.dispose();
    super.dispose();
  }

  Future<void> _show() async {
    final token = ++_token;
    _bar
      ..stop()
      ..value = 0;
    final old = _video;
    _video = null;
    old?.dispose();
    setState(() {
      _ready = false;
      _failed = false;
    });
    final s = _story;
    if (!_mine && !s.seen) {
      s.seen = true;
      StoriesApi.markSeen(s.id).catchError((_) {});
    }
    final url = s.mediaUrl;
    try {
      if (url == null) throw StateError('sin url');
      if (s.isVideo) {
        final v = VideoPlayerController.networkUrl(
          Uri.parse(await MediaRoute.resolve(url)),
        );
        _video = v;
        await v.initialize();
        if (token != _token || !mounted) return;
        final overlay = s.overlayUrl;
        if (overlay != null) {
          await precacheImage(MediaImage(overlay), context);
          if (token != _token || !mounted) return;
        }
        final d = v.value.duration;
        _bar.duration = d > Duration.zero
            ? d
            : Duration(seconds: s.durationS ?? storyMaxSeconds);
        await v.play();
      } else {
        await precacheImage(MediaImage(url), context);
        if (token != _token || !mounted) return;
        _bar.duration = const Duration(seconds: 6);
      }
      setState(() => _ready = true);
      _bar.forward(from: 0);
    } catch (_) {
      if (token != _token || !mounted) return;
      setState(() => _failed = true);
      _bar.duration = const Duration(seconds: 3);
      _bar.forward(from: 0);
    }
  }

  void _go(int d) {
    if (d > 0) {
      if (_i + 1 < _group.stories.length) {
        _i++;
      } else if (_g + 1 < widget.groups.length) {
        _g++;
        _i = 0;
      } else {
        Navigator.of(context).maybePop();
        return;
      }
    } else {
      if (_i > 0) {
        _i--;
      } else if (_g > 0) {
        _g--;
        _i = _group.stories.length - 1;
      } else {
        _bar.forward(from: 0);
        _video?.seekTo(Duration.zero);
        return;
      }
    }
    _show();
  }

  void _pause() {
    _bar.stop();
    _video?.pause();
  }

  void _resume() {
    if (!_ready && !_failed) return;
    _bar.forward();
    _video?.play();
  }

  Future<void> _delete() async {
    _pause();
    final ok = await confirmAction(
      context,
      title: '¿Borrar esta historia?',
      message: 'Desaparecerá para todos ahora mismo.',
      confirm: 'Borrar',
    );
    if (!mounted) return;
    if (!ok) {
      _resume();
      return;
    }
    try {
      await StoriesApi.delete(_story.id);
    } catch (e) {
      if (!mounted) return;
      showSnack(
        context,
        e is ApiException ? e.message : 'No se ha podido borrar.',
      );
      _resume();
      return;
    }
    if (!mounted) return;
    _group.stories.removeAt(_i);
    if (_group.stories.isEmpty) {
      Navigator.of(context).maybePop();
      return;
    }
    if (_i >= _group.stories.length) _i = _group.stories.length - 1;
    _show();
  }

  Future<void> _more() async {
    _pause();
    if (_mine) {
      final s = _story;
      var deleting = false;
      await showOwnContentMenu(
        context,
        what: 'historia',
        media: [
          if (s.mediaUrl != null) MediaItem(s.mediaUrl!, isVideo: s.isVideo),
        ],
        onDelete: () {
          deleting = true;
          return _delete();
        },
      );
      if (mounted && !deleting) _resume();
    } else {
      await showReportMenu(
        context,
        what: 'historia',
        user: _group.user.username,
        firstName: _group.user.name.split(' ').first,
        shareText: () =>
            'Mira la historia de ${_group.user.name} (@${_group.user.username}) en MotoVerse 🏍️',
      );
      if (mounted) _resume();
    }
  }

  Future<void> _viewers() async {
    _pause();
    await showRSheet<void>(
      context,
      title: 'Vistas',
      heightFactor: .6,
      builder: (ctx) => FutureBuilder<List<StoryViewer>>(
        future: StoriesApi.viewers(_story.id),
        builder: (ctx, snap) {
          if (snap.hasError) {
            return Center(
              child: Text(
                'No se ha podido cargar.',
                style: bodyStyle(ctx, 14, color: AppColors.textSecondary),
              ),
            );
          }
          final list = snap.data;
          if (list == null) {
            return const Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            );
          }
          if (list.isEmpty) {
            return Center(
              child: Text(
                'Aún no la ha visto nadie.',
                style: bodyStyle(ctx, 14, color: AppColors.textSecondary),
              ),
            );
          }
          return ListView(
            children: [
              for (final v in list)
                ListTile(
                  leading: Avatar(name: v.user.name, image: v.user.avatarUrl),
                  title: Text(v.user.name, style: bodyStyle(ctx, 15)),
                  subtitle: Text(
                    '@${v.user.username} · ${timeAgo(v.viewedAt)}',
                    style: bodyStyle(ctx, 12, color: AppColors.textSecondary),
                  ),
                ),
            ],
          );
        },
      ),
    );
    if (mounted) _resume();
  }

  @override
  Widget build(BuildContext context) {
    final s = _story;
    final v = _video;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onLongPressStart: (_) => _pause(),
        onLongPressEnd: (_) => _resume(),
        onVerticalDragUpdate: (d) => _dragDown += d.delta.dy,
        onVerticalDragEnd: (_) {
          if (_dragDown > 90) Navigator.of(context).maybePop();
          _dragDown = 0;
        },
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_failed)
                  Center(
                    child: Text(
                      'No se ha podido cargar la historia.',
                      style: bodyStyle(context, 14, color: Colors.white70),
                    ),
                  )
                else if (!_ready)
                  const Center(
                    child: CircularProgressIndicator(color: AppColors.accent),
                  )
                else if (s.isVideo && v != null)
                  _VideoStory(video: v, story: s)
                else
                  Image(image: MediaImage(s.mediaUrl!), fit: BoxFit.cover),
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x99000000),
                          Color(0x00000000),
                          Color(0x00000000),
                          Color(0x99000000),
                        ],
                        stops: [0, .2, .75, 1],
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () => _go(-1),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () => _go(1),
                      ),
                    ),
                  ],
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 4, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AnimatedBuilder(
                          animation: _bar,
                          builder: (context, _) => Row(
                            children: [
                              for (var k = 0; k < _group.stories.length; k++)
                                Expanded(
                                  child: Container(
                                    height: 3,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white30,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                    alignment: Alignment.centerLeft,
                                    child: FractionallySizedBox(
                                      widthFactor: k < _i
                                          ? 1
                                          : k == _i
                                          ? _bar.value
                                          : 0,
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: Colors.white,
                                          borderRadius: BorderRadius.circular(
                                            2,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Avatar(
                              name: _group.user.name,
                              image: _group.user.avatarUrl,
                              size: 36,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${_mine ? 'Tu historia' : _group.user.name}'
                                    ' · ${timeAgo(s.createdAt)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: bodyStyle(
                                      context,
                                      14,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                  if (s.placeName != null)
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.place,
                                          size: 13,
                                          color: Colors.white70,
                                        ),
                                        const SizedBox(width: 3),
                                        Flexible(
                                          child: Text(
                                            s.placeName!,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: bodyStyle(
                                              context,
                                              12,
                                              color: Colors.white70,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Opciones',
                              onPressed: _more,
                              icon: const Icon(
                                Icons.more_horiz,
                                color: Colors.white,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Cerrar',
                              onPressed: () => Navigator.of(context).maybePop(),
                              icon: const Icon(
                                Icons.close,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        if (_mine)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed: _viewers,
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(
                                Icons.visibility_outlined,
                                size: 20,
                              ),
                              label: Text(
                                s.viewCount == 1
                                    ? '1 vista'
                                    : '${s.viewCount ?? 0} vistas',
                                style: bodyStyle(
                                  context,
                                  14,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Vídeo con su filtro de color y la capa de texto, pegatinas y dibujo
/// encima (la capa es 9:16, como el lienzo del editor).
class _VideoStory extends StatelessWidget {
  const _VideoStory({required this.video, required this.story});
  final VideoPlayerController video;
  final StoryItem story;

  @override
  Widget build(BuildContext context) {
    Widget player = FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: video.value.size.width,
        height: video.value.size.height,
        child: VideoPlayer(video),
      ),
    );
    final m = StoryFilter.bySlug(story.filter)?.matrix;
    if (m != null) {
      player = ColorFiltered(colorFilter: ColorFilter.matrix(m), child: player);
    }
    final overlay = story.overlayUrl;
    return Stack(
      fit: StackFit.expand,
      children: [
        player,
        if (overlay != null)
          // Mismo encuadre que el vídeo (los dos son 9:16 y se recortan igual).
          IgnorePointer(
            child: Image(
              image: MediaImage(overlay),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
      ],
    );
  }
}
