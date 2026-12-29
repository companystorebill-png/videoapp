import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Saare sound effects ek WAV file mein. [items]: [naam, waqt ms].
/// File [maxMs] se lambi nahi hoti, warna export usay chor deta hai.
Future<void> writeSfx(String path, List<dynamic> items, int maxMs) async {
  const rate = 44100;
  double length(String name) => name == 'pop' ? 0.15 : 0.8;
  var count = 0;
  for (final item in items) {
    final end = rate * (item[1] as int) ~/ 1000 + (rate * length(item[0] as String)).round();
    count = max(count, end);
  }
  count = min(count, rate * maxMs ~/ 1000);
  final mix = Float64List(count);
  final random = Random(1);
  for (final item in items) {
    final name = item[0] as String;
    final lead = rate * (item[1] as int) ~/ 1000;
    final seconds = length(name);
    for (var n = 0; n < (rate * seconds).round() && lead + n < count; n++) {
      final t = n / rate;
      final double v;
      if (name == 'ding') {
        v = (sin(2 * pi * 880 * t) + sin(2 * pi * 1320 * t)) * 0.3 * exp(-5 * t);
      } else if (name == 'pop') {
        v = sin(2 * pi * (300 + 3000 * t) * t) * 0.7 * (1 - t / seconds);
      } else {
        v = (random.nextDouble() * 2 - 1) * 0.35 * sin(pi * t / seconds);
      }
      mix[lead + n] += v;
    }
  }
  final data = ByteData(44 + count * 2);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  data.setUint32(4, 36 + count * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, count * 2, Endian.little);
  for (var i = 0; i < count; i++) {
    data.setInt16(44 + i * 2, (mix[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
  }
  await File(path).writeAsBytes(data.buffer.asUint8List());
}
