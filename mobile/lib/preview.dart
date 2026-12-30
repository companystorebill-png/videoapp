import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'caption_style.dart';
import 'fade.dart';
import 'keyframes.dart';

/// Export jaisa andaza: size, rotate, filter, logo aur text.
class Preview extends StatelessWidget {
  const Preview({super.key, required this.player, required this.width,
      required this.height, required this.turns, required this.gray,
      required this.bright, required this.text, required this.color,
      required this.textSize, required this.pos, required this.range,
      required this.span, this.logo, this.crop = 1, this.cropAt = Alignment.center,
      required this.fx, required this.onDragStart, required this.onDrag, required this.onLayer,
      this.index = 0, this.count = 1, this.showCaptions = true, this.outMs = 1});
  final double outMs;
  final bool showCaptions;
  /// Ye kaunsa clip hai aur kul kitne hain (fade aur transition ke liye).
  final int index, count;
  final double crop;
  final Alignment cropAt;
  final Map<String, dynamic> fx;
  final VoidCallback onDragStart;
  final void Function(bool isText, double x, double y) onDrag;

  final void Function(int i, double x, double y) onLayer;

  /// Daba kar rakhein, phir khisakayein. x, y: -1 se 1 (upar +).
  static Offset _from = Offset.zero;

  Widget draggable(bool isText, double x, double y, Widget child,
      [void Function(double x, double y)? move]) {
    return Align(
        alignment: Alignment(x, -y),
        child: GestureDetector(
            onLongPressStart: (_) {
              _from = Offset(x, y);
              onDragStart();
            },
            onLongPressMoveUpdate: (d) {
              final nx = (_from.dx + d.localOffsetFromOrigin.dx * 2 / width).clamp(-1.0, 1.0);
              final ny = (_from.dy - d.localOffsetFromOrigin.dy * 2 / height).clamp(-1.0, 1.0);
              move != null ? move(nx, ny) : onDrag(isText, nx, ny);
            },
            child: child));
  }
  final VideoPlayerController player;
  final double width, height, bright, textSize, pos;
  final int turns, color;
  final bool gray;
  final String text;
  final RangeValues range, span;
  final String? logo;

  Widget layerText(int i, Map l) {
    double n(String k) => (l[k] as num).toDouble();
    return ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: player,
        builder: (_, v, __) {
          final at = (v.position.inMilliseconds - range.start) / (range.end - range.start);
          final timed = n('from') > 0 || n('to') < 1;
          if (timed && (index > 0 || at < n('from') || at > n('to'))) return const SizedBox();
          final keys = l['keys'] as Map?;
          final t = v.position.inMilliseconds;
          Widget animate(Widget child) => Opacity(
              opacity: keyValue(keys, 'alpha', t, 1).clamp(0.0, 1.0),
              child: Transform.rotate(
                  angle: keyValue(keys, 'turn', t, 0) * 3.14159265 / 180,
                  child: Transform.scale(scale: keyValue(keys, 'scale', t, 1), child: child)));
          return draggable(
              true,
              keyValue(keys, 'x', t, n('x')),
              keyValue(keys, 'y', t, n('y')),
              animate(Text(l['text'] as String,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontFamily: fx['nastaliq'] == true ? 'Nastaliq' : null,
                      shadows: fx['shadow'] == true
                          ? const [Shadow(blurRadius: 6, offset: Offset(3, 3))]
                          : null,
                      color: Color(l['color'] as int),
                      backgroundColor: l['sticker'] == true ? null : const Color(0x99000000),
                      fontSize: n('size')))),
              (x, y) => onLayer(i, x, y));
        });
  }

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
          var shiftX = 0.0, shiftY = 0.0, flip = 1.0, turn = 0.0;
          if (fx['transition'] != 'none' && count > 1) {
            var away = 1.0;
            if (index > 0) away = (at / speed / 300).clamp(0.0, 1.0);
            if (index < count - 1) {
              final end = ((length - at) / speed / 300).clamp(0.0, 1.0);
              if (end < away) away = end;
            }
            if (fx['transition'] == 'slide') shiftX = 1 - away;
            if (fx['transition'] == 'up') shiftY = away - 1;
            if (fx['transition'] == 'flip') flip = away.clamp(0.02, 1.0);
            if (fx['transition'] == 'zoom') {
              scale *= 1 + 0.4 * (1 - away);
            } else if (fx['transition'] == 'shrink') {
              scale *= 0.4 + 0.6 * away;
            } else if (fx['transition'] == 'black' || fx['transition'] == 'white') {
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
          if (index == 0) {
            final keys = fx['keys'] as Map?;
            final t = v.position.inMilliseconds;
            scale *= keyValue(keys, 'zoom', t, 1);
            shiftX += keyValue(keys, 'x', t, 0) / 2;
            shiftY += keyValue(keys, 'y', t, 0) / 2;
            turn = keyValue(keys, 'turn', t, 0) * 3.14159265 / 180;
            dark *= keyValue(keys, 'alpha', t, 1);
          }
          return ClipRect(
              child: Stack(fit: StackFit.expand, children: [
            Transform.translate(
                offset: Offset(dx * width / 2 + shiftX * width, dy * -height / 2 - shiftY * height),
                child: Transform.rotate(angle: turn, child: Transform.scale(scale: scale, child: Transform.scale(scaleX: flip, child: child)))),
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
      'vintage': [0.9,0.2,0,0,15.3, 0.1,0.85,0.05,0,7.6, 0.05,0.1,0.75,0,0, 0,0,0,1,0],
      'vivid': [1.3,-0.2,-0.1,0,0, -0.1,1.2,-0.1,0,0, -0.1,-0.2,1.3,0,0, 0,0,0,1,0],
      'noir': [0.32,1.07,0.11,0,-63.8, 0.32,1.07,0.11,0,-63.8, 0.32,1.07,0.11,0,-63.8, 0,0,0,1,0],
      'pink': [1.1,0,0,0,15.3, 0,0.95,0,0,0, 0,0,1.05,0,10.2, 0,0,0,1,0],
      'cinema': [1.15,0,0,0,5.1, 0,1.02,0,0,0, 0,0,0.85,0,20.4, 0,0,0,1,0],
      'soft': [0.85,0,0,0,25.5, 0,0.85,0,0,25.5, 0,0,0.85,0,25.5, 0,0,0,1,0],
      'forest': [0.9,0,0,0,0, 0,1.15,0,0,5.1, 0,0,0.9,0,0, 0,0,0,1,0],
      'night': [0.7,0,0,0,0, 0,0.8,0,0,0, 0,0,1.1,0,10.2, 0,0,0,1,0],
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
      final plain = video;
      video = ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: player,
          builder: (_, v, __) {
            final s = keyValue(fx['keys'] as Map?, 'strength', v.position.inMilliseconds, 1);
            return ColorFiltered(
                colorFilter: ColorFilter.matrix([
                  for (var i = 0; i < 20; i++)
                    (i % 6 == 0 ? 1.0 : 0.0) * (1 - s) + matrix[i] * s
                ]),
                child: plain);
          });
    }
    final unlit = video;
    video = ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: player,
        builder: (_, v, __) {
          final b = keyValue(fx['keys'] as Map?, 'bright', v.position.inMilliseconds, 0) * 255;
          return ColorFiltered(
              colorFilter: ColorFilter.matrix(
                  [1, 0, 0, 0, b, 0, 1, 0, 0, b, 0, 0, 1, 0, b, 0, 0, 0, 1, 0]),
              child: unlit);
        });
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
          for (var i = 0; i < ((fx['videos'] as List?)?.length ?? 0); i++)
            if (index == 0)
              PipVideo(
                  key: ValueKey('layer$i ${(fx['videos'] as List)[i]['path']}'),
                  path: (fx['videos'] as List)[i]['path'] as String,
                  main: player,
                  corner: (fx['videos'] as List)[i]['corner'] as String,
                  width: width,
                  height: height,
                  layer: (fx['videos'] as List)[i] as Map,
                  start: range.start,
                  speed: (fx['speed'] as num).toDouble()),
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
                final keys = index == 0 ? fx['textKeys'] as Map? : null;
                final t = v.position.inMilliseconds;
                return draggable(
                    true,
                    keyValue(keys, 'x', t, fx['textX'] as num),
                    keyValue(keys, 'y', t, pos),
                    Opacity(
                    opacity: keyValue(keys, 'alpha', t, 1).clamp(0.0, 1.0),
                    child: Transform.rotate(
                    angle: keyValue(keys, 'turn', t, 0) * 3.14159265 / 180,
                    child: Transform.scale(
                    scale: keyValue(keys, 'scale', t, 1),
                    child: Text(text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontFamily: fx['nastaliq'] == true ? 'Nastaliq' : null,
                            shadows: fx['shadow'] == true
                                ? const [Shadow(blurRadius: 6, offset: Offset(3, 3))]
                                : null,
                            color: Color(color),
                            backgroundColor: const Color(0x99000000),
                            fontSize: textSize))))));
              }),
          if (showCaptions)
            ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: player,
                builder: (_, v, __) {
                  final now = v.position.inMilliseconds;
                  for (final c in (fx['captions'] as List? ?? [])) {
                    if (now >= (c['s'] as num) && now < (c['e'] as num)) {
                      return Align(
                          alignment: const Alignment(0, 0.82),
                          child: Text.rich(
                              captionSpan(c as Map, now, fx['captionStyle'] as String, TextStyle(
                                  fontFamily: fx['nastaliq'] == true ? 'Nastaliq' : null,
                                  color: Colors.white,
                                  backgroundColor: const Color(0x99000000),
                                  fontSize: 40)),
                              textAlign: TextAlign.center));
                    }
                  }
                  return const SizedBox();
                }),
          for (var i = 0; i < ((fx['texts'] as List?)?.length ?? 0); i++)
            layerText(i, (fx['texts'] as List)[i] as Map),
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
      required this.corner, required this.width, required this.height,
      this.layer, this.start = 0, this.speed = 1});
  /// null ho to purani chhoti video: bina awaaz, baar baar.
  final Map? layer;
  final double start, speed;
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
      await small.setLooping(widget.layer == null);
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

  /// Layer ke andar kitne ms (bahar ho to null).
  int? local() {
    final l = widget.layer!;
    final t = (widget.main.value.position.inMilliseconds - widget.start) / widget.speed;
    final d = t - (l['at'] as num? ?? 0);
    final len = l['len'] as num? ?? double.infinity;
    return d >= 0 && d < len ? d.round() : null;
  }

  void sync() {
    if (widget.layer != null) {
      final t = local();
      final playing = widget.main.value.isPlaying;
      if (t == null) {
        if (small.value.isPlaying) small.pause();
        return;
      }
      final at = Duration(milliseconds: (widget.layer!['in'] as num? ?? 0).toInt() + t);
      small.setVolume(layerVolume(widget.layer!, t, widget.main.value.position.inMilliseconds));
      if (playing && !small.value.isPlaying) {
        small.seekTo(at);
        small.play();
      } else if (!playing) {
        if (small.value.isPlaying) small.pause();
        small.seekTo(at);
      }
      return;
    }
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
    Widget picture() {
    final keys = widget.layer?['keys'] as Map?;
    final now = widget.main.value.position.inMilliseconds;
    final left = widget.corner.endsWith('l'), top = widget.corner.startsWith('t');
    final x = keyValue(keys, 'x', now, left ? -0.6 : 0.6);
    final y = keyValue(keys, 'y', now, top ? 0.6 : -0.6);
    final grow = keyValue(keys, 'scale', now, 1);
    return Stack(children: [
      Positioned(
          left: widget.width * (1 + x) / 2,
          top: widget.height * (1 - y) / 2,
          child: FractionalTranslation(
              translation: const Offset(-0.5, -0.5),
              child: SizedBox(
                  width: size.width * scale * grow,
                  height: size.height * scale * grow,
                  child: Opacity(
                      opacity: keyValue(keys, 'alpha', now, 1).clamp(0.0, 1.0),
                      child: Transform.rotate(
                          angle: keyValue(keys, 'turn', now, 0) * 3.14159265 / 180,
                          child: VideoPlayer(small)))))),
    ]);
    }

    if (widget.layer == null) return picture();
    return ValueListenableBuilder<VideoPlayerValue>(
        valueListenable: widget.main,
        builder: (_, __, ___) => Visibility(
            visible: local() != null, maintainState: true, child: picture()));
  }
}
