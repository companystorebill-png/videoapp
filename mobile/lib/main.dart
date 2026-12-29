import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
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
import 'clip_strip.dart';
import 'templates.dart';
import 'full_preview.dart';
import 'projects.dart';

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
    });
  }

  void moveClip(int i) {
    if (busy || joins.length < 2) return;
    remember();
    setState(() {
      final clip = joins.removeAt(i);
      joins.insert((i + 1) % (joins.length + 1), clip);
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
    final speed = (fx['speed'] as num).toDouble();
    final total = ((range.end - range.start) / speed).floor();
    var at = ((player!.value.position.inMilliseconds - range.start) / speed).round();
    if (at < 0 || at >= total) at = 0;
    final items = [...(fx['sfxList'] as List? ?? []), [name, at]];
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/sfx_${DateTime.now().millisecondsSinceEpoch}.wav';
    await writeSfx(path, items, total);
    if (!mounted) return;
    remember();
    setState(() {
      fx['sfx'] = path;
      fx['sfxList'] = items;
    });
    show('Effect ${items.length} lag gaya, ${(at / 1000).toStringAsFixed(1)}s par');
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

  Future<void> editText() async {
    var value = overlayText;
    var color = textColor;
    var size = textSize;
    var pos = textPos;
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
                        onDragStart: remember,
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
  List<Widget> tools(VideoPlayerController p) => switch (tab) {
        0 => [
            Wrap(alignment: WrapAlignment.center, children: [
TextButton.icon(
                    onPressed: busy ? null : split,
                    icon: const Icon(Icons.content_cut),
                    label: const Text('Split')),
                TextButton.icon(
                    onPressed: busy ? null : freeze,
                    icon: const Icon(Icons.ac_unit),
                    label: const Text('Freeze 2s')),
                PopupMenuButton<List<double>>(
                    enabled: !busy,
                    onSelected: speedCurve,
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: [0.5, 1.0], child: Text('Beech mein slow')),
                      PopupMenuItem(value: [2.0, 1.0], child: Text('Beech mein tez')),
                      PopupMenuItem(value: [1.5, 2.0], child: Text('Dheere dheere tez')),
                      PopupMenuItem(value: <double>[], child: Text('Apni marzi (5 hisse)')),
                    ],
                    child: const Padding(padding: EdgeInsets.all(12), child: Text('Speed curve'))),
                TextButton.icon(
                    onPressed: busy ? null : reverse,
                    icon: const Icon(Icons.fast_rewind),
                    label: const Text('Reverse (5s tak)')),
                TextButton.icon(
                    onPressed: busy ? null : autoCut,
                    icon: const Icon(Icons.auto_fix_high),
                    label: const Text('Khamoshi kaatein')),
TextButton(
                      onPressed: busy ? null : addClip,
                      child: Text('Clip jorein (${joins.length})')),
]),
            if (joins.isNotEmpty) TextButton.icon(
                      onPressed: busy ? null : fullPreview,
                      icon: const Icon(Icons.playlist_play),
                      label: const Text('Poora preview')),
            if (joins.isNotEmpty)
              const Text('Clip par tap: aage-peeche. Der tak dabayein: hatayein', textAlign: TextAlign.center),
            Timeline(
                    thumbs: thumbs,
                    onMoveClip: moveClip,
                    clips: joins.length,
                    text: overlayText,
                    music: musicPath == null ? null : musicTitle,
                    span: textSpan,
                    onStart: remember,
                    onSpan: (v) => setState(() => textSpan = v),
                    onRemoveClip: (i) {
                      if (busy) return;
                      remember();
                      setState(() => joins.removeAt(i));
                    }),
                ClipStrip(
                    main: range,
                    mainLength: p.value.duration.inMilliseconds,
                    clips: joins,
                    onStart: remember,
                    onMain: (v) {
                      if (!busy) setState(() => range = v);
                    },
                    onClip: (i, start, end) {
                      if (!busy) {
                        setState(() => joins[i] = {...joins[i], 'start': start, 'end': end});
                      }
                    },
                    onReorder: (from, to) {
                      if (busy || from == to) return;
                      remember();
                      setState(() => joins.insert(to, joins.removeAt(from)));
                    }),
          ],
        1 => [
            const Text('Text ya sticker khiskane ke liye der tak dabayein', textAlign: TextAlign.center),
            Wrap(alignment: WrapAlignment.center, children: [
TextButton.icon(
                      onPressed: busy ? null : editText,
                      icon: const Icon(Icons.title),
                      label: Text(overlayText.isEmpty ? 'Text' : 'Text badlein')),
TextButton(
                      onPressed: busy ? null : addLogo,
                      child: Text(logo == null ? 'Logo' : 'Logo badlein')),
]),
            Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
                  for (final t in templates)
                    ActionChip(
                        label: Text(t.name),
                        onPressed: busy ? null : () => useTemplate(t)),
                ]),
          ],
        2 => [
            Wrap(alignment: WrapAlignment.center, children: [
TextButton.icon(
                      onPressed: busy ? null : chooseMusic,
                      icon: const Icon(Icons.music_note),
                      label: Text(musicTitle ?? 'Music')),
TextButton.icon(
                      onPressed: busy ? null : record,
                      icon: Icon(recording ? Icons.stop : Icons.mic),
                      label: Text(recording ? 'Record band karein' : 'Voice-over')),
                  if (fx['voice'] != '' && !recording)
                    TextButton(
                        onPressed: busy ? null : () {
                          remember();
                          setState(() => fx['voice'] = '');
                        },
                        child: const Text('Voice hatayein')),
                  TextButton(
                      onPressed: busy || recording ? null : speak,
                      child: const Text('Text se awaaz')),
PopupMenuButton<String>(
                      enabled: !busy,
                      onSelected: addSfx,
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'ding', child: Text('Ding')),
                        PopupMenuItem(value: 'pop', child: Text('Pop')),
                        PopupMenuItem(value: 'whoosh', child: Text('Whoosh')),
                        PopupMenuItem(value: '', child: Text('Saare effects hatayein')),
                      ],
                      child: const Padding(padding: EdgeInsets.all(12), child: Text('Sound effect'))),
]),
            volume('Video awaaz', videoVolume, (v) {
                  videoVolume = v;
                  p.setVolume(v);
                }),
                if (musicPath != null)
                  volume('Music awaaz', musicVolume, (v) => musicVolume = v),
          ],
        3 => [
            Wrap(alignment: WrapAlignment.center, children: [
TextButton(
                      onPressed: busy ? null : enhance,
                      child: const Text('Auto enhance')),
TextButton(
                      onPressed: busy ? null : pip,
                      child: Text(fx['pip'] == '' ? 'Video par video' : 'Chhoti video hatayein')),
                  TextButton(
                      onPressed: busy ? null : greenImage,
                      child: const Text('Green screen tasveer')),
]),
          ],
        _ => [
            TextButton.icon(
                    onPressed: busy ? null : options,
                    icon: const Icon(Icons.tune),
                    label: const Text('Size, speed, filter')),
          ],
      };

  @override
  Widget build(BuildContext context) {
    final p = player;
    return Scaffold(
      appBar: AppBar(titleSpacing: 8, actions: [
        IconButton(
            tooltip: 'Saved projects',
            onPressed: busy ? null : openProjects,
            icon: const Icon(Icons.folder)),
        IconButton(onPressed: busy ? null : pick, icon: const Icon(Icons.video_library)),
        IconButton(
            tooltip: 'Upload aur project save',
            onPressed: busy || source == null ? null : saveProject,
            icon: const Icon(Icons.cloud_upload)),
        IconButton(
            tooltip: 'Logout',
            onPressed: busy ? null : logout,
            icon: const Icon(Icons.logout)),
        if (p != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: FilledButton(
                onPressed: busy ? null : save, child: const Text('Export')),
          ),
      ]),
      bottomNavigationBar: p == null
          ? null
          : NavigationBar(
              selectedIndex: tab,
              onDestinationSelected: (i) => setState(() => tab = i),
              destinations: const [
                NavigationDestination(icon: Icon(Icons.content_cut), label: 'Cut'),
                NavigationDestination(icon: Icon(Icons.title), label: 'Text'),
                NavigationDestination(icon: Icon(Icons.music_note), label: 'Audio'),
                NavigationDestination(icon: Icon(Icons.auto_fix_high), label: 'Effects'),
                NavigationDestination(icon: Icon(Icons.tune), label: 'Size'),
              ]),
      body: SafeArea(
        child: p == null
            ? Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                FilledButton(onPressed: pick, child: const Text('Video select karein')),
                if (draft?.existsSync() ?? false)
                  TextButton(onPressed: busy ? null : openDraft, child: const Text('Pichla draft kholein')),
              ]))
            : Column(children: [
                Expanded(child: Center(child: frame(p, count: joins.length + 1))),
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
                            Text(time(v.position.inMilliseconds.toDouble())),
                          ])),
                  IconButton(
                      tooltip: 'Redo',
                      onPressed: busy || redos.isEmpty ? null : () => step(redos, undos),
                      icon: const Icon(Icons.redo)),
                ]),
                RangeSlider(
                  values: range,
                  max: p.value.duration.inMilliseconds.toDouble(),
                  onChangeStart: (_) => remember(),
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
                SizedBox(
                    height: 190,
                    child: ListView(key: ValueKey(tab), children: tools(p))),
              ]),
      ),
    );
  }
}
