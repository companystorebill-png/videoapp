import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Sound effect app khud banata hai. File ke shuru mein [atMs] ki khamoshi hoti hai.
Future<void> writeSfx(String path, String name, int atMs) async {
  const rate = 44100;
  final seconds = name == 'pop' ? 0.15 : 0.8;
  final lead = rate * atMs ~/ 1000;
  final count = lead + (rate * seconds).round();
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
  final random = Random(1);
  for (var i = lead; i < count; i++) {
    final t = (i - lead) / rate;
    final double v;
    if (name == 'ding') {
      v = (sin(2 * pi * 880 * t) + sin(2 * pi * 1320 * t)) * 0.3 * exp(-5 * t);
    } else if (name == 'pop') {
      v = sin(2 * pi * (300 + 3000 * t) * t) * 0.7 * (1 - t / seconds);
    } else {
      v = (random.nextDouble() * 2 - 1) * 0.35 * sin(pi * t / seconds);
    }
    data.setInt16(44 + i * 2, (v * 32767).round(), Endian.little);
  }
  await File(path).writeAsBytes(data.buffer.asUint8List());
}
