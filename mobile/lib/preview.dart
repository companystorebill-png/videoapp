import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Export jaisa andaza: size, rotate, filter, logo aur text.
class Preview extends StatelessWidget {
  const Preview({super.key, required this.player, required this.width,
      required this.height, required this.turns, required this.gray,
      required this.bright, required this.text, required this.color,
      required this.textSize, required this.pos, required this.range,
      required this.span, this.logo});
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
    return FittedBox(
      child: SizedBox(
        width: width,
        height: height,
        child: Stack(fit: StackFit.expand, children: [
          FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: video),
          if (logo != null)
            Align(
                alignment: const Alignment(0.7, -0.8),
                child: Image.file(File(logo!), width: 160)),
          ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: player,
              builder: (_, v, __) {
                final at = (v.position.inMilliseconds - range.start) /
                    (range.end - range.start);
                if (text.isEmpty || at < span.start || at > span.end) {
                  return const SizedBox();
                }
                return Align(
                    alignment: Alignment(0, -pos),
                    child: Text(text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Color(color),
                            backgroundColor: const Color(0x99000000),
                            fontSize: textSize)));
              }),
        ]),
      ),
    );
  }
}
