import 'dart:io';
import 'package:video_player/video_player.dart';

/// Preview mein video ke saath chalne wali awaaz (music ya voice-over).
class SideAudio {
  VideoPlayerController? _player;
  String? _path;
  bool _busy = false;

  Future<void> sync(String? path, bool playing, int atMs, double volume, bool loop) async {
    if (_busy) return;
    _busy = true;
    try {
      if (_path != path) {
        await _player?.dispose();
        _player = null;
        _path = path;
        if (path != null) {
          final next = VideoPlayerController.file(File(path),
              videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
          await next.initialize();
          await next.setLooping(loop);
          _player = next;
        }
      }
      final audio = _player;
      if (audio == null) return;
      if (playing && !audio.value.isPlaying) {
        if (!loop && atMs >= audio.value.duration.inMilliseconds) return;
        await audio.seekTo(Duration(milliseconds: atMs));
        await audio.setVolume(volume);
        await audio.play();
      } else if (playing) {
        await audio.setVolume(volume); // fade ke liye
      } else if (audio.value.isPlaying) {
        await audio.pause();
      }
    } catch (_) {
      // preview awaaz na chale to bhi export chalta rahega
    } finally {
      _busy = false;
    }
  }

  void dispose() => _player?.dispose();
}
