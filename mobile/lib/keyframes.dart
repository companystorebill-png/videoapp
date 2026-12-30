import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Keyframe: [video ka waqt (ms), qeemat]. Do keyframes ke beech seedha badlao.
double keyValue(Map? keys, String prop, num t, num fallback) {
  final list = keys?[prop] as List?;
  if (list == null || list.isEmpty) return fallback.toDouble();
  var before = list.first as List;
  if (t <= (before[0] as num)) return (before[1] as num).toDouble();
  for (final item in list.skip(1)) {
    final next = item as List;
    final a = before[0] as num, b = next[0] as num;
    if (t <= b) {
      final p = b == a ? 1.0 : (t - a) / (b - a);
      return ((before[1] as num) + ((next[1] as num) - (before[1] as num)) * p).toDouble();
    }
    before = next;
  }
  return (before[1] as num).toDouble();
}

/// Nayi map banti hai taake Undo purani wapas la sake. value null ho to hata dein.
Map<String, dynamic> setKey(Map? keys, String prop, int t, double? value) {
  final list = [
    for (final k in (keys?[prop] as List? ?? []))
      if ((((k as List)[0] as num) - t).abs() > 100) k,
    if (value != null) [t, value],
  ]..sort((a, b) => ((a as List)[0] as num).compareTo((b as List)[0] as num));
  return {...?keys?.cast<String, dynamic>(), prop: list};
}

/// naam, shuru, aakhir, aam qeemat
const videoProps = {
  'zoom': ('Zoom', 0.2, 3.0, 1.0),
  'x': ('Baen / daen', -1.0, 1.0, 0.0),
  'y': ('Neeche / upar', -1.0, 1.0, 0.0),
  'turn': ('Ghumayein', -180.0, 180.0, 0.0),
  'alpha': ('Roshni / nazar aana', 0.0, 1.0, 1.0),
  'strength': ('Filter ki taqat', 0.0, 1.0, 1.0),
  'bright': ('Brightness', -0.5, 0.5, 0.0),
};
const layerProps = {
  'x': ('Baen / daen', -1.0, 1.0, 0.0),
  'y': ('Neeche / upar', -1.0, 1.0, 0.0),
  'scale': ('Size', 0.2, 3.0, 1.0),
  'turn': ('Ghumayein', -180.0, 180.0, 0.0),
  'alpha': ('Nazar aana', 0.0, 1.0, 1.0),
};
const audioProps = {'vol': ('Volume (layer ke volume ka hissa)', 0.0, 1.0, 1.0)};
const clipProps = {...layerProps, ...audioProps};

class KeyframeSheet extends StatefulWidget {
  const KeyframeSheet({super.key, required this.player, required this.range,
      required this.names, required this.props, required this.base, required this.read, required this.write, required this.onStart});
  final VideoPlayerController player;
  final RangeValues range;
  final List<String> names;
  final List<Map<String, (String, double, double, double)>> props;
  /// Keyframe na ho to slider kahan dikhe.
  final double Function(int target, String prop, double fallback) base;
  final Map? Function(int target) read;
  final void Function(int target, Map<String, dynamic> keys) write;
  final VoidCallback onStart;

  @override
  State<KeyframeSheet> createState() => _KeyframeSheetState();
}

class _KeyframeSheetState extends State<KeyframeSheet> {
  int target = 0;
  late double at = widget.player.value.position.inMilliseconds
      .toDouble()
      .clamp(widget.range.start, widget.range.end);

  @override
  Widget build(BuildContext context) {
    final props = widget.props[target];
    final keys = widget.read(target);
    return SafeArea(
      child: SizedBox(
        height: 300,
        child: ListView(padding: const EdgeInsets.all(12), children: [
          Wrap(spacing: 6, children: [
            for (var i = 0; i < widget.names.length; i++)
              ChoiceChip(
                  label: Text(widget.names[i]),
                  selected: target == i,
                  onSelected: (_) => setState(() => target = i)),
          ]),
          Text('Waqt: ${((at - widget.range.start) / 1000).toStringAsFixed(1)}s (◆ = yahan keyframe hai)'),
          Slider(
              value: at,
              min: widget.range.start,
              max: widget.range.end,
              onChanged: (v) {
                widget.player.seekTo(Duration(milliseconds: v.round()));
                setState(() => at = v);
              }),
          for (final e in props.entries) ...[
            Row(children: [
              Expanded(
                  child: Text('${e.value.$1} (${(keys?[e.key] as List?)?.length ?? 0})'
                      '${((keys?[e.key] as List?) ?? []).any((k) => (((k as List)[0] as num) - at).abs() <= 100) ? ' ◆' : ''}')),
              TextButton(
                  onPressed: () {
                    widget.onStart();
                    widget.write(target, setKey(keys, e.key, at.round(), null));
                    setState(() {});
                  },
                  child: const Text('Yahan se hatayein')),
            ]),
            Slider(
                value: keyValue(keys, e.key, at, widget.base(target, e.key, e.value.$4)).clamp(e.value.$2, e.value.$3),
                min: e.value.$2,
                max: e.value.$3,
                onChangeStart: (_) => widget.onStart(),
                onChanged: (v) {
                  widget.write(target, setKey(widget.read(target), e.key, at.round(), v));
                  setState(() {});
                }),
          ],
        ]),
      ),
    );
  }
}
