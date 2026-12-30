import 'keyframes.dart';

/// Layer ki awaaz: volume aur shuru / aakhir ka fade. t layer ke andar ms.
double layerVolume(Map l, num t, num source) {
  var level = (l['vol'] as num? ?? 1).toDouble();
  final len = l['len'] as num? ?? 0;
  final fin = (l['fin'] as num? ?? 0) * 1000, fout = (l['fout'] as num? ?? 0) * 1000;
  if (fin > 0) level *= (t / fin).clamp(0.0, 1.0);
  if (fout > 0) level *= ((len - t) / fout).clamp(0.0, 1.0);
  level *= keyValue(l['keys'] as Map?, 'vol', source, 1);
  return level.clamp(0.0, 1.0);
}
