import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// CapCut jaisi timeline: playhead beech mein, patti khiskane se video aage peeche.
class Timeline extends StatefulWidget {
  const Timeline({super.key, required this.player, required this.range,
      required this.clips, required this.thumbs, required this.text,
      required this.span, required this.music, required this.busy,
      required this.onStart, required this.onRange, required this.onClip,
      required this.onSpan, required this.layers, required this.onLayerSpan,
      required this.tracks, required this.onTrack, required this.onScrub,
      required this.captionBars, required this.marks, required this.onCaption,
      required this.onRemove, required this.onReorder});
  final VideoPlayerController player;
  final RangeValues range, span;
  final List<Map<String, dynamic>> clips;
  final List<Uint8List> thumbs;
  final String text;
  final String? music;
  final bool busy;
  final VoidCallback onStart;
  final ValueChanged<RangeValues> onRange, onSpan;
  final void Function(int index, int start, int end) onClip;
  final List<Map<String, dynamic>> layers;
  final void Function(int i, RangeValues span) onLayerSpan;
  final ValueChanged<int> onRemove;
  /// Main video ke baad kitne ms (null = main video par).
  final ValueChanged<double?> onScrub;
  /// Patti par jagah (ms): captions aur keyframes.
  final List<Map<String, dynamic>> captionBars;
  final List<num> marks;
  final VoidCallback onCaption;
  final List<Map<String, dynamic>> tracks;
  final void Function(Map<String, dynamic> track, RangeValues span) onTrack;
  final void Function(int from, int to) onReorder;

  @override
  State<Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<Timeline> {
  final scroll = ScrollController();
  double pps = 40; // pixels per second
  int selected = -1; // 0 = main video, 1.. = joined clips
  bool scrubbing = false, trimming = false;
  /// Playhead jori hui clips par hai, is liye main video ke peeche na bhagein.
  bool away = false;

  double px(num ms) => ms * pps / 1000;
  int toMs(double dx) => (dx * 1000 / pps).round();

  @override
  void initState() {
    super.initState();
    widget.player.addListener(sync);
  }

  @override
  void didUpdateWidget(Timeline old) {
    super.didUpdateWidget(old);
    if (old.player != widget.player) {
      old.player.removeListener(sync);
      widget.player.addListener(sync);
    }
    if (selected > widget.clips.length) selected = -1;
    WidgetsBinding.instance.addPostFrameCallback((_) => sync());
  }

  @override
  void dispose() {
    widget.player.removeListener(sync);
    scroll.dispose();
    super.dispose();
  }

  void sync() {
    if (!mounted || scrubbing || trimming || !scroll.hasClients) return;
    if (widget.player.value.isPlaying) away = false;
    if (away) return;
    final ms = widget.player.value.position.inMilliseconds - widget.range.start;
    scroll.jumpTo(px(ms).clamp(0.0, scroll.position.maxScrollExtent));
  }

  bool onScroll(ScrollNotification n) {
    if (n is ScrollStartNotification && n.dragDetails != null) {
      scrubbing = true;
      widget.player.pause();
    } else if (n is ScrollUpdateNotification && scrubbing) {
      final past = toMs(n.metrics.pixels) - (widget.range.end - widget.range.start);
      away = past > 0 && widget.clips.isNotEmpty;
      widget.onScrub(away ? past : null);
      final at = (widget.range.start + toMs(n.metrics.pixels))
          .clamp(widget.range.start, widget.range.end);
      widget.player.seekTo(Duration(milliseconds: at.round()));
    } else if (n is ScrollEndNotification) {
      scrubbing = false;
    }
    return false;
  }

  Widget handle(bool left, void Function(int ms) drag) => Positioned(
        left: left ? 0 : null,
        right: left ? null : 0,
        top: 0,
        bottom: 0,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) {
            if (widget.busy) return;
            trimming = true;
            away = false;
            widget.onScrub(null);
            widget.player.pause();
            widget.onStart();
          },
          onHorizontalDragUpdate: (d) {
            if (trimming) drag(toMs(d.delta.dx));
          },
          onHorizontalDragEnd: (_) {
            trimming = false;
            sync();
          },
          onHorizontalDragCancel: () => trimming = false,
          child: Container(
              width: 18,
              color: Colors.amber,
              child: const Icon(Icons.drag_indicator, size: 14, color: Colors.black)),
        ),
      );

  Widget block(int id, double ms, Widget child,
          void Function(int)? left, void Function(int)? right) =>
      GestureDetector(
        onTap: () => setState(() => selected = selected == id ? -1 : id),
        child: Container(
          width: max(px(ms), 40.0),
          height: 52,
          foregroundDecoration: BoxDecoration(
              border: Border.all(
                  color: selected == id ? Colors.amber : Colors.black,
                  width: selected == id ? 2 : 1)),
          color: Colors.indigo,
          child: Stack(children: [
            Positioned.fill(child: child),
            if (selected == id && left != null) handle(true, left),
            if (selected == id && right != null) handle(false, right),
          ]),
        ),
      );

  Widget mainBlock() {
    final r = widget.range;
    final total = widget.player.value.duration.inMilliseconds.toDouble();
    final ms = r.end - r.start;
    final count = (px(ms) / 48).ceil();
    return block(
      0,
      ms,
      ClipRect(
        child: widget.thumbs.isEmpty
            ? const Center(child: Text('Video 1'))
            : ListView.builder(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                itemExtent: 48,
                itemCount: count,
                itemBuilder: (_, i) {
                  final t = r.start + toMs(i * 48.0);
                  final n = (t / total * widget.thumbs.length)
                      .floor()
                      .clamp(0, widget.thumbs.length - 1);
                  return Image.memory(widget.thumbs[n],
                      fit: BoxFit.cover, gaplessPlayback: true);
                }),
      ),
      (d) => widget.onRange(
          RangeValues((r.start + d).clamp(0, r.end - 500), r.end)),
      (d) => widget.onRange(
          RangeValues(r.start, (r.end + d).clamp(r.start + 500, total))),
    );
  }

  Widget joined(int i) {
    final c = widget.clips[i];
    final len = c['len'] as int? ?? 0;
    final start = c['start'] as int;
    final end = c['end'] as int == 0 ? len : c['end'] as int;
    final still = c['freeze'] as int? ?? 0;
    final canTrim = still == 0 && len > 1000 && end - start >= 500;
    final ms = still > 0 ? still : (end > start ? end - start : 3000);
    return block(
      i + 1,
      ms.toDouble(),
      Center(child: Text(still > 0 ? '❄' : 'Video ${i + 2}', maxLines: 1)),
      canTrim
          ? (d) => widget.onClip(i, (start + d).clamp(0, end - 500), end >= len ? 0 : end)
          : null,
      canTrim
          ? (d) {
              final next = (end + d).clamp(start + 500, len);
              widget.onClip(i, start, next >= len ? 0 : next);
            }
          : null,
    );
  }

  Widget textTrack(String text, RangeValues s, ValueChanged<RangeValues> onSpan,
      [double? full, Color color = Colors.deepOrange]) {
    final width = full ?? px(widget.range.end - widget.range.start);
    void move(double dx, bool left, bool right) {
      if (widget.busy || width <= 0) return;
      var d = dx / width;
      var a = s.start, b = s.end;
      if (left && right) {
        d = d.clamp(-a, 1 - b);
        a += d;
        b += d;
      } else if (left) {
        a = (a + d).clamp(0.0, max(0.0, b - 0.05));
      } else {
        b = (b + d).clamp(min(1.0, a + 0.05), 1.0);
      }
      onSpan(RangeValues(a, b));
    }

    Widget grip(bool left, bool right, Widget child) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => widget.onStart(),
        onHorizontalDragUpdate: (d) => move(d.delta.dx, left, right),
        child: child);

    return Container(
      margin: EdgeInsets.only(left: s.start * width),
      width: max((s.end - s.start) * width, 48.0),
      height: 30,
      color: color,
      child: Row(children: [
        grip(true, false, Container(width: 14, color: Colors.white70)),
        Expanded(
            child: grip(true, true,
                Center(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis)))),
        grip(false, true, Container(width: 14, color: Colors.white70)),
      ]),
    );
  }

  Widget captionTrack(double width) => SizedBox(
        height: 22,
        width: width,
        child: Stack(children: [
          for (final c in widget.captionBars)
            Positioned(
              left: px(c['from'] as num),
              width: max(px((c['to'] as num) - (c['from'] as num)) - 1, 4.0),
              top: 0,
              bottom: 0,
              child: GestureDetector(
                onTap: widget.busy ? null : widget.onCaption,
                child: Container(
                    color: Colors.blueGrey,
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Text(c['t'] as String,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: const TextStyle(fontSize: 11))),
              ),
            ),
        ]),
      );

  /// Har keyframe ka nishan. Tap karein to video wahan chali jati hai.
  Widget markTrack(double width) => SizedBox(
        height: 18,
        width: width,
        child: Stack(clipBehavior: Clip.none, children: [
          for (final ms in widget.marks)
            Positioned(
              left: px(ms) - 9,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  away = false;
                  widget.onScrub(null);
                  widget.player.pause();
                  widget.player.seekTo(Duration(
                      milliseconds: (widget.range.start + ms)
                          .clamp(widget.range.start, widget.range.end)
                          .round()));
                },
                child: const Icon(Icons.diamond, size: 18, color: Colors.amber),
              ),
            ),
        ]),
      );

  Widget ruler(double width) {
    final step = pps >= 80 ? 1 : pps >= 30 ? 2 : 5;
    return SizedBox(
      height: 16,
      width: width,
      child: Stack(clipBehavior: Clip.none, children: [
        for (var s = 0; px(s * 1000) <= width; s += step)
          Positioned(
              left: px(s * 1000),
              child: Text('${s}s', style: const TextStyle(fontSize: 10))),
      ]),
    );
  }

  Widget button(IconData icon, VoidCallback? onPressed) => IconButton(
      visualDensity: VisualDensity.compact,
      onPressed: widget.busy ? null : onPressed,
      icon: Icon(icon, size: 20));

  @override
  Widget build(BuildContext context) {
    final count = widget.clips.length;
    final s = selected;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        button(Icons.zoom_out, () => setState(() => pps = max(10, pps / 1.5))),
        button(Icons.zoom_in, () => setState(() => pps = min(160, pps * 1.5))),
        const Spacer(),
        if (s > 0) ...[
          button(Icons.arrow_back, s > 1 ? () {
            away = false;
            widget.onReorder(s - 1, s - 2);
            setState(() => selected = s - 1);
          } : null),
          button(Icons.arrow_forward, s < count ? () {
            away = false;
            widget.onReorder(s - 1, s);
            setState(() => selected = s + 1);
          } : null),
          button(Icons.delete, () {
            setState(() => selected = -1);
            away = false;
            widget.onRemove(s - 1);
          }),
        ],
      ]),
      LayoutBuilder(builder: (_, box) {
        final half = box.maxWidth / 2;
        final row = Row(mainAxisSize: MainAxisSize.min, children: [
          mainBlock(),
          for (var i = 0; i < count; i++) joined(i),
        ]);
        var total = widget.range.end - widget.range.start;
        for (final c in widget.clips) {
          final still = c['freeze'] as int? ?? 0;
          final end = c['end'] as int == 0 ? c['len'] as int? ?? 0 : c['end'] as int;
          total += still > 0 ? still : max(end - (c['start'] as int), 0);
        }
        return Stack(children: [
          NotificationListener<ScrollNotification>(
            onNotification: onScroll,
            child: SingleChildScrollView(
              controller: scroll,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: half),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ruler(px(total)),
                row,
                if (widget.marks.isNotEmpty) markTrack(max(px(total), 48.0)),
                if (widget.captionBars.isNotEmpty) captionTrack(max(px(total), 48.0)),
                const SizedBox(height: 4),
                // do patriyan nazar aati hain, baqi ke liye upar neeche khiskayein
                SizedBox(
                  height: widget.layers.isEmpty ? 30 : 62,
                  width: max(px(widget.range.end - widget.range.start), 48.0),
                  child: SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (widget.text.isNotEmpty) ...[
                        textTrack(widget.text, widget.span, widget.onSpan),
                        const SizedBox(height: 2),
                      ],
                      for (var i = 0; i < widget.layers.length; i++) ...[
                        textTrack(
                            widget.layers[i]['text'] as String,
                            RangeValues((widget.layers[i]['from'] as num).toDouble(),
                                (widget.layers[i]['to'] as num).toDouble()),
                            (v) => widget.onLayerSpan(i, v)),
                        const SizedBox(height: 2),
                      ],
                    ]),
                  ),
                ),
                const SizedBox(height: 4),
                if (widget.tracks.isNotEmpty)
                  SizedBox(
                    height: 62,
                    width: max(px(total), 48.0),
                    child: SingleChildScrollView(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        for (final track in widget.tracks) ...[
                          textTrack(
                              track['label'] as String,
                              RangeValues((track['from'] as num).toDouble(), (track['to'] as num).toDouble()),
                              (v) => widget.onTrack(track, v),
                              px(total),
                              track['key'] == 'audios' ? Colors.teal : Colors.purple),
                          const SizedBox(height: 2),
                        ],
                      ]),
                    ),
                  ),
                if (widget.music != null)
                  Container(
                      width: max(px(total), 48.0),
                      height: 22,
                      color: Colors.teal,
                      padding: const EdgeInsets.only(left: 6),
                      child: Text('♪ ${widget.music}', maxLines: 1))
                else
                  const SizedBox(height: 22),
              ]),
            ),
          ),
          Positioned(
              left: half - 1,
              top: 0,
              bottom: 0,
              child: const IgnorePointer(
                  child: SizedBox(width: 2, child: ColoredBox(color: Colors.white)))),
        ]);
      }),
    ]);
  }
}
