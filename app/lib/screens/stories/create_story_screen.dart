import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

import '../../data/stories_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';
import 'story_editor_screen.dart';

/// Foto o vídeo elegido para la historia.
class StoryMedia {
  const StoryMedia({required this.path, required this.isVideo, this.durationS});
  final String path;
  final bool isVideo;
  final int? durationS;
}

/// 2d · Crear historia: cámara a pantalla completa.
/// Toca = foto · mantén pulsado = vídeo (hasta 15 s) · galería.
class CreateStoryScreen extends StatefulWidget {
  const CreateStoryScreen({super.key});

  /// Los tests los sustituyen (no hay cámara).
  static Future<List<CameraDescription>> Function() cameras = availableCameras;
  static Future<XFile?> Function() pickFromGallery = () =>
      // Las fotos llegan ya reducidas (la historia se guarda a 1080 px de
      // ancho): así el editor no carga en memoria una foto de 50 MP.
      ImagePicker().pickMedia(
        maxWidth: 2160,
        maxHeight: 2160,
        imageQuality: 92,
      );

  @override
  State<CreateStoryScreen> createState() => _CreateStoryScreenState();
}

class _CreateStoryScreenState extends State<CreateStoryScreen>
    with WidgetsBindingObserver {
  List<CameraDescription> _cams = const [];
  int _camIndex = 0;
  CameraController? _ctrl;
  FlashMode _flash = FlashMode.off;
  String? _error;
  bool _busy = false;

  bool _recording = false;
  final _recordWatch = Stopwatch();
  Timer? _recordTick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordTick?.cancel();
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _ctrl;
    if (state == AppLifecycleState.inactive) {
      if (_recording) _stopVideo();
      _ctrl = null;
      c?.dispose();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed && c == null) {
      _open();
    }
  }

  Future<void> _start() async {
    try {
      _cams = await CreateStoryScreen.cameras();
    } catch (_) {
      _cams = const [];
    }
    if (!mounted) return;
    if (_cams.isEmpty) {
      setState(() => _error = 'No se encuentra ninguna cámara.');
      return;
    }
    final back = _cams.indexWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
    );
    _camIndex = back < 0 ? 0 : back;
    await _open();
  }

  Future<void> _open() async {
    if (_cams.isEmpty) return;
    final old = _ctrl;
    _ctrl = null;
    if (mounted) setState(() {});
    await old?.dispose();
    final c = CameraController(
      _cams[_camIndex],
      ResolutionPreset.high,
      // ~6 Mb/s: un vídeo de 15 s ocupa unos 11 MB (la API admite 20 MB).
      videoBitrate: 6000000,
    );
    try {
      await c.initialize();
      await c.setFlashMode(_flash).catchError((_) {});
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        _ctrl = c;
        _error = null;
      });
    } on CameraException catch (e) {
      await c.dispose();
      if (!mounted) return;
      setState(
        () =>
            _error = e.code.contains('Access') || e.code.contains('Permission')
            ? 'MotoVerse necesita permiso de cámara y micrófono para hacer '
                  'historias. Actívalo en los ajustes del móvil.'
            : 'No se ha podido abrir la cámara.',
      );
    }
  }

  void _flip() {
    if (_cams.length < 2 || _recording) return;
    _camIndex = (_camIndex + 1) % _cams.length;
    _open();
  }

  Future<void> _toggleFlash() async {
    final next = switch (_flash) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.always,
      _ => FlashMode.off,
    };
    setState(() => _flash = next);
    try {
      await _ctrl?.setFlashMode(next);
    } catch (_) {}
  }

  Future<void> _photo() async {
    final c = _ctrl;
    if (c == null || _busy || _recording) return;
    setState(() => _busy = true);
    try {
      final f = await c.takePicture();
      await _edit(StoryMedia(path: f.path, isVideo: false));
    } catch (_) {
      if (mounted) showSnack(context, 'No se ha podido hacer la foto.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startVideo() async {
    final c = _ctrl;
    if (c == null || _busy || _recording) return;
    try {
      await c.startVideoRecording();
    } catch (_) {
      if (mounted) showSnack(context, 'No se ha podido grabar el vídeo.');
      return;
    }
    _recordWatch
      ..reset()
      ..start();
    _recordTick = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_recordWatch.elapsed.inMilliseconds >= storyMaxSeconds * 1000) {
        _stopVideo();
      } else if (mounted) {
        setState(() {});
      }
    });
    setState(() => _recording = true);
  }

  Future<void> _stopVideo() async {
    final c = _ctrl;
    if (!_recording || c == null) return;
    _recordTick?.cancel();
    _recordWatch.stop();
    setState(() {
      _recording = false;
      _busy = true;
    });
    try {
      final f = await c.stopVideoRecording();
      final secs = (_recordWatch.elapsedMilliseconds / 1000).ceil();
      if (_recordWatch.elapsedMilliseconds < 600) {
        // Un toque muy corto: mejor una foto que un vídeo de medio segundo.
        if (mounted) showSnack(context, 'Mantén pulsado para grabar vídeo.');
        return;
      }
      await _edit(
        StoryMedia(
          path: f.path,
          isVideo: true,
          durationS: secs.clamp(1, storyMaxSeconds),
        ),
      );
    } catch (_) {
      if (mounted) showSnack(context, 'No se ha podido guardar el vídeo.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _gallery() async {
    if (_busy || _recording) return;
    final XFile? f;
    try {
      f = await CreateStoryScreen.pickFromGallery();
    } catch (_) {
      if (mounted) showSnack(context, 'No se ha podido abrir la galería.');
      return;
    }
    if (f == null || !mounted) return;
    final mime = f.mimeType ?? '';
    final isVideo =
        mime.startsWith('video/') ||
        RegExp(
          r'\.(mp4|mov|3gp|webm|mkv)$',
          caseSensitive: false,
        ).hasMatch(f.path);
    int? secs;
    if (isVideo) {
      final v = VideoPlayerController.file(File(f.path));
      try {
        await v.initialize();
        secs = (v.value.duration.inMilliseconds / 1000).ceil();
      } catch (_) {
      } finally {
        await v.dispose();
      }
      if (!mounted) return;
      if (secs == null) {
        showSnack(context, 'No se ha podido leer ese vídeo.');
        return;
      }
      if (secs > storyMaxSeconds) {
        showSnack(
          context,
          'Ese vídeo dura $secs s. Las historias son de 15 s como mucho.',
        );
        return;
      }
    }
    await _edit(StoryMedia(path: f.path, isVideo: isVideo, durationS: secs));
  }

  Future<void> _edit(StoryMedia media) async {
    if (!mounted) return;
    final published = await push<bool>(
      context,
      StoryEditorScreen(media: media),
    );
    if (published == true && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final c = _ctrl;
    final progress = _recording
        ? _recordWatch.elapsedMilliseconds / (storyMaxSeconds * 1000)
        : 0.0;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (c != null && c.value.isInitialized)
            ClipRect(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: c.value.previewSize?.height ?? 720,
                  height: c.value.previewSize?.width ?? 1280,
                  child: CameraPreview(c),
                ),
              ),
            )
          else if (_error != null)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.no_photography_outlined,
                      color: Colors.white54,
                      size: 48,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: bodyStyle(context, 15, color: Colors.white70),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Puedes elegir una foto o un vídeo de la galería.',
                      textAlign: TextAlign.center,
                      style: bodyStyle(context, 13, color: Colors.white54),
                    ),
                  ],
                ),
              ),
            )
          else
            const Center(
              child: CircularProgressIndicator(color: AppColors.accent),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 20),
              child: Column(
                children: [
                  Row(
                    children: [
                      _RoundIcon(
                        tooltip: 'Cerrar',
                        icon: Icons.close,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const Spacer(),
                      if (_recording)
                        _RecBadge(seconds: _recordWatch.elapsed.inSeconds),
                      const Spacer(),
                      _RoundIcon(
                        tooltip: 'Flash',
                        icon: switch (_flash) {
                          FlashMode.auto => Icons.flash_auto,
                          FlashMode.always => Icons.flash_on,
                          _ => Icons.flash_off,
                        },
                        onTap: c == null ? null : _toggleFlash,
                      ),
                    ],
                  ),
                  const Spacer(),
                  if (!_recording && c != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Text(
                        'Toca para foto · Mantén para vídeo',
                        style: bodyStyle(context, 13, color: Colors.white70),
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _RoundIcon(
                        tooltip: 'Galería',
                        icon: Icons.photo_library_outlined,
                        size: 52,
                        onTap: _gallery,
                      ),
                      Semantics(
                        button: true,
                        label: 'Hacer foto',
                        child: GestureDetector(
                          onTap: _photo,
                          onLongPressStart: (_) => _startVideo(),
                          onLongPressEnd: (_) => _stopVideo(),
                          child: _Shutter(
                            recording: _recording,
                            progress: progress,
                            busy: _busy,
                          ),
                        ),
                      ),
                      _RoundIcon(
                        tooltip: 'Girar cámara',
                        icon: Icons.cameraswitch_outlined,
                        size: 52,
                        onTap: _cams.length < 2 ? null : _flip,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Shutter extends StatelessWidget {
  const _Shutter({
    required this.recording,
    required this.progress,
    required this.busy,
  });

  final bool recording;
  final double progress;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final size = recording ? 96.0 : 80.0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.expand(
            child: CustomPaint(
              painter: _RingPainter(progress: progress, recording: recording),
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: recording ? 40 : 62,
            height: recording ? 40 : 62,
            decoration: BoxDecoration(
              color: recording ? AppColors.accent : Colors.white,
              borderRadius: BorderRadius.circular(recording ? 10 : 31),
            ),
            child: busy
                ? const Padding(
                    padding: EdgeInsets.all(18),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: AppColors.accent,
                    ),
                  )
                : null,
          ),
        ],
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.recording});
  final double progress;
  final bool recording;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.width / 2 - 3;
    final center = size.center(Offset.zero);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = Colors.white.withValues(alpha: recording ? .35 : .95),
    );
    if (recording) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        -math.pi / 2,
        2 * math.pi * progress.clamp(0, 1),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..color = AppColors.accent,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.recording != recording;
}

class _RecBadge extends StatelessWidget {
  const _RecBadge({required this.seconds});
  final int seconds;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.accent,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        '● 0:${seconds.toString().padLeft(2, '0')} / 0:15',
        style: bodyStyle(context, 13, weight: FontWeight.w700),
      ),
    );
  }
}

class _RoundIcon extends StatelessWidget {
  const _RoundIcon({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.size = 44,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.black38,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              color: onTap == null ? Colors.white30 : Colors.white,
              size: size * .5,
            ),
          ),
        ),
      ),
    );
  }
}
