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
      required this.fx, required this.onDragStart, required this.onDrag});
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
          ClipRect(
              child: Transform.scale(
                  scale: crop,
                  alignment: cropAt,
                  child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: video))),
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
