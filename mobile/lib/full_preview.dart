import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Saare clips ek ke baad ek, text aur filter ke saath. Tap karke rokein.
class FullPreview extends StatefulWidget {
  const FullPreview({super.key, required this.clips, required this.speed, required this.volume, required this.frame, required this.sound});
  /// Music, voice aur effects: poori video mein kis waqt par hain.
  final void Function(int atMs, bool playing) sound;
  final Widget Function(VideoPlayerController, int, int, RangeValues) frame;
  final List<Map<String, dynamic>> clips;
  final double speed, volume;
  @override
  State<FullPreview> createState() => _FullPreviewState();
}

class _FullPreviewState extends State<FullPreview> {
  VideoPlayerController? player;
  int index = 0;
  bool moving = false;
  String? error;

  @override
  void initState() {
    super.initState();
    show(0);
  }

  Future<void> show(int i) async {
    moving = true;
    final clip = widget.clips[i];
    final next = VideoPlayerController.file(File(clip['path'] as String));
    try {
      await next.initialize();
      await next.seekTo(Duration(milliseconds: clip['start'] as int));
      await next.setPlaybackSpeed(widget.speed * (clip['rate'] as num? ?? 1));
      await next.setVolume(widget.volume);
    } catch (_) {
      await next.dispose();
      if (mounted) setState(() => error = 'Clip ${i + 1} nahi chali');
      return;
    }
    if (!mounted) return next.dispose();
    final old = player;
    setState(() {
      player = next;
      index = i;
    });
    old?.dispose();
    next.addListener(check);
    await next.play();
    moving = false;
  }

  /// Pichle clips ka waqt + is clip mein kitna chal chuka.
  int elapsed(VideoPlayerValue v) {
    var total = 0.0;
    for (var i = 0; i <= index; i++) {
      final clip = widget.clips[i];
      final start = clip['start'] as int;
      final end = clip['end'] as int;
      final until = i == index
          ? v.position.inMilliseconds
          : (end > 0 ? end : clip['len'] as int? ?? 0);
      final rate = widget.speed * (clip['rate'] as num? ?? 1);
      if (until > start) total += (until - start) / rate;
    }
    return total.round();
  }

  void check() {
    final v = player!.value;
    widget.sound(elapsed(v), v.isPlaying);
    final end = widget.clips[index]['end'] as int;
    final limit = end > 0 ? end : v.duration.inMilliseconds;
    if (moving || v.position.inMilliseconds < limit) return;
    moving = true;
    if (index + 1 < widget.clips.length) {
      show(index + 1);
    } else {
      player!.pause();
    }
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = player;
    return Scaffold(
      appBar: AppBar(title: Text('Clip ${index + 1} / ${widget.clips.length}')),
      body: Center(
          child: error != null
              ? Text(error!)
              : p == null
                  ? const CircularProgressIndicator()
                  : GestureDetector(
                      onTap: () => p.value.isPlaying ? p.pause() : p.play(),
                      child: widget.frame(
                          p,
                          index,
                          widget.clips.length,
                          RangeValues(
                              (widget.clips[index]['start'] as int).toDouble(),
                              ((widget.clips[index]['end'] as int) > 0
                                      ? widget.clips[index]['end'] as int
                                      : p.value.duration.inMilliseconds)
                                  .toDouble())))),
    );
  }
}
