import 'package:flutter/material.dart';

/// Clips ki patti: kinaray kheench kar trim, daba kar khiska kar tarteeb.
/// Pehla block (main video) apni jagah rehta hai.
class ClipStrip extends StatelessWidget {
  const ClipStrip({super.key, required this.main, required this.mainLength,
      required this.clips, required this.onStart, required this.onMain,
      required this.onClip, required this.onReorder});
  final RangeValues main;
  final int mainLength;
  final List<Map<String, dynamic>> clips;
  final VoidCallback onStart;
  final ValueChanged<RangeValues> onMain;
  final void Function(int index, int start, int end) onClip;
  final void Function(int from, int to) onReorder;

  static const perMs = 0.03; // 1 second = 30 px

  Widget handle(void Function(int ms)? drag) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: drag == null ? null : (_) => onStart(),
        onHorizontalDragUpdate:
            drag == null ? null : (d) => drag((d.delta.dx / perMs).round()),
        child: Container(
            width: 18,
            color: drag == null ? Colors.transparent : Colors.amber,
            child: drag == null ? null : const Icon(Icons.drag_indicator, size: 16, color: Colors.black)),
      );

  Widget block(String label, double ms, void Function(int)? left,
          void Function(int)? right, [Widget Function(Widget)? wrap]) {
    final body = Container(
        width: (ms * perMs).clamp(44.0, 3000.0),
        height: 48,
        color: Colors.indigo,
        alignment: Alignment.center,
        child: Text(label, maxLines: 1));
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: SizedBox(
          height: 48,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            handle(left),
            wrap == null ? body : wrap(body),
            handle(right),
          ])),
    );
  }

  Widget clip(int i) {
    final c = clips[i];
    final len = c['len'] as int? ?? 0;
    final start = c['start'] as int;
    final end = c['end'] as int == 0 ? len : c['end'] as int;
    final still = c['freeze'] as int? ?? 0;
    final canTrim = still == 0 && len > 1000 && end - start >= 500;
    return DragTarget<int>(
      onAcceptWithDetails: (d) => onReorder(d.data, i),
      builder: (_, __, ___) => block(
        still > 0 ? '❄' : 'Video ${i + 2}',
        (still > 0 ? still : end - start).toDouble(),
        canTrim
            ? (ms) {
                final next = (start + ms).clamp(0, end - 500);
                onClip(i, next, end >= len ? 0 : end);
              }
            : null,
        canTrim
            ? (ms) {
                final next = (end + ms).clamp(start + 500, len);
                onClip(i, start, next >= len ? 0 : next);
              }
            : null,
        (body) => LongPressDraggable<int>(
            data: i,
            feedback: Material(child: body),
            childWhenDragging: Opacity(opacity: 0.3, child: body),
            child: body),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          block(
              'Video 1',
              main.end - main.start,
              (ms) => onMain(RangeValues((main.start + ms).clamp(0, main.end - 500), main.end)),
              (ms) => onMain(RangeValues(main.start, (main.end + ms).clamp(main.start + 500, mainLength.toDouble())))),
          for (var i = 0; i < clips.length; i++) clip(i),
        ]),
      );
}
