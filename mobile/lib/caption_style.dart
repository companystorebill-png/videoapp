import 'package:flutter/material.dart';

const captionStyles = {
  'plain': 'Saada',
  'yellow': 'Peela',
  'highlight': 'Lafz highlight',
  'box': 'Lafz par dabba',
  'word': 'Ek ek lafz',
};

/// Har lafz kab shuru hota hai. Caption badli ho to waqt barabar baant dein.
List<num> wordStarts(Map c) {
  final count = RegExp(r'\S+').allMatches(c['t'] as String).length;
  final saved = (c['w'] as List?)?.cast<num>();
  if (saved != null && saved.length == count) return saved;
  final s = c['s'] as num, e = c['e'] as num;
  return [for (var i = 0; i < count; i++) s + (e - s) * i / count];
}

TextSpan captionSpan(Map c, num now, String kind, TextStyle base) {
  final words = RegExp(r'\S+').allMatches(c['t'] as String).map((m) => m[0]!).toList();
  var active = 0;
  final starts = wordStarts(c);
  for (var i = 0; i < starts.length; i++) {
    if (now >= starts[i]) active = i;
  }
  const yellow = Color(0xFFFFD54F);
  if (kind == 'word') {
    return TextSpan(
        text: words.isEmpty ? '' : words[active],
        style: base.copyWith(color: yellow, fontSize: 64));
  }
  return TextSpan(style: kind == 'yellow' ? base.copyWith(color: yellow) : base, children: [
    for (var i = 0; i < words.length; i++) ...[
      if (i > 0) const TextSpan(text: ' '),
      TextSpan(
          text: words[i],
          style: i != active
              ? null
              : kind == 'highlight'
                  ? const TextStyle(color: yellow)
                  : kind == 'box'
                      ? const TextStyle(color: Colors.black, backgroundColor: yellow)
                      : null),
    ]
  ]);
}
