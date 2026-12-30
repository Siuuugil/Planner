/// 복사한 글에서 메소: '29억' '29억 5,000만' '2,900,000,000' '29.5억'. 다른 말이 섞이면 null
int? parseMeso(String? text) {
  final t = (text ?? '').replaceAll(RegExp(r'[,\s]|메소'), '');
  if (t.isEmpty || t.length > 20) return null;
  if (RegExp(r'^\d{7,14}$').hasMatch(t)) return int.parse(t);
  final m = RegExp(r'^(?:(\d+(?:\.\d+)?)억)?(?:(\d+(?:\.\d+)?)만)?$').firstMatch(t);
  if (m == null || (m[1] == null && m[2] == null)) return null;
  final v = ((double.tryParse(m[1] ?? '') ?? 0) * 100000000 + (double.tryParse(m[2] ?? '') ?? 0) * 10000).round();
  return v > 0 ? v : null;
}
