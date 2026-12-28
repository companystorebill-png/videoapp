import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'api.dart';
import 'login.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Api.load();
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true),
    home: Api.token == null ? const Login() : const Editor(),
  ));
}

class Editor extends StatefulWidget {
  const Editor({super.key});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  static const channel = MethodChannel('video/trim');
  VideoPlayerController? player;
  String? source;
  RangeValues range = const RangeValues(0, 1);
  bool busy = false;
  int? videoId;
  int? projectId;
  String overlayText = '';
  int? musicId;
  String? musicPath;
  String? musicTitle;

  Future<void> editText() async {
    var value = overlayText;
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Video par text'),
        content: TextFormField(
            initialValue: value, maxLength: 40, onChanged: (v) => value = v),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, value.trim()),
              child: const Text('OK')),
        ],
      ),
    );
    if (result != null && mounted) setState(() => overlayText = result);
  }

  Future<void> chooseMusic() async {
    setState(() => busy = true);
    try {
      final list = await Api.musicList();
      if (!mounted) return;
      final choice = await showDialog<Map>(
        context: context,
        builder: (dialog) => SimpleDialog(title: const Text('Music'), children: [
          SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, {}),
              child: const Text('Koi music nahi')),
          for (final m in list)
            SimpleDialogOption(
                onPressed: () => Navigator.pop(dialog, m as Map),
                child: Text('${m['title']}')),
        ]),
      );
      if (choice == null) return;
      final id = choice['id'] as int?;
      String? path;
      if (id != null) {
        final dir = await getTemporaryDirectory();
        path = '${dir.path}/music_$id';
        await Api.downloadMusic(id, path);
      }
      if (!mounted) return;
      setState(() {
        musicId = id;
        musicPath = path;
        musicTitle = choice['title'] as String?;
      });
    } catch (e) {
      if (mounted) show('Music nahi mili: $e');
    } finally {
      if (mounted) setState(() => busy = false);
      if (mounted && Api.token == null) toLogin();
    }
  }

  void show(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  void toLogin() => Navigator.of(context)
      .pushReplacement(MaterialPageRoute(builder: (_) => const Login()));

  Future<void> saveProject() async {
    setState(() => busy = true);
    var message = 'Project save ho gaya';
    try {
      videoId ??= await Api.upload(source!);
      projectId = await Api.saveProject(projectId, 'Video $videoId', {
        'video_id': videoId,
        'trim': [range.start.round(), range.end.round()],
        'text': overlayText,
        'music_id': musicId,
      });
    } catch (e) {
      message = 'Server par save nahi hua: $e';
    }
    if (!mounted) return;
    setState(() => busy = false);
    show(message);
    if (Api.token == null) toLogin();
  }

  Future<void> logout() async {
    await Api.logout();
    if (mounted) toLogin();
  }

  Future<void> pick() async {
    final file = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (file == null) return;
    final next = VideoPlayerController.file(File(file.path));
    await next.initialize();
    next.addListener(() {
      if (next.value.isPlaying &&
          next.value.position.inMilliseconds >= range.end) {
        next.pause();
      }
    });
    await player?.dispose();
    setState(() {
      player = next;
      source = file.path;
      videoId = null;
      projectId = null;
      range = RangeValues(0, next.value.duration.inMilliseconds.toDouble());
    });
  }

  Future<void> save() async {
    setState(() => busy = true);
    var message = 'Video gallery mein save ho gayi';
    try {
      final dir = await getTemporaryDirectory();
      final out = '${dir.path}/trim_${DateTime.now().millisecondsSinceEpoch}.mp4';
      await channel.invokeMethod('trim', {
        'input': source,
        'output': out,
        'start': range.start.round(),
        'end': range.end.round(),
        'text': overlayText,
        'music': musicPath,
      });
      await Gal.putVideo(out);
    } catch (e) {
      message = 'Save nahi hui: $e';
    }
    if (!mounted) return;
    setState(() => busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  String time(double ms) => '${(ms / 1000).toStringAsFixed(1)}s';

  void play() {
    player!.seekTo(Duration(milliseconds: range.start.round()));
    player!.play();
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
      appBar: AppBar(title: const Text('Video editor'), actions: [
        IconButton(onPressed: busy ? null : pick, icon: const Icon(Icons.video_library)),
        IconButton(
            tooltip: 'Upload aur project save',
            onPressed: busy || source == null ? null : saveProject,
            icon: const Icon(Icons.cloud_upload)),
        IconButton(
            tooltip: 'Logout',
            onPressed: busy ? null : logout,
            icon: const Icon(Icons.logout)),
      ]),
      body: SafeArea(
        child: p == null
            ? Center(child: FilledButton(onPressed: pick, child: const Text('Video select karein')))
            : Column(children: [
                Expanded(child: Center(child: AspectRatio(aspectRatio: p.value.aspectRatio, child: VideoPlayer(p)))),
                IconButton(onPressed: play, iconSize: 48, icon: const Icon(Icons.play_circle)),
                RangeSlider(
                  values: range,
                  max: p.value.duration.inMilliseconds.toDouble(),
                  onChanged: busy
                      ? null
                      : (v) {
                          if (v.end - v.start < 500) return;
                          p.pause();
                          p.seekTo(Duration(milliseconds: (v.start != range.start ? v.start : v.end).round()));
                          setState(() => range = v);
                        },
                ),
                Text('${time(range.start)} se ${time(range.end)}'),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  TextButton.icon(
                      onPressed: busy ? null : editText,
                      icon: const Icon(Icons.title),
                      label: Text(overlayText.isEmpty ? 'Text' : 'Text badlein')),
                  TextButton.icon(
                      onPressed: busy ? null : chooseMusic,
                      icon: const Icon(Icons.music_note),
                      label: Text(musicTitle ?? 'Music')),
                ]),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(onPressed: busy ? null : save, child: Text(busy ? 'Intezar karein…' : 'Video export karein')),
                ),
              ]),
      ),
    );
  }
}
