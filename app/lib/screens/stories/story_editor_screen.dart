import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:image/image.dart' as img;
import 'package:video_player/video_player.dart';

import '../../data/api_client.dart';
import '../../data/garage_service.dart';
import '../../data/location_service.dart';
import '../../data/rides_service.dart';
import '../../data/session.dart';
import '../../data/stories_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';
import 'create_story_screen.dart';

/// Filtro de color de la historia (matriz 5×4 de [ColorFilter.matrix]).
class StoryFilter {
  const StoryFilter(this.name, this.matrix);
  final String name;

  /// Nombre que guarda la API (sin tildes ni mayúsculas).
  String get slug => name.toLowerCase().replaceAll('ñ', 'n');

  static StoryFilter? bySlug(String? slug) {
    for (final f in storyFilters) {
      if (f.slug == slug) return f;
    }
    return null;
  }

  final List<double>? matrix;
}

const storyFilters = <StoryFilter>[
  StoryFilter('Normal', null),
  StoryFilter('Asfalto', [
    .26, .86, .09, 0, -25, //
    .26, .86, .09, 0, -25, //
    .26, .86, .09, 0, -25, //
    0, 0, 0, 1, 0,
  ]),
  StoryFilter('Atardecer', [
    1.12, 0, 0, 0, 12, //
    0, 1.02, 0, 0, 4, //
    0, 0, .82, 0, -12, //
    0, 0, 0, 1, 0,
  ]),
  StoryFilter('Montaña', [
    .9, 0, 0, 0, -6, //
    0, 1.0, 0, 0, 2, //
    0, 0, 1.16, 0, 14, //
    0, 0, 0, 1, 0,
  ]),
  StoryFilter('Vintage', [
    .6, .35, .1, 0, 22, //
    .3, .6, .1, 0, 16, //
    .25, .25, .4, 0, 10, //
    0, 0, 0, 1, 0,
  ]),
  StoryFilter('Intenso', [
    1.32, -.29, -.03, 0, -12, //
    -.09, 1.11, -.03, 0, -12, //
    -.09, -.29, 1.37, 0, -12, //
    0, 0, 0, 1, 0,
  ]),
];

const _palette = <Color>[
  Colors.white,
  Colors.black,
  AppColors.accent,
  Color(0xFFFFD60A),
  Color(0xFF34C759),
  Color(0xFF0A84FF),
  Color(0xFFBF5AF2),
  Color(0xFFFF375F),
];

enum _Kind { text, sticker }

/// Texto o pegatina colocado sobre la historia. La posición va en fracciones
/// del lienzo (0..1) para que salga igual al guardar la imagen.
class _Item {
  _Item.text({required this.text})
    : kind = _Kind.text,
      color = Colors.white,
      fontSize = 30,
      style = 0,
      icon = null;

  _Item.sticker({required this.text, required this.icon})
    : kind = _Kind.sticker,
      style = 0,
      color = Colors.white,
      fontSize = 20;

  _Item._copy(_Item o)
    : kind = o.kind,
      text = o.text,
      color = o.color,
      fontSize = o.fontSize,
      style = o.style,
      icon = o.icon,
      pos = o.pos,
      scale = o.scale,
      rotation = o.rotation;

  final _Kind kind;
  String text;
  Color color;
  double fontSize;

  /// Texto: 0 sin fondo · 1 fondo de color · 2 fondo oscuro.
  /// Pegatina: 0 naranja · 1 blanca · 2 oscura.
  int style;
  final IconData? icon;
  Offset pos = const Offset(.5, .42);
  double scale = 1;
  double rotation = 0;

  _Item copy() => _Item._copy(this);
}

class _Stroke {
  _Stroke(this.color, this.width) : points = [];
  _Stroke._copy(_Stroke o)
    : color = o.color,
      width = o.width,
      points = List.of(o.points);
  final Color color;

  /// Grosor en fracción del ancho del lienzo.
  final double width;
  final List<Offset> points;
}

class _Snapshot {
  _Snapshot(List<_Item> items, List<_Stroke> strokes, this.filter)
    : items = [for (final i in items) i.copy()],
      strokes = [for (final s in strokes) _Stroke._copy(s)];
  final List<_Item> items;
  final List<_Stroke> strokes;
  final int filter;
}

/// Editor de la historia: filtros (desliza), texto, pegatinas moteras, dibujo
/// y deshacer. En fotos todo se «hornea» en la imagen al publicar.
class StoryEditorScreen extends StatefulWidget {
  const StoryEditorScreen({super.key, required this.media});

  final StoryMedia media;

  /// Datos de las pegatinas. Los tests los sustituyen.
  static Future<String?> Function() placeName = _currentPlace;
  static Future<String?> Function() lastRide = _lastRide;
  static Future<String?> Function() mainBike = _mainBike;

  @override
  State<StoryEditorScreen> createState() => _StoryEditorScreenState();
}

Future<String?> _currentPlace() async {
  final loc = await currentLocation();
  final p = loc.position;
  if (p == null) return null;
  try {
    final r = await geo.Geocoding().placemarkFromCoordinates(p.lat, p.lng);
    if (r.isEmpty) return null;
    final pm = r.first;
    for (final x in [
      pm.locality,
      pm.subAdministrativeArea,
      pm.administrativeArea,
    ]) {
      if (x != null && x.isNotEmpty) return x;
    }
  } catch (_) {}
  return null;
}

Future<String?> _lastRide() async {
  final rides = await MyRidesApi.rides();
  if (rides.isEmpty) return null;
  rides.sort((a, b) => b.startedAt.compareTo(a.startedAt));
  final km = rides.first.distanceKm;
  return '${km.toStringAsFixed(km < 10 ? 1 : 0).replaceAll('.', ',')} km rodados';
}

Future<String?> _mainBike() async {
  final me = await Session.me();
  final bikes = await GarageApi.list(me.id);
  if (bikes.isEmpty) return null;
  final b = bikes.firstWhere((b) => b.isMain, orElse: () => bikes.first);
  return '${b.brand} ${b.model}'.trim();
}

class _StoryEditorScreenState extends State<StoryEditorScreen> {
  final _stageKey = GlobalKey();
  final _overlayKey = GlobalKey();
  final _items = <_Item>[];
  final _strokes = <_Stroke>[];
  final _undo = <_Snapshot>[];
  int _filter = 0;

  bool _drawing = false;
  Color _penColor = AppColors.accent;
  double _penWidth = .014;

  /// Texto que se está escribiendo (nuevo o existente).
  _Item? _editing;
  bool _editingIsNew = false;
  final _textCtrl = TextEditingController();

  int? _dragging;
  bool _overTrash = false;
  Size _stageSize = Size.zero;

  bool _showFilterName = false;
  Timer? _filterTimer;

  String? _placeName;
  bool _publishing = false;

  VideoPlayerController? _video;

  bool get _isVideo => widget.media.isVideo;

  @override
  void initState() {
    super.initState();
    if (_isVideo) {
      _video = VideoPlayerController.file(File(widget.media.path))
        ..setLooping(true)
        ..initialize().then((_) {
          if (!mounted) return;
          setState(() {});
          _video?.play();
        });
    }
  }

  @override
  void dispose() {
    _filterTimer?.cancel();
    _textCtrl.dispose();
    _video?.dispose();
    super.dispose();
  }

  void _checkpoint() {
    _undo.add(_Snapshot(_items, _strokes, _filter));
    if (_undo.length > 40) _undo.removeAt(0);
  }

  void _doUndo() {
    if (_undo.isEmpty) return;
    final s = _undo.removeLast();
    setState(() {
      _items
        ..clear()
        ..addAll(s.items);
      _strokes
        ..clear()
        ..addAll(s.strokes);
      _filter = s.filter;
    });
  }

  // ---- Filtros ----

  void _swipeFilter(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (v.abs() < 150) return;
    _checkpoint();
    setState(() {
      _filter = (_filter + (v < 0 ? 1 : -1)) % storyFilters.length;
      if (_filter < 0) _filter += storyFilters.length;
      _showFilterName = true;
    });
    _filterTimer?.cancel();
    _filterTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _showFilterName = false);
    });
  }

  // ---- Texto ----

  void _newText() {
    _textCtrl.text = '';
    setState(() {
      _drawing = false;
      _editing = _Item.text(text: '');
      _editingIsNew = true;
    });
  }

  void _editText(_Item it) {
    _textCtrl.text = it.text;
    setState(() {
      _editing = it;
      _editingIsNew = false;
    });
  }

  void _finishText() {
    final it = _editing;
    if (it == null) return;
    final t = _textCtrl.text.trim();
    _checkpoint();
    setState(() {
      if (_editingIsNew) {
        if (t.isNotEmpty) _items.add(it..text = t);
      } else if (t.isEmpty) {
        _items.remove(it);
      } else {
        it.text = t;
      }
      _editing = null;
    });
  }

  // ---- Pegatinas ----

  Future<void> _stickers() async {
    final picked = await showRSheet<_StickerChoice>(
      context,
      title: 'Pegatinas',
      heightFactor: .62,
      builder: (ctx) => _StickerSheet(onPick: (c) => Navigator.pop(ctx, c)),
    );
    if (picked == null || !mounted) return;
    String? label = picked.label;
    if (picked.load != null) {
      setState(() => _publishing = true);
      try {
        label = await picked.load!();
      } catch (_) {
        label = null;
      }
      if (!mounted) return;
      setState(() => _publishing = false);
      if (label == null || label.isEmpty) {
        showSnack(context, picked.emptyMessage);
        return;
      }
      if (picked.isPlace) _placeName = label;
    }
    _checkpoint();
    setState(() => _items.add(_Item.sticker(text: label!, icon: picked.icon)));
  }

  // ---- Mover / escalar / girar / borrar ----

  late Offset _startPos;
  late double _startScale;
  late double _startRot;

  void _itemStart(int i) {
    _checkpoint();
    final it = _items[i];
    _startPos = it.pos;
    _startScale = it.scale;
    _startRot = it.rotation;
    setState(() => _dragging = i);
  }

  void _itemUpdate(int i, ScaleUpdateDetails d) {
    if (_stageSize == Size.zero) return;
    final it = _items[i];
    final box = _stageKey.currentContext?.findRenderObject() as RenderBox?;
    final local = box?.globalToLocal(d.focalPoint) ?? Offset.zero;
    setState(() {
      _startPos += Offset(
        d.focalPointDelta.dx / _stageSize.width,
        d.focalPointDelta.dy / _stageSize.height,
      );
      it.pos = Offset(
        _startPos.dx.clamp(-.1, 1.1),
        _startPos.dy.clamp(-.1, 1.1),
      );
      it.scale = (_startScale * d.scale).clamp(.3, 6);
      it.rotation = _startRot + d.rotation;
      // Papelera abajo en el centro del lienzo.
      _overTrash =
          local.dy > _stageSize.height - 110 &&
          (local.dx - _stageSize.width / 2).abs() < 60;
    });
  }

  void _itemEnd(int i) {
    setState(() {
      if (_overTrash && i < _items.length) _items.removeAt(i);
      _dragging = null;
      _overTrash = false;
    });
  }

  void _itemTap(_Item it) {
    if (it.kind == _Kind.text) {
      _editText(it);
    } else {
      _checkpoint();
      setState(() => it.style = (it.style + 1) % 3);
    }
  }

  // ---- Dibujo ----

  void _drawStart(DragStartDetails d) {
    _checkpoint();
    setState(
      () => _strokes.add(
        _Stroke(_penColor, _penWidth)..points.add(_frac(d.localPosition)),
      ),
    );
  }

  void _drawUpdate(DragUpdateDetails d) {
    if (_strokes.isEmpty) return;
    setState(() => _strokes.last.points.add(_frac(d.localPosition)));
  }

  Offset _frac(Offset p) => Offset(
    p.dx / _stageSize.width.clamp(1, double.infinity),
    p.dy / _stageSize.height.clamp(1, double.infinity),
  );

  // ---- Publicar ----

  Future<void> _publish() async {
    if (_publishing) return;
    setState(() => _publishing = true);
    try {
      final NewStory story;
      if (_isVideo) {
        final bytes = await File(widget.media.path).readAsBytes();
        final v = _video?.value;
        Uint8List? overlay;
        if (_items.isNotEmpty || _strokes.isNotEmpty) {
          final b =
              _overlayKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final im = await b.toImage(pixelRatio: 1080 / b.size.width);
          final png = await im.toByteData(format: ui.ImageByteFormat.png);
          im.dispose();
          overlay = png!.buffer.asUint8List();
        }
        story = NewStory(
          bytes: bytes,
          isVideo: true,
          overlayPng: overlay,
          filter: _filter == 0 ? null : storyFilters[_filter].slug,
          durationS:
              widget.media.durationS ??
              ((v?.duration.inMilliseconds ?? 1000) / 1000).ceil(),
          width: v?.size.width.round(),
          height: v?.size.height.round(),
          placeName: _placeName,
        );
      } else {
        final boundary =
            _stageKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(
          pixelRatio: 1080 / boundary.size.width,
        );
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        final w = image.width;
        final h = image.height;
        image.dispose();
        final jpg = await compute(encodeStoryJpeg, (
          data!.buffer.asUint8List(),
          w,
          h,
        ));
        story = NewStory(
          bytes: jpg,
          isVideo: false,
          width: w,
          height: h,
          placeName: _placeName,
        );
      }
      await StoriesApi.publish(story);
      if (!mounted) return;
      showSnack(context, 'Historia publicada · se borra en 24 h');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _publishing = false);
      showSnack(
        context,
        e is ApiException ? e.message : 'No se ha podido publicar la historia.',
      );
    }
  }

  // ---- Interfaz ----

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _editing == null && !_drawing,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_editing != null) _finishText();
        if (_drawing) setState(() => _drawing = false);
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 9 / 16,
                    child: LayoutBuilder(
                      builder: (context, c) {
                        _stageSize = c.biggest;
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              RepaintBoundary(
                                key: _stageKey,
                                child: _stage(c.biggest),
                              ),
                              if (_drawing)
                                GestureDetector(
                                  onPanStart: _drawStart,
                                  onPanUpdate: _drawUpdate,
                                ),
                              _filterName(),
                              if (_editing == null) _topTools(),
                              if (_drawing) _drawTools(),
                              if (_dragging != null) _trash(),
                              if (_editing != null) _textEditor(),
                              if (_publishing)
                                const ColoredBox(
                                  color: Colors.black45,
                                  child: Center(
                                    child: CircularProgressIndicator(
                                      color: AppColors.accent,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (_editing == null && !_drawing) _bottomBar(),
            ],
          ),
        ),
      ),
    );
  }

  /// Lo que se guarda: fondo con filtro, dibujo, textos y pegatinas.
  Widget _stage(Size size) {
    final f = storyFilters[_filter].matrix;
    Widget bg = _isVideo ? _videoBackground() : _photoBackground();
    if (f != null) {
      bg = ColorFiltered(colorFilter: ColorFilter.matrix(f), child: bg);
    }
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: _drawing ? null : _newText,
            onHorizontalDragEnd: _drawing ? null : _swipeFilter,
            child: bg,
          ),
          // Capa de efectos: en vídeos se sube aparte (PNG transparente).
          RepaintBoundary(
            key: _overlayKey,
            child: Stack(
              fit: StackFit.expand,
              children: [
                IgnorePointer(
                  child: CustomPaint(painter: _StrokesPainter(_strokes)),
                ),
                for (var i = 0; i < _items.length; i++)
                  if (!identical(_items[i], _editing))
                    Positioned(
                      left: _items[i].pos.dx * size.width,
                      top: _items[i].pos.dy * size.height,
                      child: FractionalTranslation(
                        translation: const Offset(-.5, -.5),
                        child: IgnorePointer(
                          ignoring: _drawing,
                          child: GestureDetector(
                            onTap: () => _itemTap(_items[i]),
                            onScaleStart: (_) => _itemStart(i),
                            onScaleUpdate: (d) => _itemUpdate(i, d),
                            onScaleEnd: (_) => _itemEnd(i),
                            child: Transform.rotate(
                              angle: _items[i].rotation,
                              child: Transform.scale(
                                scale: _items[i].scale,
                                child: Opacity(
                                  opacity: _dragging == i && _overTrash
                                      ? .4
                                      : 1,
                                  child: _ItemView(
                                    _items[i],
                                    maxWidth: size.width * .85,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _photoBackground() {
    final file = File(widget.media.path);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Fondo difuminado por si la foto no es vertical.
        ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 28, sigmaY: 28),
          child: Image.file(file, fit: BoxFit.cover),
        ),
        Image.file(file, fit: BoxFit.contain),
      ],
    );
  }

  Widget _videoBackground() {
    final v = _video;
    if (v == null || !v.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.accent),
      );
    }
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: v.value.size.width,
        height: v.value.size.height,
        child: VideoPlayer(v),
      ),
    );
  }

  Widget _filterName() {
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _showFilterName ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                storyFilters[_filter].name,
                style: titleStyle(
                  context,
                  30,
                ).copyWith(shadows: const [Shadow(blurRadius: 12)]),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < storyFilters.length; i++)
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: i == _filter ? Colors.white : Colors.white38,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topTools() {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Tool(
            tooltip: _drawing ? 'Terminar dibujo' : 'Volver a la cámara',
            icon: _drawing ? Icons.check : Icons.arrow_back,
            onTap: _drawing
                ? () => setState(() => _drawing = false)
                : () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 8),
          if (_undo.isNotEmpty)
            _Tool(tooltip: 'Deshacer', icon: Icons.undo, onTap: _doUndo),
          const Spacer(),
          if (!_drawing)
            Column(
              children: [
                _Tool(tooltip: 'Añadir texto', label: 'Aa', onTap: _newText),
                const SizedBox(height: 10),
                _Tool(
                  tooltip: 'Pegatinas',
                  icon: Icons.sell_outlined,
                  onTap: _stickers,
                ),
                const SizedBox(height: 10),
                _Tool(
                  tooltip: 'Dibujar',
                  icon: Icons.brush_outlined,
                  onTap: () => setState(() => _drawing = true),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _drawTools() {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final w in const [.008, .014, .026])
                  GestureDetector(
                    onTap: () => setState(() => _penWidth = w),
                    child: Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      child: Container(
                        width: w * 700,
                        height: w * 700,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _penWidth == w ? Colors.white : Colors.white54,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _ColorRow(
              selected: _penColor,
              onPick: (c) => setState(() => _penColor = c),
            ),
          ],
        ),
      ),
    );
  }

  Widget _trash() {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 22),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: _overTrash ? 64 : 52,
          height: _overTrash ? 64 : 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _overTrash ? const Color(0xFFFF3B30) : Colors.black54,
            border: Border.all(color: Colors.white70, width: 2),
          ),
          child: const Icon(Icons.delete_outline, color: Colors.white),
        ),
      ),
    );
  }

  Widget _textEditor() {
    final it = _editing!;
    return ColoredBox(
      color: Colors.black54,
      child: Stack(
        children: [
          Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  _Tool(
                    tooltip: 'Fondo del texto',
                    icon: Icons.format_color_fill,
                    onTap: () => setState(() => it.style = (it.style + 1) % 3),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _finishText,
                    child: Text(
                      'Listo',
                      style: bodyStyle(context, 17, weight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 4,
            top: 80,
            bottom: 160,
            child: RotatedBox(
              quarterTurns: 3,
              child: Slider(
                value: it.fontSize,
                min: 16,
                max: 64,
                activeColor: Colors.white,
                inactiveColor: Colors.white24,
                onChanged: (v) => setState(() => it.fontSize = v),
              ),
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 44),
              child: _ItemView(
                it,
                maxWidth: _stageSize.width * .8,
                editor: TextField(
                  controller: _textCtrl,
                  autofocus: true,
                  maxLines: null,
                  maxLength: 120,
                  textAlign: TextAlign.center,
                  cursorColor: AppColors.accent,
                  style: _ItemView.textStyle(it),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    counterText: '',
                    isCollapsed: true,
                    hintText: 'Escribe algo…',
                    hintStyle: TextStyle(color: Colors.white54),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom > 0 ? 12 : 24,
              ),
              child: _ColorRow(
                selected: it.color,
                onPick: (c) => setState(() => it.color = c),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Desliza para cambiar el filtro',
              style: bodyStyle(context, 12, color: Colors.white54),
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: _publishing ? null : _publish,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              shape: const StadiumBorder(),
            ),
            icon: const Icon(Icons.send_rounded, size: 18),
            label: Text(
              'Tu historia',
              style: bodyStyle(context, 15, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// JPEG de la imagen final (en otro isolate: tarda un poco en móviles lentos).
Uint8List encodeStoryJpeg((Uint8List, int, int) a) {
  final (rgba, w, h) = a;
  final im = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: rgba.buffer,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return img.encodeJpg(im, quality: 86);
}

class _ItemView extends StatelessWidget {
  const _ItemView(this.it, {required this.maxWidth, this.editor});

  final _Item it;
  final double maxWidth;
  final Widget? editor;

  static Color _textColor(_Item it) => it.style == 1
      ? (it.color.computeLuminance() > .5 ? Colors.black : Colors.white)
      : it.color;

  static TextStyle textStyle(_Item it) => TextStyle(
    fontSize: it.fontSize,
    fontWeight: FontWeight.w800,
    height: 1.15,
    color: _textColor(it),
    shadows: it.style == 0
        ? const [Shadow(blurRadius: 8, color: Colors.black54)]
        : null,
  );

  @override
  Widget build(BuildContext context) {
    if (it.kind == _Kind.sticker) {
      final (bg, fg) = switch (it.style) {
        0 => (AppColors.accent, Colors.white),
        1 => (Colors.white, const Color(0xFF15171C)),
        _ => (Colors.black54, Colors.white),
      };
      return Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          boxShadow: const [BoxShadow(blurRadius: 10, color: Colors.black26)],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(it.icon, color: fg, size: 20),
            const SizedBox(width: 6),
            Text(
              it.text.toUpperCase(),
              style: TextStyle(
                color: fg,
                fontSize: 16,
                fontWeight: FontWeight.w900,
                letterSpacing: .5,
              ),
            ),
          ],
        ),
      );
    }
    final bg = switch (it.style) {
      1 => it.color,
      2 => Colors.black54,
      _ => null,
    };
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: bg == null
            ? EdgeInsets.zero
            : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: bg == null
            ? null
            : BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
        child:
            editor ??
            Text(it.text, textAlign: TextAlign.center, style: textStyle(it)),
      ),
    );
  }
}

class _StrokesPainter extends CustomPainter {
  _StrokesPainter(this.strokes);
  final List<_Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      final paint = Paint()
        ..color = s.color
        ..strokeWidth = s.width * size.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final pts = [
        for (final p in s.points) Offset(p.dx * size.width, p.dy * size.height),
      ];
      if (pts.length == 1) {
        canvas.drawPoints(ui.PointMode.points, pts, paint);
        continue;
      }
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length - 1; i++) {
        final mid = Offset.lerp(pts[i], pts[i + 1], .5)!;
        path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
      }
      path.lineTo(pts.last.dx, pts.last.dy);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_StrokesPainter old) => true;
}

class _ColorRow extends StatelessWidget {
  const _ColorRow({required this.selected, required this.onPick});
  final Color selected;
  final ValueChanged<Color> onPick;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final c in _palette)
          Semantics(
            button: true,
            label: 'Color',
            child: GestureDetector(
              onTap: () => onPick(c),
              child: Container(
                width: c == selected ? 32 : 26,
                height: c == selected ? 32 : 26,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.5),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Tool extends StatelessWidget {
  const _Tool({
    required this.tooltip,
    required this.onTap,
    this.icon,
    this.label,
  });

  final String tooltip;
  final VoidCallback onTap;
  final IconData? icon;
  final String? label;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black45,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: icon != null
                  ? Icon(icon, color: Colors.white, size: 22)
                  : Text(
                      label ?? '',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StickerChoice {
  const _StickerChoice(
    this.icon,
    this.label, {
    this.load,
    this.emptyMessage = '',
    this.isPlace = false,
  });
  final IconData icon;
  final String label;
  final Future<String?> Function()? load;
  final String emptyMessage;
  final bool isPlace;
}

String _hourNow() {
  final n = DateTime.now();
  return '${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
}

String _dateNow() {
  const days = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
  const months = [
    'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
    'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
  ];
  final n = DateTime.now();
  return '${days[n.weekday - 1]} ${n.day} ${months[n.month - 1]}';
}

class _StickerSheet extends StatelessWidget {
  const _StickerSheet({required this.onPick});
  final ValueChanged<_StickerChoice> onPick;

  @override
  Widget build(BuildContext context) {
    final live = [
      _StickerChoice(
        Icons.place,
        'Ubicación',
        load: StoryEditorScreen.placeName,
        emptyMessage: 'No se ha podido saber dónde estás.',
        isPlace: true,
      ),
      _StickerChoice(
        Icons.route,
        'Última ruta',
        load: StoryEditorScreen.lastRide,
        emptyMessage: 'Aún no tienes rutas grabadas.',
      ),
      _StickerChoice(
        Icons.two_wheeler,
        'Mi moto',
        load: StoryEditorScreen.mainBike,
        emptyMessage: 'Aún no tienes motos en el garaje.',
      ),
      _StickerChoice(Icons.schedule, _hourNow()),
      _StickerChoice(Icons.calendar_today, _dateNow()),
    ];
    const fixed = [
      _StickerChoice(Icons.sports_motorsports, 'Rodando'),
      _StickerChoice(Icons.local_cafe, 'Parada café'),
      _StickerChoice(Icons.landscape, 'Puerto'),
      _StickerChoice(Icons.turn_sharp_right, 'Curvas'),
      _StickerChoice(Icons.groups, 'Quedada'),
      _StickerChoice(Icons.wb_sunny, 'Solazo'),
      _StickerChoice(Icons.water_drop, 'Con lluvia'),
      _StickerChoice(Icons.local_gas_station, 'Repostando'),
      _StickerChoice(Icons.build, 'Taller'),
    ];
    Widget chip(_StickerChoice c) => ActionChip(
      onPressed: () => onPick(c),
      avatar: Icon(c.icon, size: 18, color: AppColors.accent),
      label: Text(c.label, style: bodyStyle(context, 14)),
      backgroundColor: AppColors.surface,
      side: const BorderSide(color: AppColors.border),
      shape: const StadiumBorder(),
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(
          'Con tus datos',
          style: bodyStyle(context, 13, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final c in live) chip(c)],
        ),
        const SizedBox(height: 18),
        Text(
          'Moteras',
          style: bodyStyle(context, 13, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final c in fixed) chip(c)],
        ),
        const SizedBox(height: 14),
        Text(
          'Toca una pegatina ya puesta para cambiarle el color. '
          'Arrástrala a la papelera para quitarla.',
          style: bodyStyle(context, 12, color: AppColors.textMuted),
        ),
      ],
    );
  }
}
