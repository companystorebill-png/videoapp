import 'package:flutter/material.dart';

class Timeline extends StatelessWidget {
  const Timeline({super.key, required this.clips, required this.text,
      required this.music, required this.span, required this.onStart,
      required this.onSpan, required this.onRemoveClip});
  final int clips;
  final String text;
  final String? music;
  final RangeValues span;
  final VoidCallback onStart;
  final ValueChanged<RangeValues> onSpan;
  final ValueChanged<int> onRemoveClip;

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
        track(
            Icons.movie,
            Row(children: [
              Expanded(child: block('Video 1', Colors.indigo)),
              for (var i = 0; i < clips; i++)
                Expanded(
                    child: GestureDetector(
                        onLongPress: () => onRemoveClip(i),
                        child: block('Video ${i + 2}', Colors.indigo))),
            ])),
        track(
            Icons.title,
            text.isEmpty
                ? block('Text nahi', Colors.white10)
                : RangeSlider(
                    values: span,
                    labels: RangeLabels(text, text),
                    onChangeStart: (_) => onStart(),
                    onChanged: (v) {
                      if (v.end - v.start >= 0.05) onSpan(v);
                    })),
        track(Icons.music_note,
            block(music ?? 'Music nahi', music == null ? Colors.white10 : Colors.teal)),
      ]);
}
