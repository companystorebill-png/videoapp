import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Export jaisa andaza: size, rotate, filter, logo aur text.
class Preview extends StatelessWidget {
  const Preview({super.key, required this.player, required this.width,
      required this.height, required this.turns, required this.gray,
      required this.bright, required this.text, required this.color,
      required this.textSize, required this.pos, required this.range,
      required this.span, this.logo, this.crop = 1, this.cropAt = Alignment.center,
      required this.fx, required this.onDragStart, required this.onDrag,
      this.index = 0, this.count = 1});
  /// Ye kaunsa clip hai aur kul kitne hain (fade aur transition ke liye).
  final int index, count;
  final double crop;
  final Alignment cropAt;
  final Map<String, dynamic> fx;
  final VoidCallback onDragStart;
  final void Function(bool isText, double x, double y) onDrag;

  /// Daba kar rakhein, phir khisakayein. x, y: -1 se 1 (upar +).
  static Offset _from = Offset.zero;

  Widget draggable(bool isText, double x, double y, Widget child) {
    return Align(
        alignment: Alignment(x, -y),
        child: GestureDetector(
            onLongPressStart: (_) {
              _from = Offset(x, y);
              onDragStart();
            },
            onLongPressMoveUpdate: (d) => onDrag(
                isText,
                (_from.dx + d.localOffsetFromOrigin.dx * 2 / width).clamp(-1.0, 1.0),
                (_from.dy - d.localOffsetFromOrigin.dy * 2 / height).clamp(-1.0, 1.0)),
            child: child));
  }
  final VideoPlayerController player;
  final double width, height, bright, textSize, pos;
  final int turns, color;
  final bool gray;
  final String text;
  final RangeValues range, span;
  final String? logo;

  /// Zoom, pan, fade aur transition, export wale hisaab se.
  Widget moving(Widget child) => ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: player,
        child: child,
        builder: (_, v, child) {
          double n(String k) => (fx[k] as num).toDouble();
          final length = range.end - range.start;
          final at = (v.position.inMilliseconds - range.start).clamp(0.0, length);
          final p = length > 0 ? at / length : 0.0;
          var scale = n('zoomFrom') + (n('zoomTo') - n('zoomFrom')) * p;
          final dx = n('panFromX') + (n('panToX') - n('panFromX')) * p;
          final dy = n('panFromY') + (n('panToY') - n('panFromY')) * p;
          final speed = n('speed');
          var level = 1.0, white = false;
          if (fx['transition'] != 'none' && count > 1) {
            var away = 1.0;
            if (index > 0) away = (at / speed / 300).clamp(0.0, 1.0);
            if (index < count - 1) {
              final end = ((length - at) / speed / 300).clamp(0.0, 1.0);
              if (end < away) away = end;
            }
            if (fx['transition'] == 'zoom') {
              scale *= 1 + 0.4 * (1 - away);
            } else {
              level = away;
              white = fx['transition'] == 'white';
            }
          }
          var dark = 1.0;
          if (fx['fade'] == true) {
            if (index == 0) dark = (at / speed / 700).clamp(0.0, 1.0);
            if (count == 1) {
              final end = ((length - at) / speed / 700).clamp(0.0, 1.0);
              if (end < dark) dark = end;
            }
          }
          return ClipRect(
              child: Stack(fit: StackFit.expand, children: [
            Transform.translate(
                offset: Offset(dx * width / 2, -dy * height / 2),
                child: Transform.scale(scale: scale, child: child)),
            if (level < 1)
              ColoredBox(color: (white ? Colors.white : Colors.black).withOpacity(1 - level)),
            if (dark < 1) ColoredBox(color: Colors.black.withOpacity(1 - dark)),
          ]));
        },
      );

  @override
  Widget build(BuildContext context) {
    final size = player.value.size;
    final b = bright * 255;
    final r = gray ? 0.2126 : 1.0, g = gray ? 0.7152 : 0.0, bl = gray ? 0.0722 : 0.0;
    Widget video = RotatedBox(
        quarterTurns: turns,
        child: SizedBox(width: size.width, height: size.height, child: VideoPlayer(player)));
    video = ColorFiltered(
        colorFilter: ColorFilter.matrix([
          r, g, bl, 0, b,
          gray ? r : 0, gray ? g : 1, bl, 0, b,
          gray ? r : 0, g * (gray ? 1 : 0), gray ? bl : 1, 0, b,
          0, 0, 0, 1, 0,
        ]),
        child: video);
    const effects = <String, List<double>>{
      'sepia': [.393, .769, .189, 0, 0, .349, .686, .168, 0, 0, .272, .534, .131, 0, 0, 0, 0, 0, 1, 0],
      'invert': [-1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0],
      'warm': [1.15, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, .85, 0, 0, 0, 0, 0, 1, 0],
      'cool': [.85, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1.15, 0, 0, 0, 0, 0, 1, 0],
    };
    // contrast aur saturation
    final c = (fx['contrast'] as num).toDouble();
    final k = (1 + c) / (1 - c), t = 127.5 * (1 - k);
    video = ColorFiltered(
        colorFilter: ColorFilter.matrix(
            [k, 0, 0, 0, t, 0, k, 0, 0, t, 0, 0, k, 0, t, 0, 0, 0, 1, 0]),
        child: video);
    final s = 1 + (fx['saturation'] as num) / 100;
    final x = .2126 * (1 - s), y = .7152 * (1 - s), z = .0722 * (1 - s);
    video = ColorFiltered(
        colorFilter: ColorFilter.matrix(
            [x + s, y, z, 0, 0, x, y + s, z, 0, 0, x, y, z + s, 0, 0, 0, 0, 0, 1, 0]),
        child: video);
    final matrix = effects[fx['effect']];
    if (matrix != null) {
      video = ColorFiltered(colorFilter: ColorFilter.matrix(matrix), child: video);
    }
    if (fx['effect'] == 'mirror') video = Transform.flip(flipX: true, child: video);
    return FittedBox(
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(fit: StackFit.expand, children: [
          moving(ClipRect(
              child: Transform.scale(
                  scale: crop,
                  alignment: cropAt,
                  child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: video)))),
          if (fx['pip'] != '')
            PipVideo(
                key: ValueKey(fx['pip']),
                path: fx['pip'] as String,
                main: player,
                corner: fx['pipCorner'] as String,
                width: width,
                height: height),
          if (fx['mask'] != 'none') CustomPaint(painter: MaskPainter(fx['mask'] as String)),
          if (logo != null)
            Align(
                alignment: const Alignment(0.7, -0.8),
                child: Image.file(File(logo!), width: 160)),
          if (fx['sticker'] != '')
            ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: player,
              builder: (_, v, sticker) {
                final at = (v.position.inMilliseconds - range.start) / (range.end - range.start);
                return Visibility(
                    visible: at >= (fx['stickerFrom'] as num) && at <= (fx['stickerTo'] as num),
                    child: sticker!);
              },
              child: draggable(
                false,
                (fx['stickerX'] as num).toDouble(),
                (fx['stickerY'] as num).toDouble(),
                Transform.rotate(
                    angle: (fx['stickerTurn'] as num) * 3.14159265 / 180,
                    child: Text(fx['sticker'] as String,
                        style: TextStyle(fontSize: (fx['stickerSize'] as num).toDouble()))))),
          ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: player,
              builder: (_, v, __) {
                final at = (v.position.inMilliseconds - range.start) /
                    (range.end - range.start);
                if (text.isEmpty || at < span.start || at > span.end) {
                  return const SizedBox();
                }
                return draggable(
                    true,
                    (fx['textX'] as num).toDouble(),
                    pos,
                    Text(text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontFamily: fx['nastaliq'] == true ? 'Nastaliq' : null,
                            shadows: fx['shadow'] == true
                                ? const [Shadow(blurRadius: 6, offset: Offset(3, 3))]
                                : null,
                            color: Color(color),
                            backgroundColor: const Color(0x99000000),
                            fontSize: textSize)));
              }),
        ]),
      ),
    );
  }
}

class MaskPainter extends CustomPainter {
  MaskPainter(this.kind);
  final String kind;
  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final hole = Path();
    if (kind == 'circle') {
      hole.addOval(Rect.fromCircle(center: size.center(Offset.zero), radius: side / 2));
    } else {
      hole.addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(side * 0.12)));
    }
    canvas.drawPath(
        Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), hole),
        Paint()..color = const Color(0xFF000000));
  }

  @override
  bool shouldRepaint(MaskPainter old) => old.kind != kind;
}

/// Video par chhoti video: bina awaaz, baar baar, bari video ke saath.
class PipVideo extends StatefulWidget {
  const PipVideo({super.key, required this.path, required this.main,
      required this.corner, required this.width, required this.height});
  final String path, corner;
  final VideoPlayerController main;
  final double width, height;

  @override
  State<PipVideo> createState() => _PipVideoState();
}

class _PipVideoState extends State<PipVideo> {
  late final small = VideoPlayerController.file(File(widget.path),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));

  @override
  void initState() {
    super.initState();
    start();
  }

  Future<void> start() async {
    try {
      await small.initialize();
      await small.setVolume(0);
      await small.setLooping(true);
      if (!mounted) return;
      widget.main.addListener(sync);
      setState(() {});
      sync();
    } catch (_) {}
  }

  @override
  void didUpdateWidget(PipVideo old) {
    super.didUpdateWidget(old);
    if (old.main != widget.main && small.value.isInitialized) {
      old.main.removeListener(sync);
      widget.main.addListener(sync);
    }
  }

  void sync() {
    final playing = widget.main.value.isPlaying;
    if (playing == small.value.isPlaying) return;
    playing ? small.play() : small.pause();
  }

  @override
  void dispose() {
    widget.main.removeListener(sync);
    small.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!small.value.isInitialized) return const SizedBox();
    final size = small.value.size;
    final a = widget.width / size.width, b = widget.height / size.height;
    final scale = 0.35 * (a < b ? a : b);
    return Stack(children: [
      Positioned(
          left: widget.width * (widget.corner.endsWith('l') ? 0.2 : 0.8),
          top: widget.height * (widget.corner.startsWith('t') ? 0.2 : 0.8),
          child: FractionalTranslation(
              translation: const Offset(-0.5, -0.5),
              child: SizedBox(
                  width: size.width * scale,
                  height: size.height * scale,
                  child: VideoPlayer(small)))),
    ]);
  }
}
