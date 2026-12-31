import 'dart:ui' as ui;
import 'dart:math';
import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'api.dart';
import 'login.dart';
import 'options.dart';
import 'timeline.dart';
import 'preview.dart';
import 'side_audio.dart';
import 'sfx.dart';
import 'templates.dart';
import 'video_templates.dart';
import 'caption_style.dart';
import 'fade.dart';
import 'keyframes.dart';
import 'full_preview.dart';
import 'frame_place.dart';
import 'projects.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Api.load();
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: Colors.black,
      appBarTheme: const AppBarTheme(backgroundColor: Colors.black)),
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
  int textColor = 0xFFFFFFFF;
  double textSize = 48;
  double textPos = -0.7;
  double videoVolume = 1;
  double musicVolume = 1;
  Map<String, dynamic> fx = defaultFx();
  final progress = ValueNotifier<int?>(null);
  List<Map<String, dynamic>> joins = [];
  List<Uint8List> thumbs = [];
  RangeValues textSpan = const RangeValues(0, 1);
  String? logo;
  final undos = <Map<String, dynamic>>[];
  final redos = <Map<String, dynamic>>[];

  Map<String, dynamic> snapshot() => {
        'range': range, 'text': overlayText, 'color': textColor,
        'size': textSize, 'pos': textPos, 'video': videoVolume,
        'music': musicVolume, 'fx': {...fx}, 'joins': [...joins], 'logo': logo, 'span': textSpan,
      };

  void remember() {
    undos.add(snapshot());
    redos.clear();
  }

  void step(List<Map<String, dynamic>> from, List<Map<String, dynamic>> to) {
    scrub(null);
    to.add(snapshot());
    final s = from.removeLast();
    setState(() {
      range = s['range'];
      overlayText = s['text'];
      textColor = s['color'];
      textSize = s['size'];
      textPos = s['pos'];
      videoVolume = s['video'];
      musicVolume = s['music'];
      fx = s['fx'];
      joins = s['joins'];
      logo = s['logo'];
      textSpan = s['span'];
    });
    player!.setVolume(videoVolume);
    player!.setPlaybackSpeed(fx['speed'] as double);
  }

  Future<void> addClip() async {
    final file = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    final probe = VideoPlayerController.file(File(file.path));
    var len = 0;
    try {
      await probe.initialize();
      len = probe.value.duration.inMilliseconds;
    } catch (_) {
    } finally {
      await probe.dispose();
    }
    if (!mounted) return;
    remember();
    setState(() => joins.add({'path': file.path, 'start': 0, 'end': 0, 'len': len}));
  }

  void split() {
    final at = player!.value.position.inMilliseconds.toDouble();
    if (at < range.start + 500 || at > range.end - 500) {
      show('Video ko chala kar beech mein rokein, phir Split dabayein');
      return;
    }
    remember();
    setState(() {
      joins.insert(0, {'path': source, 'start': at.round(), 'end': range.end.round(), 'len': player!.value.duration.inMilliseconds});
      range = RangeValues(range.start, at);
      textSpan = const RangeValues(0, 1);
      resetTexts();
    });
  }


  Future<void> loadThumbs(String path) async {
    setState(() => thumbs = []);
    try {
      final list = await channel.invokeListMethod<Uint8List>('thumbs', {'input': path});
      if (mounted && source == path) setState(() => thumbs = list ?? []);
    } catch (_) {}
  }

  bool recording = false;
  int tab = 0;

  Future<void> record() async {
    try {
      if (!recording) {
        final dir = await getTemporaryDirectory();
        final path = '${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await channel.invokeMethod('record_start', {'output': path});
        remember();
        setState(() {
          recording = true;
          fx['voice'] = path;
        });
        await player!.seekTo(Duration(milliseconds: range.start.round()));
        await player!.play();
      } else {
        setState(() => recording = false);
        await player!.pause();
        await channel.invokeMethod('record_stop');
        final path = fx['voice'] as String;
        if (path != '' && mounted) {
          setState(() => fx = {...fx, 'voice': ''});
          await addAudio(path, 'Voice-over', 0);
        }
      }
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (e.code != 'permission') setState(() => fx['voice'] = '');
      show(e.code == 'permission'
          ? 'Mic ki ijazat dein, phir dobara dabayein'
          : 'Recording nahi hui');
    }
  }

  Future<void> speak() async {
    var words = '';
    final lang = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Text se awaaz'),
        content: TextField(maxLength: 300, maxLines: 3, onChanged: (v) => words = v),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, 'ur'), child: const Text('Urdu')),
          TextButton(onPressed: () => Navigator.pop(dialog, 'en'), child: const Text('English')),
        ],
      ),
    );
    if (lang == null || words.trim().isEmpty || !mounted) return;
    setState(() => busy = true);
    try {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/tts_${DateTime.now().millisecondsSinceEpoch}.wav';
      await channel.invokeMethod('speak', {'words': words, 'lang': lang, 'output': path});
      remember();
      fx['voice'] = path;
      show('Awaaz tayar hai, export mein sunai degi');
    } on PlatformException catch (e) {
      show(e.code == 'language'
          ? 'Ye zaban phone mein nahi. Settings mein Text-to-speech voice install karein'
          : 'Awaaz nahi ban saki');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void enhance() {
    remember();
    setState(() {
      fx['contrast'] = 0.1;
      fx['saturation'] = 15.0;
      fx['bright'] = 0.02;
    });
  }

  final tune = SideAudio();
  final voiceTrack = SideAudio();
  final effectTrack = SideAudio();
  final layerAudio = List.generate(6, (_) => SideAudio());

  List<Map<String, dynamic>> items(String key) => [
        for (final l in (fx[key] as List? ?? [])) Map<String, dynamic>.from(l as Map)
      ];

  /// Export wali video ki lambai (ms).
  double get outputMs {
    final speed = (fx['speed'] as num).toDouble();
    var total = (range.end - range.start) / speed;
    for (final c in joins) {
      final still = c['freeze'] as int? ?? 0;
      final end = c['end'] as int;
      total += still > 0
          ? still
          : ((end > 0 ? end : c['len'] as int? ?? 0) - (c['start'] as int)) / (speed * (c['rate'] as num? ?? 1));
    }
    return max(total, 1.0);
  }

  void playLayers(int at, bool playing) {
    final list = items('audios');
    for (var i = 0; i < layerAudio.length; i++) {
      final l = i < list.length ? list[i] : null;
      final from = (l?['at'] as num? ?? 0).toInt();
      final len = (l?['len'] as num? ?? 0).toInt();
      layerAudio[i].sync(l?['path'] as String?, playing && at >= from && at < from + len,
          (l?['in'] as num? ?? 0).toInt() + max(at - from, 0),
          l == null
              ? 1
              : layerVolume(l, max(at - from, 0), range.start + at * (fx['speed'] as num)),
          false);
    }
  }

  int playheadMs() => max(0,
      ((player!.value.position.inMilliseconds - range.start) / (fx['speed'] as num)).round());

  Future<void> addAudio(String path, String name, [int? at]) async {
    if (items('audios').length >= layerAudio.length) {
      show('Zyada se zyada ${layerAudio.length} audio layers');
      return;
    }
    final start = at ?? playheadMs();
    final probe = VideoPlayerController.file(File(path));
    var len = 0;
    try {
      await probe.initialize();
      len = probe.value.duration.inMilliseconds;
    } catch (_) {
    } finally {
      await probe.dispose();
    }
    if (!mounted) return;
    if (len <= 0) {
      show('Is file ki awaaz nahi khuli');
      return;
    }
    remember();
    setState(() => fx = {
          ...fx,
          'audios': [
            ...items('audios'),
            {'path': path, 'name': name, 'at': start, 'len': len, 'full': len, 'in': 0, 'vol': 1.0, 'fin': 0.0, 'fout': 0.0}
          ]
        });
  }

  Future<void> addGalleryAudio() async {
    final file = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (file != null && mounted) await addAudio(file.path, 'Video ki awaaz');
  }

  Future<void> addVideoLayer() async {
    final file = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    final probe = VideoPlayerController.file(File(file.path));
    var len = 0;
    try {
      await probe.initialize();
      len = probe.value.duration.inMilliseconds;
    } catch (_) {
    } finally {
      await probe.dispose();
    }
    if (!mounted) return;
    if (len <= 0) {
      show('Ye video nahi khuli');
      return;
    }
    remember();
    const corners = ['tl', 'bl'];
    final list = items('videos');
    setState(() => fx = {
          ...fx,
          'videos': [
            ...list,
            {'path': file.path, 'corner': corners[list.length % 2], 'at': playheadMs(), 'len': len, 'full': len, 'in': 0, 'vol': 1.0, 'fin': 0.0, 'fout': 0.0}
          ]
        });
  }

  /// Audio ya video layer ki awaaz aur fade.
  Future<void> editSound(String key, int i) async {
    final l = items(key)[i];
    var vol = (l['vol'] as num? ?? 1).toDouble();
    var fin = (l['fin'] as num? ?? 0).toDouble();
    var fout = (l['fout'] as num? ?? 0).toDouble();
    final ok = await showDialog<bool>(
        context: context,
        builder: (dialog) => StatefulBuilder(
            builder: (context, update) => AlertDialog(
                  title: const Text('Layer ki awaaz'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('Volume ${(vol * 100).round()}%'),
                    Slider(value: vol, onChanged: (v) => update(() => vol = v)),
                    Text('Fade in ${fin.toStringAsFixed(1)}s'),
                    Slider(value: fin, max: 5, onChanged: (v) => update(() => fin = v)),
                    Text('Fade out ${fout.toStringAsFixed(1)}s'),
                    Slider(value: fout, max: 5, onChanged: (v) => update(() => fout = v)),
                    const Text('Trim: timeline par patti ke kinare kheenchein'),
                  ]),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('OK')),
                  ],
                )));
    if (ok != true || !mounted) return;
    remember();
    final list = items(key);
    list[i] = {...list[i], 'vol': vol, 'fin': fin, 'fout': fout};
    setState(() => fx = {...fx, key: list});
  }

  void addSticker(String emoji) {
    remember();
    setState(() => setLayers([
          ...layers,
          {'text': emoji, 'sticker': true, 'color': 0xFFFFFFFF, 'size': 96.0, 'x': 0.0, 'y': 0.0, 'from': 0.0, 'to': 1.0}
        ]));
  }

  void removeItem(String key, int i) {
    remember();
    setState(() => fx = {...fx, key: items(key)..removeAt(i)});
  }

  /// Jori hui clip ka preview (scrub karte waqt).
  VideoPlayerController? peek;
  String? peekPath;
  int? peekIndex;
  (int, int)? peekWant;
  bool peekLoading = false;

  Future<void> scrub(double? past) async {
    if (past == null || joins.isEmpty) {
      peekWant = null;
      if (peekIndex != null) setState(() => peekIndex = null);
      return;
    }
    var left = past;
    for (var i = 0; i < joins.length; i++) {
      final c = joins[i];
      final start = c['start'] as int;
      final end = c['end'] as int == 0 ? c['len'] as int? ?? 0 : c['end'] as int;
      final still = c['freeze'] as int? ?? 0;
      final length = still > 0 ? still : (end > start ? end - start : 3000);
      if (left <= length || i == joins.length - 1) {
        peekWant = (i, start + (still > 0 ? 0 : min(left.round(), length)));
        break;
      }
      left -= length;
    }
    if (peekLoading) return; // chalta hua loop nayi jagah khud utha lega
    peekLoading = true;
    try {
      while (mounted && peekWant != null) {
        final want = peekWant!;
        if (want.$1 >= joins.length) break;
        final path = joins[want.$1]['path'] as String;
        if (path != peekPath) {
          final old = peek;
          setState(() {
            peek = null;
            peekPath = null;
            peekIndex = null;
          });
          await old?.dispose();
          final next = VideoPlayerController.file(File(path),
              videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
          try {
            await next.initialize();
            await next.setVolume(0);
          } catch (_) {
            await next.dispose();
            break;
          }
          if (!mounted) {
            await next.dispose();
            break;
          }
          peek = next;
          peekPath = path;
        }
        await peek!.seekTo(Duration(milliseconds: want.$2));
        if (!mounted || peekWant == null) break;
        setState(() => peekIndex = want.$1);
        if (peekWant == want) break;
      }
    } finally {
      peekLoading = false;
    }
  }

  Widget mainPreview(VideoPlayerController p) {
    final i = peekIndex, other = peek;
    if (i == null || other == null || i >= joins.length) {
      return frame(p, count: joins.length + 1);
    }
    final c = joins[i];
    final end = c['end'] as int == 0 ? other.value.duration.inMilliseconds : c['end'] as int;
    return KeyedSubtree(
        key: ValueKey(peekPath),
        child: frame(other,
            index: i + 1,
            count: joins.length + 1,
            clip: RangeValues((c['start'] as int).toDouble(), max(end, c['start'] as int).toDouble())));
  }

  Future<void> showKeyframes() async {
    await player!.pause();
    if (!mounted) return;
    // (naam, properties, kis list mein, number)
    final targets = [
      ('Video', videoProps, 'fx', 0),
      if (overlayText.isNotEmpty) (overlayText, layerProps, 'first', 0),
      for (final (i, l) in layers.indexed) (l['text'] as String, layerProps, 'texts', i),
      for (final (i, a) in items('audios').indexed) ('♪ ${a['name']}', audioProps, 'audios', i),
      for (var i = 0; i < items('videos').length; i++) ('Video layer ${i + 1}', clipProps, 'videos', i),
    ];
    await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        barrierColor: Colors.transparent,
        builder: (_) => KeyframeSheet(
            player: player!,
            range: range,
            names: [for (final t in targets) t.$1],
            props: [for (final t in targets) t.$2],
            onStart: remember,
            base: (n, prop, fallback) {
              final (_, _, key, i) = targets[n];
              if (key == 'first' && prop == 'x') return (fx['textX'] as num).toDouble();
              if (key == 'first' && prop == 'y') return textPos;
              if (key == 'texts' && (prop == 'x' || prop == 'y')) {
                return (layers[i][prop] as num).toDouble();
              }
              if (key == 'videos' && prop == 'x') return items(key)[i]['corner'] == 'tl' || items(key)[i]['corner'] == 'bl' ? -0.6 : 0.6;
              if (key == 'videos' && prop == 'y') return (items(key)[i]['corner'] as String).startsWith('t') ? 0.6 : -0.6;
              return fallback;
            },
            read: (n) {
              final (_, _, key, i) = targets[n];
              if (key == 'fx') return fx['keys'] as Map?;
              if (key == 'first') return fx['textKeys'] as Map?;
              return items(key)[i]['keys'] as Map?;
            },
            write: (n, keys) {
              final (_, _, key, i) = targets[n];
              if (key == 'fx' || key == 'first') {
                setState(() => fx = {...fx, key == 'fx' ? 'keys' : 'textKeys': keys});
              } else {
                final list = items(key);
                list[i] = {...list[i], 'keys': keys};
                setState(() => fx = {...fx, key: list});
              }
            }));
  }

  List<Map<String, dynamic>> timedItems(String key) =>
      [for (final l in items(key)) {...l, 'keys': outKeys(l['keys'] as Map?)}];

  /// Keyframes ka waqt export wali video ke hisaab se.
  Map<String, dynamic> outKeys(Map? keys) => {
        for (final e in (keys ?? {}).entries)
          e.key as String: [
            for (final k in e.value as List)
              [(((k as List)[0] as num) - range.start) / (fx['speed'] as num), k[1]]
          ]
      };

  /// Captions timeline par: main video aur usi video ke kaate hue hisson par.
  List<Map<String, dynamic>> captionBars() {
    final all = captions;
    final result = <Map<String, dynamic>>[];
    var offset = 0.0;
    void add(num from, num to) {
      for (final c in all) {
        final s = max((c['s'] as num).toDouble(), from.toDouble());
        final e = min((c['e'] as num).toDouble(), to.toDouble());
        if (e > s) {
          result.add({'from': offset + s - from, 'to': offset + e - from, 't': c['t']});
        }
      }
    }

    add(range.start, range.end);
    offset = range.end - range.start;
    for (final c in joins) {
      final start = c['start'] as int;
      final end = c['end'] as int == 0 ? c['len'] as int? ?? 0 : c['end'] as int;
      final still = c['freeze'] as int? ?? 0;
      if (still == 0 && c['path'] == source) add(start, end);
      offset += still > 0 ? still : (end > start ? end - start : 3000);
    }
    return result;
  }

  List<num> keyMarks() {
    final maps = [
      fx['keys'],
      fx['textKeys'],
      for (final key in ['texts', 'audios', 'videos'])
        for (final l in items(key)) l['keys'],
    ];
    final times = <int>{
      for (final keys in maps.whereType<Map>())
        for (final list in keys.values)
          for (final k in list as List) (((k as List)[0] as num) - range.start).round()
    };
    return [for (final ms in times) if (ms >= 0) ms];
  }

  List<Map<String, dynamic>> extraTracks() {
    final total = outputMs;
    Map<String, dynamic> track(String key, int i, String label, Map l) {
      final at = l['at'] as num? ?? 0, len = l['len'] as num? ?? total;
      return {
        'key': key, 'i': i, 'label': label,
        'from': (at / total).clamp(0.0, 1.0),
        'to': ((at + len) / total).clamp(0.0, 1.0),
      };
    }

    return [
      for (final (i, a) in items('audios').indexed) track('audios', i, '♪ ${a['name']}', a),
      for (final (i, l) in items('videos').indexed) track('videos', i, 'Video layer ${i + 1}', l),
    ];
  }

  /// Beech se khiskayein to waqt badalta hai, kinare se trim hota hai.
  void moveTrack(Map<String, dynamic> track, RangeValues next) {
    final key = track['key'] as String;
    final i = track['i'] as int;
    final list = items(key);
    final from = (track['from'] as num).toDouble(), to = (track['to'] as num).toDouble();
    final total = outputMs;
    var at = (list[i]['at'] as num? ?? 0).toDouble();
    var len = (list[i]['len'] as num? ?? total).toDouble();
    var start = (list[i]['in'] as num? ?? 0).toDouble();
    final full = (list[i]['full'] as num? ?? len).toDouble();
    final a = (next.start - from) * total, b = (next.end - to) * total;
    final left = next.start != from, right = next.end != to;
    if (left && right) {
      at = (at + a).clamp(0.0, max(0.0, total - 100));
    } else if (left) {
      final d = a.clamp(-min(start, at), max(0.0, len - 200));
      at += d;
      start += d;
      len -= d;
    } else if (right) {
      len = (len + b).clamp(min(200.0, full - start), full - start);
    }
    list[i] = {...list[i], 'at': at.round(), 'len': len.round(), 'in': start.round()};
    setState(() => fx = {...fx, key: list});
  }

  Future<List<Map<String, dynamic>>> keepItems(String key) async => [
        for (final l in items(key)) {...l, 'path': await keep(l['path'] as String)}
      ];

  void syncMusic() {
    final video = player;
    if (!mounted || video == null) return;
    final at = (video.value.position.inMilliseconds - range.start.round()).clamp(0, 1 << 31);
    final playing = video.value.isPlaying;
    tune.sync(musicPath, playing, (fx['musicStart'] as num).round() * 1000 + at, musicVolume, true);
    final voice = fx['voice'] as String;
    // recording ke dauran purani voice na bajayein
    voiceTrack.sync(voice == '' || recording ? null : voice, playing, at, 1, false);
    final effect = fx['sfx'] as String;
    effectTrack.sync(effect == '' ? null : effect, playing, at ~/ (fx['speed'] as num), 1, false);
    playLayers(at ~/ (fx['speed'] as num), playing);
  }

  /// Temp files mit sakti hain, is liye app ke folder mein copy rakhein.
  Future<String> keep(String path) async {
    final dir = await getApplicationDocumentsDirectory();
    if (path.startsWith(dir.path) || !File(path).existsSync()) return path;
    final name = path.split('/').last;
    final copy = File('${dir.path}/$name');
    if (copy.existsSync() && copy.lengthSync() == File(path).lengthSync()) {
      return copy.path;
    }
    return (await File(path).copy(copy.path)).path;
  }

  /// Jahan video ruki hai wahan 2 second ka freeze.
  void freeze() {
    final at = player!.value.position.inMilliseconds.toDouble();
    if (at < range.start + 500 || at > range.end - 500) {
      show('Video ko chala kar beech mein rokein, phir Freeze dabayein');
      return;
    }
    remember();
    setState(() {
      joins.insertAll(0, [
        {'path': source, 'start': at.round(), 'end': at.round(), 'len': 0, 'freeze': 2000},
        {'path': source, 'start': at.round(), 'end': range.end.round(), 'len': player!.value.duration.inMilliseconds},
      ]);
      range = RangeValues(range.start, at);
      textSpan = const RangeValues(0, 1);
      resetTexts();
    });
  }

  /// Output video mein har clip kahan khatam hota hai (ms).
  List<int> cuts() {
    final speed = (fx['speed'] as num).toDouble();
    var at = (range.end - range.start) / speed;
    final result = <int>[];
    for (final c in joins) {
      result.add(at.round());
      final still = c['freeze'] as int? ?? 0;
      final end = c['end'] as int;
      at += (still > 0 ? still : (end > 0 ? end : c['len'] as int? ?? 0) - (c['start'] as int)) / (speed * (c['rate'] as num? ?? 1));
    }
    return result;
  }

  Future<void> addSfx(String name) async {
    if (name == '') {
      remember();
      setState(() {
        fx['sfx'] = '';
        fx['sfxList'] = [];
      });
      return;
    }
    final at = playheadMs();
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/sfx_${DateTime.now().millisecondsSinceEpoch}.wav';
    await writeSfx(path, [[name, 0]], 1500);
    if (mounted) await addAudio(path, name, at);
  }

  Future<void> autoCut() async {
    final from = range.start.round(), to = range.end.round();
    setState(() => busy = true);
    try {
      final parts = await channel.invokeListMethod<List<Object?>>(
          'voiced', {'input': source, 'from': from, 'to': to});
      if (!mounted) return;
      if (parts == null || parts.isEmpty) {
        show('Koi awaaz nahi mili');
        return;
      }
      var kept = 0;
      for (final p in parts) {
        kept += (p[1] as int) - (p[0] as int);
      }
      if (to - from - kept < 500) {
        show('Koi lambi khamoshi nahi mili');
        return;
      }
      remember();
      setState(() {
        range = RangeValues((parts[0][0] as int).toDouble(), (parts[0][1] as int).toDouble());
        joins.insertAll(0, [
          for (final p in parts.skip(1))
            {'path': source, 'start': p[0] as int, 'end': p[1] as int, 'len': player!.value.duration.inMilliseconds}
        ]);
        textSpan = const RangeValues(0, 1);
      resetTexts();
      });
      show('${((to - from - kept) / 1000).toStringAsFixed(1)}s khamoshi kaat di. Undo se wapas la sakte hain');
    } on PlatformException {
      show('Is video ki awaaz check nahi ho saki');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void useTemplate(Template t) {
    remember();
    setState(() {
      textColor = t.color;
      textSize = t.size;
      textPos = t.pos;
      fx = {...fx, ...plainStyle, ...t.fx};
      if (overlayText.isEmpty) overlayText = 'Apna text likhein';
    });
    show('${t.name} lag gaya. "Text" se apna text likhein');
  }

  /// Khali list ka matlab: user khud har hisse ki speed chune.
  Future<void> speedCurve(List<double> rates) async {
    if (rates.isEmpty) {
      final chosen = [1.0, 1.0, 1.0, 1.0];
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (_, update) => AlertDialog(
            title: const Text('Speed curve'),
            scrollable: true,
            content: Column(children: [
              const Text('Hissa 1: 1x'),
              for (var i = 0; i < 4; i++) ...[
                Text('Hissa ${i + 2}: ${chosen[i]}x'),
                Slider(
                    value: chosen[i],
                    min: 0.25,
                    max: 4,
                    divisions: 15,
                    onChanged: (v) => update(() => chosen[i] = v)),
              ],
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Lagayein')),
            ],
          ),
        ),
      );
      if (ok != true || !mounted) return;
      rates = chosen;
    }
    final count = rates.length + 1;
    final part = (range.end - range.start) / count;
    if (part < 500) {
      show('Video bohot chhoti hai');
      return;
    }
    remember();
    setState(() {
      joins.insertAll(0, [
        for (var i = 1; i < count; i++)
          {
            'path': source,
            'start': (range.start + part * i).round(),
            'end': (range.start + part * (i + 1)).round(),
            'len': player!.value.duration.inMilliseconds,
            'rate': rates[i - 1],
          }
      ]);
      range = RangeValues(range.start, range.start + part);
      textSpan = const RangeValues(0, 1);
      resetTexts();
    });
  }

  /// 10 tasveerein fi second, ulti tarteeb mein, video ke aakhir mein. Awaaz nahi.
  void reverse() {
    if (range.end - range.start > 5000) {
      show('Reverse ke liye pehle video 5 second ya kam trim karein');
      return;
    }
    remember();
    setState(() {
      for (var at = range.end.round() - 100; at >= range.start; at -= 100) {
        joins.add({'path': source, 'start': at, 'end': at, 'len': 0, 'freeze': 100});
      }
    });
    show('Reverse aakhir mein lag gaya. Export karke dekhein');
  }

  Future<void> pip() async {
    if (fx['pip'] != '') {
      remember();
      setState(() => fx['pip'] = '');
      return;
    }
    final file = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    remember();
    setState(() => fx['pip'] = file.path);
    show('Chhoti video export mein nazar aayegi');
  }

  Future<void> greenImage() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1920, maxHeight: 1920);
    if (file == null || !mounted) return;
    remember();
    setState(() {
      fx['chromaImage'] = file.path;
      fx['chroma'] = 'image';
      fx['chromaTrack'] = false;
    });
    show('Hare parde ki jagah ye tasveer export mein aayegi');
  }

  Future<void> fullPreview() async {
    await player!.pause();
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => FullPreview(
            sound: (at, playing) {
              tune.sync(musicPath, playing, (fx['musicStart'] as num).round() * 1000 + at, musicVolume, true);
              final voice = fx['voice'] as String;
              voiceTrack.sync(voice == '' ? null : voice, playing, at, 1, false);
              final effect = fx['sfx'] as String;
              effectTrack.sync(effect == '' ? null : effect, playing, at, 1, false);
              playLayers(at, playing);
            },
            frame: (p, i, count, clip) => frame(p, index: i, count: count, clip: clip),
            clips: [
              {'path': source!, 'start': range.start.round(), 'end': range.end.round()},
              ...joins.where((c) => (c['freeze'] ?? 0) == 0),
            ], speed: (fx['speed'] as num).toDouble(), volume: videoVolume)));
    // wapas aane par saari awaaz rokein
    syncMusic();
  }

  Future<void> addLogo() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    remember();
    setState(() => logo = file.path);
  }

  @override
  void initState() {
    super.initState();
    initDraft();
    channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') progress.value = call.arguments as int;
    });
  }

  Future<void> options() async {
    remember();
    await showOptions(context, fx);
    if (!mounted) return;
    await player!.setPlaybackSpeed((fx['speed'] as num).toDouble());
    setState(() {});
  }

  List<int> outputSize() {
    var ratio = (fx['ratio'] as num).toDouble();
    var side = fx['quality'] as int;
    if (ratio == 0 && side == 0) return [0, 0];
    final size = player!.value.size;
    if (ratio == 0) {
      ratio = size.width / size.height;
      if (fx['rotate'] % 180 != 0) ratio = 1 / ratio;
    }
    if (side == 0) side = 1080;
    final long = (side * (ratio > 1 ? ratio : 1 / ratio) / 2).round() * 2;
    return ratio > 1 ? [long, side] : [side, long];
  }

  /// Text 2, 3... har layer apna text, rang, size, jagah aur waqt rakhti hai.
  List<Map<String, dynamic>> get layers => [
        for (final l in (fx['texts'] as List? ?? [])) Map<String, dynamic>.from(l as Map)
      ];

  /// Nayi list banti hai taake Undo purani list wapas la sake.
  void setLayers(List<Map<String, dynamic>> next) => fx = {...fx, 'texts': next};

  void changeLayer(int i, Map<String, dynamic> values) {
    final next = layers;
    next[i] = {...next[i], ...values};
    setState(() => setLayers(next));
  }

  void resetTexts() =>
      setLayers([for (final l in layers) {...l, 'from': 0.0, 'to': 1.0}]);

  void removeLayer(int i) {
    remember();
    setState(() => setLayers(layers..removeAt(i)));
  }

  List<Map<String, dynamic>> get captions => [
        for (final c in (fx['captions'] as List? ?? [])) Map<String, dynamic>.from(c as Map)
      ];

  Future<void> autoCaptions() async {
    final language = await showDialog<String>(
        context: context,
        builder: (dialog) => SimpleDialog(title: const Text('Video ki zaban'), children: [
              for (final l in const {'Urdu': 'ur', 'Hindi': 'hi', 'English': 'en', 'Khud pehchanein': 'auto'}.entries)
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(dialog, l.value), child: Text(l.key)),
            ]));
    if (language == null || !mounted) return;
    final path = source!;
    player!.pause();
    setState(() => busy = true);
    show('Captions ban rahe hain, thora intezar karein');
    try {
      videoId ??= await Api.upload(path);
      final found = await Api.captions(videoId!, language);
      if (!mounted || source != path) return;
      if (found.isEmpty) {
        show('Koi bol sunai nahi diya');
      } else {
        remember();
        setState(() => fx = {...fx, 'captions': found});
        show('${found.length} captions ban gaye');
      }
    } catch (e) {
      if (mounted) show('Captions nahi bane: ${friendly(e)}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> editCaptions() async {
    final next = captions;
    final ok = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: const Text('Captions (khali chhorein to hat jayega)'),
              scrollable: true,
              content: Column(children: [
                for (final c in next)
                  TextFormField(
                      initialValue: c['t'] as String,
                      decoration: InputDecoration(labelText: time((c['s'] as num).toDouble())),
                      onChanged: (v) => c['t'] = v),
              ]),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
                TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('OK')),
              ],
            ));
    if (ok != true || !mounted) return;
    remember();
    setState(() => fx = {
          ...fx,
          'captions': [for (final c in next) if ((c['t'] as String).trim().isNotEmpty) c]
        });
  }

  /// Captions video ke asal waqt par hain; yahan export wali video ka waqt banta hai.
  List<Map<String, dynamic>> captionTimes() {
    final speed = (fx['speed'] as num).toDouble();
    final all = captions;
    final result = <Map<String, dynamic>>[];
    var offset = 0.0;
    void add(num from, num to, double rate, bool mine) {
      if (mine) {
        for (final c in all) {
          final s = max((c['s'] as num).toDouble(), from.toDouble());
          final e = min((c['e'] as num).toDouble(), to.toDouble());
          if (e > s) {
            result.add({
              's': (offset + (s - from) / rate).round(),
              'e': (offset + (e - from) / rate).round(),
              't': c['t'],
              'w': [for (final w in wordStarts(c)) max(0, (offset + (w - from) / rate).round())]
            });
          }
        }
      }
      offset += (to - from) / rate;
    }

    add(range.start, range.end, speed, true);
    for (final c in joins) {
      final still = c['freeze'] as int? ?? 0;
      if (still > 0) {
        offset += still;
        continue;
      }
      final end = c['end'] as int;
      add(c['start'] as int, end > 0 ? end : c['len'] as int? ?? 0,
          speed * (c['rate'] as num? ?? 1), c['path'] == source);
    }
    return result;
  }

  /// layer: null = pehla text, -1 = naya, warna us number wali layer.
  Future<void> editText([int? layer]) async {
    final old = layer != null && layer >= 0 ? layers[layer] : null;
    var value = layer == null ? overlayText : old?['text'] as String? ?? '';
    var color = layer == null ? textColor : old?['color'] as int? ?? 0xFFFFFFFF;
    var size = layer == null ? textSize : (old?['size'] as num? ?? 48).toDouble();
    var pos = layer == null ? textPos : (old?['y'] as num? ?? 0.0).toDouble();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Video par text'),
          scrollable: true,
          content: Column(children: [
            TextFormField(
                initialValue: value,
                maxLength: 80,
                maxLines: 2,
                onChanged: (v) => value = v),
            Wrap(spacing: 8, children: [
              for (final c in const [0xFFFFFFFF, 0xFFFFD54F, 0xFFFF5252, 0xFF69F0AE, 0xFF40C4FF])
                IconButton(
                    onPressed: () => update(() => color = c),
                    icon: Icon(color == c ? Icons.check_circle : Icons.circle, color: Color(c))),
            ]),
            const Text('Size'),
            Slider(value: size, min: 24, max: 96, onChanged: (v) => update(() => size = v)),
            Wrap(spacing: 8, children: [
              for (final p in const {'Upar': 0.7, 'Darmiyan': 0.0, 'Neeche': -0.7}.entries)
                ChoiceChip(
                    label: Text(p.key),
                    selected: pos == p.value,
                    onSelected: (_) => update(() => pos = p.value)),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('OK')),
          ],
        ),
      ),
    );
    if (ok == true && mounted && layer != null) {
      if (value.trim().isEmpty) {
        if (layer >= 0) removeLayer(layer);
        return;
      }
      remember();
      final item = <String, dynamic>{'x': 0.0, 'from': 0.0, 'to': 1.0, ...?old,
          'text': value.trim(), 'color': color, 'size': size, 'y': pos};
      final next = layers;
      if (layer < 0) {
        next.add(item);
      } else {
        next[layer] = item;
      }
      setState(() => setLayers(next));
      return;
    }
    if (ok == true && mounted) {
      remember();
      setState(() {
        overlayText = value.trim();
        textColor = color;
        textSize = size;
        textPos = pos;
      });
    }
  }

  Future<void> openProjects() async {
    final project = await Navigator.of(context)
        .push<Map>(MaterialPageRoute(builder: (_) => const Projects()));
    if (!mounted) return;
    if (Api.token == null) return toLogin();
    if (project != null) await load(project);
  }

  Timer? autoSave;
  File? draft;
  bool saving = false;

  Future<void> initDraft() async {
    final dir = await getApplicationDocumentsDirectory();
    if (!mounted) return;
    setState(() => draft = File('${dir.path}/draft.json'));
    autoSave = Timer.periodic(const Duration(seconds: 10), (_) => writeDraft());
  }

  Future<void> writeDraft() async {
    if (saving || busy || recording || player == null || draft == null) return;
    saving = true;
    try {
      final data = {
        'local': await keep(source!),
        'video_id': videoId,
        'trim': [range.start.round(), range.end.round()],
        'text': overlayText,
        'music_id': musicId,
        'text_color': textColor,
        'text_size': textSize,
        'text_pos': textPos,
        'video_volume': videoVolume,
        'music_volume': musicVolume,
        'text_span': [textSpan.start, textSpan.end],
        'clips': [
          for (final c in joins)
            {...c, 'path': c['path'] == source ? '' : await keep(c['path'] as String)}
        ],
        'logo_path': logo == null ? null : await keep(logo!),
        'fx': {
          ...fx,
          'audios': await keepItems('audios'),
          'videos': await keepItems('videos'),
          'voice': fx['voice'] == '' ? '' : await keep(fx['voice'] as String),
          'sfx': fx['sfx'] == '' ? '' : await keep(fx['sfx'] as String),
          'pip': fx['pip'] == '' ? '' : await keep(fx['pip'] as String),
          'chromaImage': fx['chromaImage'] == '' ? '' : await keep(fx['chromaImage'] as String),
        },
      };
      final temp = File('${draft!.path}.tmp');
      await temp.writeAsString(jsonEncode({'id': projectId, 'edit_data': data}));
      await temp.rename(draft!.path);
    } catch (_) {
      // agli baar dobara koshish hogi
    } finally {
      saving = false;
    }
  }

  Future<void> openDraft() async {
    try {
      await load(jsonDecode(await draft!.readAsString()) as Map);
    } catch (_) {
      show('Draft nahi khul saka');
    }
  }

  Future<void> load(Map project) async {
    setState(() => busy = true);
    try {
      final data = project['edit_data'] as Map;
      final id = data['video_id'] as int?;
      final dir = await getTemporaryDirectory();
      final local = data['local'] as String?;
      final path = local ?? '${dir.path}/video_$id.mp4';
      if (local == null) await Api.downloadVideo(id!, path);
      await open(path);
      int? music = data['music_id'] as int?;
      String? track;
      if (music != null) {
        try {
          track = '${dir.path}/music_$music';
          await Api.downloadMusic(music, track);
        } catch (_) {
          music = null;
          track = null;
          show('Is project ki music nahi mili');
        }
      }
      if (!mounted) return;
      final trim = data['trim'] as List;
      final max = player!.value.duration.inMilliseconds.toDouble();
      setState(() {
        videoId = id;
        projectId = project['id'] as int?;
        title = project['title'] as String?;
        range = RangeValues((trim[0] as num).toDouble().clamp(0, max),
            (trim[1] as num).toDouble().clamp(0, max));
        overlayText = data['text'] as String? ?? '';
        textColor = data['text_color'] as int? ?? 0xFFFFFFFF;
        textSize = (data['text_size'] as num? ?? 48).toDouble();
        textPos = (data['text_pos'] as num? ?? -0.7).toDouble();
        videoVolume = (data['video_volume'] as num? ?? 1).toDouble();
        musicVolume = (data['music_volume'] as num? ?? 1).toDouble();
        musicId = music;
        musicPath = track;
        musicTitle = music == null ? null : 'Music';
        joins = [
          for (final c in (data['clips'] as List? ?? []))
            if (c['path'] == '' || File(c['path'] as String).existsSync())
              {
                'path': c['path'] == '' ? path : c['path'] as String,
                'start': c['start'] as int,
                'end': c['end'] as int,
                'len': c['len'] as int? ?? 0,
                'freeze': c['freeze'] as int? ?? 0,
                'rate': (c['rate'] as num? ?? 1).toDouble(),
              }
        ];
        final saved = data['logo_path'] as String?;
        logo = saved != null && File(saved).existsSync() ? saved : null;
        if (fx['voice'] != '' && !File(fx['voice'] as String).existsSync()) {
          fx['voice'] = '';
        }
        if (fx['sfx'] != '' && !File(fx['sfx'] as String).existsSync()) {
          fx['sfx'] = '';
        }
        if (fx['pip'] != '' && !File(fx['pip'] as String).existsSync()) {
          fx['pip'] = '';
        }
        if (fx['chromaImage'] != '' && !File(fx['chromaImage'] as String).existsSync()) {
          fx['chromaImage'] = '';
        }
        final span = data['text_span'] as List? ?? [0, 1];
        textSpan = RangeValues((span[0] as num).toDouble(), (span[1] as num).toDouble());
        fx = {...defaultFx(), ...?(data['fx'] as Map?)?.cast<String, dynamic>()};
        for (final key in ['audios', 'videos']) {
          fx[key] = items(key).where((l) => File(l['path'] as String).existsSync()).toList();
        }
        // purane projects mein transition true/false tha
        if (fx['transition'] is bool) {
          fx['transition'] = fx['transition'] == true ? 'black' : 'none';
        }
        for (final k in ['ratio', 'speed', 'bright', 'crop', 'contrast', 'saturation', 'textX', 'stickerX', 'stickerY', 'stickerSize', 'musicStart', 'pitch', 'cropX', 'cropY', 'stickerTurn', 'stickerFrom', 'stickerTo', 'zoomFrom', 'zoomTo', 'panFromX', 'panFromY', 'panToX', 'panToY']) {
          fx[k] = (fx[k] as num).toDouble();
        }
      });
      await player!.setVolume(videoVolume);
      await player!.setPlaybackSpeed(fx['speed'] as double);
    } catch (e) {
      if (mounted) show('Project nahi khula: ${friendly(e)}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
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
      if (mounted) show('Music nahi mili: ${friendly(e)}');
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
    final name = await askTitle();
    if (name == null || !mounted) return;
    setState(() => busy = true);
    var message = 'Project save ho gaya';
    try {
      videoId ??= await Api.upload(source!);
      title = name.isEmpty ? 'Video $videoId' : name;
      projectId = await Api.saveProject(projectId, title!, {
        'video_id': videoId,
        'trim': [range.start.round(), range.end.round()],
        'text': overlayText,
        'music_id': musicId,
        'text_color': textColor,
        'text_size': textSize,
        'text_pos': textPos,
        'video_volume': videoVolume,
        'music_volume': musicVolume,
        'clips': [
          for (final c in joins)
            {...c, 'path': c['path'] == source ? '' : await keep(c['path'] as String)}
        ],
        'logo_path': logo == null ? null : await keep(logo!),
        'fx': {
          ...fx,
          'audios': await keepItems('audios'),
          'videos': await keepItems('videos'),
          'voice': fx['voice'] == '' ? '' : await keep(fx['voice'] as String),
          'sfx': fx['sfx'] == '' ? '' : await keep(fx['sfx'] as String),
          'pip': fx['pip'] == '' ? '' : await keep(fx['pip'] as String),
          'chromaImage': fx['chromaImage'] == '' ? '' : await keep(fx['chromaImage'] as String),
        },
        'text_span': [textSpan.start, textSpan.end],
      });
    } catch (e) {
      message = 'Server par save nahi hua: ${friendly(e)}';
    }
    if (!mounted) return;
    setState(() => busy = false);
    show(message);
    if (Api.token == null) toLogin();
  }

  Future<void> logout() async {
    if (!await confirm('Logout karein?')) return;
    await Api.logout();
    if (mounted) toLogin();
  }

  Future<void> choosePictures() async {
    player?.pause();
    final picked = await Navigator.push<int>(context, MaterialPageRoute(builder: (_) => const TemplateGallery()));
    if (picked == null || !mounted) return;
    if (picked == -2) return videoTemplate();
    await fromPictures(picked < 0 ? null : photoTemplates[picked]);
  }

  Future<ui.Image> decode(Uint8List bytes) async =>
      (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;

  /// Template se pehle shartein. Ek dafa qabool karne par dobara nahi poochta.
  Future<bool> acceptTerms() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('terms_ok') == true) return true;
    if (!mounted) return false;
    final ok = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) => AlertDialog(
                title: const Text('Istemal ki shartein'),
                content: const SingleChildScrollView(
                    child: Text('1. Sirf apni picture, ya us shakhs ki picture lagayein jis ne ijazat di ho.\n\n'
                        '2. Fahash, tauheen-amaiz, dhamki wali ya gair qanooni picture mana hai.\n\n'
                        '3. Kisi ko badnaam karne ya dhoka dene ke liye video na banayein.\n\n'
                        '4. Khilaf warzi par aap ka account band kiya ja sakta hai.')),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Nahi')),
                  FilledButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Qabool hai')),
                ]));
    if (ok == true) await prefs.setBool('terms_ok', true);
    return ok == true;
  }

  /// Hari jagah wali video mein user ki picture fit karta hai. Picture export mein lagti hai.
  Future<void> videoTemplate() async {
    if (!await acceptTerms() || !mounted) return;
    if (player != null && !await confirm('Nayi video banayein? Abhi ki editing hat jayegi')) return;
    player?.pause();
    final video = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const VideoTemplateGallery()));
    if (video == null || !mounted) return;
    show('Ab apni picture chunein');
    final photo = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1920, maxHeight: 1920);
    if (photo == null || !mounted) return;
    setState(() => busy = true);
    try {
      // kuch frames dekh kar hari jagah dhoondte hain
      final frames = await channel.invokeListMethod<Uint8List>('thumbs', {'input': video}) ?? [];
      var left = 1.0, top = 1.0, right = 0.0, bottom = 0.0;
      for (final bytes in frames) {
        final frame = await decode(bytes);
        final data = (await frame.toByteData())!;
        var l = frame.width, t = frame.height, r = 0, b = 0, count = 0;
        for (var y = 0; y < frame.height; y++) {
          for (var x = 0; x < frame.width; x++) {
            final at = (y * frame.width + x) * 4;
            final red = data.getUint8(at), green = data.getUint8(at + 1), blue = data.getUint8(at + 2);
            if (green > 90 && green > red * 1.4 && green > blue * 1.4) {
              count++;
              if (x < l) l = x;
              if (x + 1 > r) r = x + 1;
              if (y < t) t = y;
              if (y + 1 > b) b = y + 1;
            }
          }
        }
        if (count < frame.width * frame.height * 0.02) continue;
        if (l / frame.width < left) left = l / frame.width;
        if (t / frame.height < top) top = t / frame.height;
        if (r / frame.width > right) right = r / frame.width;
        if (b / frame.height > bottom) bottom = b / frame.height;
      }
      var manual = right <= left;
      if (!manual && mounted) {
        manual = !await confirm('Hari jagah mili. Picture usi mein lagayein? Nahi dabane par khud jagah set karein');
      }
      if (manual) {
        if (!mounted) return;
        final placed = await Navigator.push<Rect>(
            context, MaterialPageRoute(builder: (_) => FramePlacer(video, photo.path)));
        if (placed == null) return;
        left = placed.left;
        top = placed.top;
        right = placed.right;
        bottom = placed.bottom;
      }
      await open(video);
      final size = player!.value.size;
      final picture = await decode(await File(photo.path).readAsBytes());
      final ui.Image composed;
      if (manual) {
        final box = Rect.fromLTRB(left * size.width, top * size.height, right * size.width, bottom * size.height);
        // picture ko beech se kaat kar hari jagah ke size par late hain
        final fit = applyBoxFit(BoxFit.cover, Size(picture.width.toDouble(), picture.height.toDouble()), box.size);
        final from = Alignment.center.inscribe(fit.source, Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()));
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawImageRect(picture, from, box, Paint()..filterQuality = FilterQuality.high);
        composed = await recorder.endRecording().toImage(size.width.round(), size.height.round());
      } else {
        // poori picture: har frame mein hari jagah ke saath export mein bithayi jayegi
        composed = picture;
      }
      final png = (await composed.toByteData(format: ui.ImageByteFormat.png))!;
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/frame_${DateTime.now().millisecondsSinceEpoch}.png');
      await file.writeAsBytes(png.buffer.asUint8List());
      setState(() {
        fx = manual
            ? {...fx, 'framePhoto': file.path}
            : {...fx, 'chroma': 'image', 'chromaImage': file.path, 'chromaTrack': true};
      });
      show('Picture lag gayi. Export dabayein, nayi video mein nazar aayegi');
    } catch (e) {
      if (mounted) show('Video template nahi bana');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> fromPictures(PhotoTemplate? template) async {
    if (player != null && !await confirm('Nayi video banayein? Abhi ki editing hat jayegi')) return;
    final files = await ImagePicker().pickMultiImage(maxWidth: 1920, maxHeight: 1920);
    if (files.isEmpty || !mounted) return;
    if (template != null && files.length < template.count) {
      show('${template.style.name} ke liye ${template.count} pictures chunein');
      return;
    }
    final chosen = template == null ? files : files.take(template.count).toList();
    final seconds = await showDialog<int>(
        context: context,
        builder: (dialog) => SimpleDialog(title: const Text('Har picture kitni der?'), children: [
              for (final n in const [2, 3, 5])
                SimpleDialogOption(onPressed: () => Navigator.pop(dialog, n), child: Text('$n second')),
            ]));
    if (seconds == null || !mounted) return;
    player?.pause();
    var made = false;
    setState(() => busy = true);
    try {
      final dir = await getApplicationDocumentsDirectory();
      final output = '${dir.path}/slides_${DateTime.now().millisecondsSinceEpoch}.mp4';
      await channel.invokeMethod('slideshow',
          {'paths': [for (final f in chosen) f.path], 'ms': seconds * 1000, 'zoom': template != null, 'output': output});
      await open(output);
      if (template != null) {
        overlayText = template.text;
        useTemplate(template.style);
      }
      made = true;
    } catch (e) {
      if (mounted) show('Pictures se video nahi bani');
    } finally {
      progress.value = null;
      if (mounted) setState(() => busy = false);
    }
    if (made && mounted && await confirm('Video ban gayi. Ab music lagana hai?')) await chooseMusic();
  }

  Future<void> pick() async {
    if (player != null && !await confirm('Nayi video chunein? Abhi ki editing hat jayegi')) return;
    final file = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (file == null) return;
    try {
      await open(file.path);
    } catch (e) {
      if (mounted) show('Video nahi khuli');
    }
  }

  Future<void> open(String path) async {
    final next = VideoPlayerController.file(File(path),
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    next.addListener(syncMusic);
    await next.initialize();
    next.addListener(() {
      if (next.value.isPlaying &&
          next.value.position.inMilliseconds >= range.end) {
        next.pause();
      }
    });
    await scrub(null);
    await player?.dispose();
    setState(() {
      player = next;
      source = path;
      overlayText = '';
      musicId = null;
      musicPath = null;
      musicTitle = null;
      videoVolume = 1;
      musicVolume = 1;
      fx = defaultFx();
      joins = [];
      logo = null;
      textSpan = const RangeValues(0, 1);
      resetTexts();
      undos.clear();
      redos.clear();
      videoId = null;
      projectId = null;
      title = null;
      range = RangeValues(0, next.value.duration.inMilliseconds.toDouble());
    });
    loadThumbs(path);
  }

  Future<void> save() async {
    setState(() => busy = true);
    progress.value = 0;
    var message = 'Video gallery mein save ho gayi';
    String? done;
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
        'color': textColor,
        'size': textSize,
        'position': textPos,
        'videoVolume': videoVolume,
        'musicVolume': musicVolume,
        ...fx,
        'captionTimes': captionTimes(),
        'audios': [...timedItems('audios'), ...timedItems('videos')],
        'videos': timedItems('videos'),
        'textKeys': outKeys(fx['textKeys'] as Map?),
        'videoKeys': outKeys(fx['keys'] as Map?),
        'texts': [for (final l in layers) {...l, 'keys': outKeys(l['keys'] as Map?)}],
        'totalMs': outputMs.round(),
        'frameW': (outputSize()[0] > 0 ? outputSize()[0] : (fx['rotate'] % 180 == 0 ? player!.value.size.width : player!.value.size.height)).round(),
        'frameH': (outputSize()[1] > 0 ? outputSize()[1] : (fx['rotate'] % 180 == 0 ? player!.value.size.height : player!.value.size.width)).round(),
        'joins': joins,
        'cuts': fx['transition'] != 'none' ? cuts() : <int>[],
        'duration': ((range.end - range.start) / fx['speed']).round(),
        'textStart': (textSpan.start * (range.end - range.start) / fx['speed']).round(),
        'textEnd': (textSpan.end * (range.end - range.start) / fx['speed']).round(),
        'timed': textSpan.start > 0 || textSpan.end < 1,
        'logo': logo,
        'width': outputSize()[0],
        'height': outputSize()[1],
      });
      await Gal.putVideo(out);
      done = out;
    } on PlatformException catch (e) {
      message = e.code == 'cancelled' ? 'Export cancel ho gaya' : 'Export nahi ho saka';
    } catch (e) {
      message = 'Save nahi hui: ${friendly(e)}';
    }
    progress.value = null;
    if (!mounted) return;
    setState(() => busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(message),
        action: done == null
            ? null
            : SnackBarAction(
                label: 'Share',
                onPressed: () => SharePlus.instance.share(ShareParams(files: [XFile(done!)])))));
  }

  String time(double ms) => '${(ms / 1000).toStringAsFixed(1)}s';

  /// Play / pause. Ruki hui jagah se aage chalti hai.
  void play() {
    scrub(null);
    final p = player!;
    if (p.value.isPlaying) {
      p.pause();
      return;
    }
    final at = p.value.position.inMilliseconds;
    if (at < range.start || at >= range.end - 100) {
      p.seekTo(Duration(milliseconds: range.start.round()));
    }
    p.play();
  }

  Future<bool> confirm(String question) async =>
      await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(title: Text(question), actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Nahi')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Haan')),
        ]),
      ) ==
      true;

  String? title;

  Future<String?> askTitle() {
    var value = title ?? '';
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Project ka naam'),
        content: TextFormField(initialValue: value, maxLength: 120, onChanged: (v) => value = v),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialog, value.trim()), child: const Text('Save')),
        ],
      ),
    );
  }

  Widget volume(String label, double value, void Function(double) set) =>
      Row(children: [
        const SizedBox(width: 16),
        Text(label),
        Expanded(
            child: Slider(
                value: value,
                onChangeStart: (_) => remember(),
                onChanged: busy ? null : (v) => setState(() => set(v)))),
      ]);

  @override
  void dispose() {
    player?.dispose();
    autoSave?.cancel();
    tune.dispose();
    voiceTrack.dispose();
    effectTrack.dispose();
    peek?.dispose();
    for (final a in layerAudio) {
      a.dispose();
    }
    super.dispose();
  }

  bool get timed => textSpan.start > 0 || textSpan.end < 1;

  /// Preview, sab effects ke saath. Main screen aur Poora preview dono ke liye.
  Widget frame(VideoPlayerController p, {int index = 0, int count = 1, RangeValues? clip}) =>
      Preview(
                        player: p,
                        width: outputSize()[0] > 0 ? outputSize()[0].toDouble() : (fx['rotate'] % 180 == 0 ? p.value.size.width : p.value.size.height),
                        height: outputSize()[1] > 0 ? outputSize()[1].toDouble() : (fx['rotate'] % 180 == 0 ? p.value.size.height : p.value.size.width),
                        turns: (4 - (fx['rotate'] as int) ~/ 90) % 4,
                        gray: fx['gray'] as bool,
                        bright: (fx['bright'] as num).toDouble(),
                        text: index > 0 && timed ? '' : overlayText,
                        color: textColor,
                        textSize: textSize,
                        pos: textPos,
                        range: clip ?? range,
        index: index,
        count: count,
                        span: index > 0 ? const RangeValues(0, 1) : textSpan,
                        logo: logo,
                        crop: (fx['crop'] as num).toDouble(),
                        cropAt: Alignment((fx['cropX'] as num).toDouble(), -(fx['cropY'] as num).toDouble()),
                        fx: fx,
                        showCaptions: index == 0 || joins[index - 1]['path'] == source,
                        outMs: outputMs,
                        onDragStart: remember,
                        onLayer: (i, x, y) => changeLayer(i, {'x': x, 'y': y}),
                        onDrag: (isText, x, y) => setState(() {
                              if (isText) {
                                fx['textX'] = x;
                                textPos = y;
                              } else {
                                fx['stickerX'] = x;
                                fx['stickerY'] = y;
                              }
                            }));

  /// Chune hue tab ke tools.
  bool toolsOpen = false;
  static const tabColors = [Colors.white, Colors.white, Colors.white, Colors.white, Colors.white];
  static const tabGuides = [
    'Video kaatein: line ko jagah par laayein, phir Split dabayein',
    'Likhai lagayein. Khiskane ke liye text ko der tak dabayein',
    'Music, apni awaaz ya sound effect lagayein',
    'Video ko khoobsurat banayein',
    'Size, speed aur filter badlein',
  ];

  Widget tile(IconData icon, String label, {bool off = false}) => Opacity(
      opacity: off ? 0.35 : 1,
      child: SizedBox(
        width: 74,
        height: 68,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: Colors.white, size: 24),
          const SizedBox(height: 5),
          Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 10.5, height: 1.1, color: Colors.white)),
        ]),
      ));

  Widget tool(IconData icon, String label, VoidCallback? onTap) =>
      InkWell(onTap: onTap, borderRadius: BorderRadius.circular(14), child: tile(icon, label, off: onTap == null));

  Widget grid(List<Widget> children) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(children: children));

  Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)));

  List<Widget> tools(VideoPlayerController p) => switch (tab) {
        0 => [
            grid([
tool(Icons.content_cut, 'Split', busy ? null : split),
                tool(Icons.ac_unit, 'Freeze 2s', busy ? null : freeze),
                PopupMenuButton<List<double>>(
                    enabled: !busy,
                    onSelected: speedCurve,
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: [0.5, 1.0], child: Text('Beech mein slow')),
                      PopupMenuItem(value: [2.0, 1.0], child: Text('Beech mein tez')),
                      PopupMenuItem(value: [1.5, 2.0], child: Text('Dheere dheere tez')),
                      PopupMenuItem(value: <double>[], child: Text('Apni marzi (5 hisse)')),
                    ],
                    child: tile(Icons.speed, 'Speed curve', off: busy)),
                tool(Icons.fast_rewind, 'Reverse (5s tak)', busy ? null : reverse),
                tool(Icons.auto_fix_high, 'Khamoshi kaatein', busy ? null : autoCut),
tool(Icons.playlist_add, 'Clip jorein (${joins.length})', busy ? null : addClip),
                tool(Icons.diamond_outlined, 'Keyframes', busy ? null : showKeyframes),
                tool(Icons.picture_in_picture, 'Video layer', busy || items('videos').length >= 2 ? null : addVideoLayer),
                for (final (i, _) in items('videos').indexed)
                  InputChip(
                      label: Text('Video layer ${i + 1}'),
                      onPressed: busy ? null : () => editSound('videos', i),
                      onDeleted: busy ? null : () => removeItem('videos', i)),
]),
            if (joins.isNotEmpty) grid([tool(Icons.playlist_play, 'Poora preview', busy ? null : fullPreview)]),
          ],
        1 => [
                        grid([
tool(Icons.title, overlayText.isEmpty ? 'Text' : 'Text badlein', busy ? null : editText),
                tool(Icons.add, 'Aur text', busy || layers.length >= 10 ? null : () => editText(-1)),
                PopupMenuButton<String>(
                    enabled: !busy && layers.length < 10,
                    onSelected: addSticker,
                    itemBuilder: (_) => [
                          for (final e in stickerEmojis)
                            PopupMenuItem(value: e, child: Text(e))
                        ],
                    child: tile(Icons.emoji_emotions, 'Sticker layer', off: busy || layers.length >= 10)),
                tool(Icons.closed_caption, 'Auto captions', busy ? null : autoCaptions),
                if (captions.isNotEmpty) ...[
                  for (final style in captionStyles.entries)
                    ChoiceChip(
                        label: Text(style.value),
                        selected: fx['captionStyle'] == style.key,
                        onSelected: busy ? null : (_) {
                          remember();
                          setState(() => fx = {...fx, 'captionStyle': style.key});
                        }),
                  tool(Icons.edit_note, 'Captions badlein (${captions.length})', busy ? null : editCaptions),
                  tool(Icons.delete_outline, 'Captions hatayein', busy ? null : () {
                        remember();
                        setState(() => fx = {...fx, 'captions': <dynamic>[]});
                      }),
                ],
                for (var i = 0; i < layers.length; i++)
                  InputChip(
                      label: Text(layers[i]['text'] as String, overflow: TextOverflow.ellipsis),
                      onPressed: busy || layers[i]['sticker'] == true ? () {} : () => editText(i),
                      onDeleted: busy ? null : () => removeLayer(i)),
tool(Icons.branding_watermark, logo == null ? 'Logo' : 'Logo badlein', busy ? null : addLogo),
]),
            heading('Tayyar design (ek tap mein)'),
            Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
                  for (final t in templates)
                    ActionChip(
                        label: Text(t.name),
                        onPressed: busy ? null : () => useTemplate(t)),
                ]),
          ],
        2 => [
            grid([
              if (musicPath != null)
                tool(Icons.layers, 'Music ko layer banayein', busy ? null : () async {
                      final path = musicPath!;
                      await addAudio(path, musicTitle ?? 'Music');
                      if (mounted) setState(() {
                        musicPath = null;
                        musicId = null;
                        musicTitle = null;
                      });
                    }),
              tool(Icons.add, 'Video se audio layer', busy ? null : addGalleryAudio),
              for (final (i, a) in items('audios').indexed)
                InputChip(
                    label: Text('♪ ${a['name']}'),
                    onPressed: busy ? null : () => editSound('audios', i),
                    onDeleted: busy ? null : () => removeItem('audios', i)),
            ]),
            grid([
tool(Icons.music_note, musicTitle ?? 'Music', busy ? null : chooseMusic),
tool(recording ? Icons.stop : Icons.mic, recording ? 'Record band karein' : 'Voice-over', busy ? null : record),
                  if (fx['voice'] != '' && !recording)
                    tool(Icons.voice_over_off, 'Voice hatayein', busy ? null : () {
                          remember();
                          setState(() => fx['voice'] = '');
                        }),
                  tool(Icons.record_voice_over, 'Text se awaaz', busy || recording ? null : speak),
PopupMenuButton<String>(
                      enabled: !busy,
                      onSelected: addSfx,
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'ding', child: Text('Ding')),
                        PopupMenuItem(value: 'pop', child: Text('Pop')),
                        PopupMenuItem(value: 'whoosh', child: Text('Whoosh')),
                        PopupMenuItem(value: '', child: Text('Saare effects hatayein')),
                      ],
                      child: tile(Icons.graphic_eq, 'Sound effect', off: busy)),
]),
            volume('Video awaaz', videoVolume, (v) {
                  videoVolume = v;
                  p.setVolume(v);
                }),
                if (musicPath != null)
                  volume('Music awaaz', musicVolume, (v) => musicVolume = v),
          ],
        3 => [
            grid([
tool(Icons.auto_awesome, 'Auto enhance', busy ? null : enhance),
tool(Icons.video_collection, fx['pip'] == '' ? 'Video par video' : 'Chhoti video hatayein', busy ? null : pip),
                  tool(Icons.wallpaper, 'Green screen tasveer', busy ? null : greenImage),
]),
          ],
        _ => [
            tool(Icons.tune, 'Size, speed, filter', busy ? null : options),
          ],
      };

  @override
  Widget build(BuildContext context) {
    final p = player;
    return Scaffold(
      appBar: AppBar(toolbarHeight: 48, titleSpacing: 0, actions: [
        IconButton(tooltip: 'Projects', onPressed: busy ? null : openProjects, icon: const Icon(Icons.folder_outlined)),
        IconButton(tooltip: 'Naya video', onPressed: busy ? null : pick, icon: const Icon(Icons.add_box_outlined)),
        IconButton(tooltip: 'Pictures se video', onPressed: busy ? null : choosePictures, icon: const Icon(Icons.add_photo_alternate_outlined)),
        IconButton(tooltip: 'Save', onPressed: busy || source == null ? null : saveProject, icon: const Icon(Icons.cloud_upload_outlined)),
        IconButton(tooltip: 'Logout', onPressed: busy ? null : logout, icon: const Icon(Icons.logout)),
        if (p != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF00D1D9),
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                onPressed: busy ? null : save, child: const Text('Export')),
          ),
      ]),
      bottomNavigationBar: p == null
          ? null
          : SafeArea(
              child: Container(
                color: const Color(0xFF121212),
                height: toolsOpen ? (tab == 4 || tab == 0 || tab == 3 ? 112 : 190) : 72,
                child: toolsOpen
                    ? Column(children: [
                        SizedBox(
                            height: 38,
                            child: Row(children: [
                              IconButton(
                                  padding: EdgeInsets.zero,
                                  icon: const Icon(Icons.keyboard_arrow_down),
                                  onPressed: () => setState(() => toolsOpen = false)),
                              Expanded(
                                  child: Text(tabGuides[tab],
                                      maxLines: 2,
                                      style: const TextStyle(fontSize: 11, color: Colors.white54))),
                            ])),
                        Expanded(child: ListView(key: ValueKey(tab), padding: EdgeInsets.zero, children: tools(p))),
                      ])
                    : Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                        for (final (i, item) in const [
                          (Icons.content_cut, 'Edit'),
                          (Icons.title, 'Text'),
                          (Icons.music_note, 'Audio'),
                          (Icons.auto_fix_high, 'Effects'),
                          (Icons.aspect_ratio, 'Size'),
                        ].indexed)
                          InkWell(
                              onTap: () => setState(() {
                                    tab = i;
                                    toolsOpen = true;
                                  }),
                              child: tile(item.$1, item.$2)),
                      ]),
              )),
      body: SafeArea(
        child: p == null
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.movie_creation_outlined, size: 72),
                const SizedBox(height: 16),
                const Text('1. Video chunein\n2. Kaatein, text aur music lagayein\n3. Export dabayein',
                    style: TextStyle(fontSize: 16, height: 1.9)),
                const SizedBox(height: 20),
                FilledButton.icon(onPressed: pick, icon: const Icon(Icons.add), label: const Text('Video select karein')),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                    onPressed: busy ? null : choosePictures,
                    icon: const Icon(Icons.photo_library),
                    label: const Text('Pictures se video banayein')),
                if (busy) const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()),
                if (draft?.existsSync() ?? false)
                  TextButton(onPressed: busy ? null : openDraft, child: const Text('Pichla draft kholein')),
              ]))
            : Column(children: [
                Expanded(child: Center(child: mainPreview(p))),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton(
                      tooltip: 'Undo',
                      onPressed: busy || undos.isEmpty ? null : () => step(undos, redos),
                      icon: const Icon(Icons.undo)),
                  ValueListenableBuilder<VideoPlayerValue>(
                      valueListenable: p,
                      builder: (_, v, __) => Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                                onPressed: play,
                                iconSize: 44,
                                icon: Icon(v.isPlaying ? Icons.pause_circle : Icons.play_circle)),
                            Text('${time(v.position.inMilliseconds.toDouble())} / ${time(range.end)}',
                                style: const TextStyle(fontSize: 12)),
                          ])),
                  IconButton(
                      tooltip: 'Redo',
                      onPressed: busy || redos.isEmpty ? null : () => step(redos, undos),
                      icon: const Icon(Icons.redo)),
                ]),
                Timeline(
                  key: ValueKey(source),
                  player: p,
                  range: range,
                  clips: joins,
                  thumbs: thumbs,
                  text: overlayText,
                  span: textSpan,
                  music: musicPath == null ? null : musicTitle,
                  busy: busy,
                  onStart: remember,
                  onRange: (v) {
                    if (busy) return;
                    p.seekTo(Duration(milliseconds: (v.start != range.start ? v.start : v.end).round()));
                    setState(() => range = v);
                  },
                  onClip: (i, start, end) {
                    if (!busy) setState(() => joins[i] = {...joins[i], 'start': start, 'end': end});
                  },
                  onSpan: (v) => setState(() => textSpan = v),
                  layers: layers,
                  onLayerSpan: (i, v) => changeLayer(i, {'from': v.start, 'to': v.end}),
                  tracks: extraTracks(),
                  onTrack: moveTrack,
                  onScrub: scrub,
                  captionBars: captionBars(),
                  marks: keyMarks(),
                  onCaption: editCaptions,
                  onRemove: (i) {
                    remember();
                    setState(() => joins.removeAt(i));
                  },
                  onReorder: (from, to) {
                    remember();
                    setState(() => joins.insert(to, joins.removeAt(from)));
                  },
                ),
                Text('${time(range.start)} se ${time(range.end)}'),
                ValueListenableBuilder<int?>(
                    valueListenable: progress,
                    builder: (_, value, __) => value == null
                        ? const SizedBox()
                        : Row(children: [
                            const SizedBox(width: 16),
                            Expanded(child: LinearProgressIndicator(value: value / 100)),
                            Text(' $value%'),
                            TextButton(
                                onPressed: () => channel.invokeMethod('cancel'),
                                child: const Text('Cancel')),
                          ])),
              ]),
      ),
    );
  }
}

/// Photo templates ki gallery. Wapas template ka number deti hai, saada video ke liye -1.
class TemplateGallery extends StatelessWidget {
  const TemplateGallery({super.key});

  static const backgrounds = [
    [Color(0xFF0B6E4F), Color(0xFF052E22)],
    [Color(0xFF6A1B9A), Color(0xFF2A0A3D)],
    [Color(0xFF8E2444), Color(0xFF3A0C1C)],
    [Color(0xFFC0391B), Color(0xFF4A1207)],
    [Color(0xFF6D5843), Color(0xFF2B2119)],
  ];

  Widget card(BuildContext context, int number, String name, String detail, String words, Color color, List<Color> back) =>
      InkWell(
          onTap: () => Navigator.pop(context, number),
          child: Ink(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: back)),
              child: Column(children: [
                Expanded(
                    child: Center(
                        child: Text(words,
                            textAlign: TextAlign.center,
                            textDirection: TextDirection.rtl,
                            style: TextStyle(fontFamily: 'Nastaliq', fontSize: 28, color: color)))),
                Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(detail, style: const TextStyle(fontSize: 12, color: Colors.white70)),
              ])));

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Template chunein')),
      body: GridView.count(
          crossAxisCount: 2,
          childAspectRatio: 0.72,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          padding: const EdgeInsets.all(12),
          children: [
            for (final (i, t) in photoTemplates.indexed)
              card(context, i, t.style.name, '${t.count} pictures', t.text, Color(t.style.color),
                  backgrounds[i % backgrounds.length]),
            card(context, -2, 'Video template', 'Video mein apni picture', 'ویڈیو', const Color(0xFF69F0AE),
                const [Color(0xFF1B5E20), Color(0xFF07210A)]),
            card(context, -1, 'Saada video', 'Baghair template', 'تصویریں', Colors.white,
                const [Color(0xFF303030), Color(0xFF151515)]),
          ]));
}
