import 'dart:math';
import 'dart:typed_data';

/// -1~1 소리 → 16비트 wav. 모델 소리가 작아서 깨지지 않는 만큼(최대 2배) 키운다.
Uint8List wavOf(Float32List samples, int rate) {
  var peak = 0.0;
  for (final v in samples) {
    peak = max(peak, v.abs());
  }
  final gain = peak == 0 ? 1.0 : min(2.0, 0.9 / peak);
  final size = samples.length * 2;
  final d = ByteData(44 + size);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      d.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  d.setUint32(4, 36 + size, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  d.setUint32(16, 16, Endian.little);
  d.setUint16(20, 1, Endian.little);
  d.setUint16(22, 1, Endian.little);
  d.setUint32(24, rate, Endian.little);
  d.setUint32(28, rate * 2, Endian.little);
  d.setUint16(32, 2, Endian.little);
  d.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  d.setUint32(40, size, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    d.setInt16(44 + i * 2, (samples[i] * gain * 32767).round().clamp(-32768, 32767), Endian.little);
  }
  return d.buffer.asUint8List();
}
