import 'dart:typed_data';
import 'package:flutter/material.dart';

class Timeline extends StatefulWidget {
  const Timeline({super.key, required this.clips, required this.text,
      required this.music, required this.span, required this.onStart,
      required this.onSpan, required this.onRemoveClip,
      required this.onMoveClip, required this.thumbs});
  final ValueChanged<int> onMoveClip;
  final List<Uint8List> thumbs;
  final int clips;
  final String text;
  final String? music;
  final RangeValues span;
  final VoidCallback onStart;
  final ValueChanged<RangeValues> onSpan;
  final ValueChanged<int> onRemoveClip;

  @override
  State<Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<Timeline> {
  double zoom = 1;

  Widget track(IconData icon, Widget child) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: Row(children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Expanded(child: SizedBox(height: 32, child: child)),
        ]),
      );

  Widget block(String label, Color color) => Container(
        alignment: Alignment.center,
        margin: const EdgeInsets.only(right: 2),
        color: color,
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      );

  @override
  Widget build(BuildContext context) => Column(children: [
        SizedBox(
            height: 48,
            child: LayoutBuilder(
                builder: (_, box) => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                        width: box.maxWidth * zoom,
                        child: Row(children: [
                          for (final t in widget.thumbs)
                            Expanded(child: Image.memory(t, fit: BoxFit.cover, height: 48, gaplessPlayback: true)),
                        ]))))),
        track(Icons.zoom_in,
            Slider(value: zoom, min: 1, max: 5, onChanged: (v) => setState(() => zoom = v))),
        track(
            Icons.movie,
            Row(children: [
              Expanded(child: block('Video 1', Colors.indigo)),
              for (var i = 0; i < widget.clips; i++)
                Expanded(
                    child: GestureDetector(
                        onTap: () => widget.onMoveClip(i),
                        onLongPress: () => widget.onRemoveClip(i),
                        child: block('Video ${i + 2}', Colors.indigo))),
            ])),
        track(
            Icons.title,
            widget.text.isEmpty
                ? block('Text nahi', Colors.white10)
                : RangeSlider(
                    values: widget.span,
                    labels: RangeLabels(widget.text, widget.text),
                    onChangeStart: (_) => widget.onStart(),
                    onChanged: (v) {
                      if (v.end - v.start >= 0.05) widget.onSpan(v);
                    })),
        track(Icons.music_note,
            block(widget.music ?? 'Music nahi', widget.music == null ? Colors.white10 : Colors.teal)),
      ]);
}
