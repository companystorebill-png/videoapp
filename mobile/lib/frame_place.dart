import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// User video par picture ki jagah aur size set karta hai.
/// Wapas jagah video ke hisson (0 se 1) mein deta hai.
class FramePlacer extends StatefulWidget {
  const FramePlacer(this.video, this.photo, {super.key});
  final String video, photo;
  @override
  State<FramePlacer> createState() => _FramePlacerState();
}

class _FramePlacerState extends State<FramePlacer> {
  late final player = VideoPlayerController.file(File(widget.video));
  double photoRatio = 1;
  double width = 0.6, base = 0.6, at = 0;
  Offset center = const Offset(0.5, 0.5);

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final image = await decodeImageFromList(await File(widget.photo).readAsBytes());
    await player.initialize();
    if (mounted) setState(() => photoRatio = image.width / image.height);
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  /// Picture ki oonchai, video ki oonchai ke hisse mein.
  double get height => width * player.value.aspectRatio / photoRatio;

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Picture ki jagah set karein')),
      body: !player.value.isInitialized
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Column(children: [
              const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Ungli se khiskayein, do ungliyon se chhota bara karein')),
              Expanded(
                  child: Center(
                      child: AspectRatio(
                          aspectRatio: player.value.aspectRatio,
                          child: LayoutBuilder(builder: (_, box) {
                            final w = box.maxWidth, h = box.maxHeight;
                            return GestureDetector(
                                onScaleStart: (_) => base = width,
                                onScaleUpdate: (d) => setState(() {
                                      center = Offset(
                                          (center.dx + d.focalPointDelta.dx / w).clamp(0.0, 1.0),
                                          (center.dy + d.focalPointDelta.dy / h).clamp(0.0, 1.0));
                                      if (d.pointerCount > 1) width = (base * d.scale).clamp(0.1, 1.5);
                                    }),
                                child: ClipRect(
                                    child: Stack(children: [
                                  Positioned.fill(child: VideoPlayer(player)),
                                  Positioned(
                                      left: (center.dx - width / 2) * w,
                                      top: (center.dy - height / 2) * h,
                                      width: width * w,
                                      height: height * h,
                                      child: Image.file(File(widget.photo), fit: BoxFit.fill)),
                                ])));
                          })))),
              Row(children: [
                const SizedBox(width: 16),
                const Text('Size'),
                Expanded(
                    child: Slider(value: width, min: 0.1, max: 1.5, onChanged: (v) => setState(() => width = v))),
              ]),
              Row(children: [
                const SizedBox(width: 16),
                const Text('Video'),
                Expanded(
                    child: Slider(
                        value: at,
                        onChanged: (v) {
                          setState(() => at = v);
                          player.seekTo(player.value.duration * v);
                        })),
              ]),
              Padding(
                  padding: const EdgeInsets.all(12),
                  child: FilledButton(
                      onPressed: () => Navigator.pop(
                          context, Rect.fromCenter(center: center, width: width, height: height)),
                      child: const Text('Yahan lagayein'))),
            ])));
}
