/// 챌린저스 월드 시즌 (메이플 공지를 보고 **손으로 바꾸는 표**). 새 시즌이 열리면 [seasons]에 한 줄 더한다.
class MapleSeason {
  const MapleSeason({required this.name, required this.start, required this.end, required this.last, required this.moves});

  final String name;

  /// 시작하는 날, 월드가 닫히는 날, 종료 리프가 끝나는 날
  final DateTime start, end, last;

  /// 본서버로 옮기는 리프: (시작, 끝, 이름)
  final List<(DateTime, DateTime, String)> moves;

  int get days => _gap(start, last) + 1;

  /// 막대에서의 자리 0~1
  double at(DateTime d) => (_gap(start, d) / days).clamp(0.0, 1.0);

  int daysLeft(DateTime now) => _gap(DateTime(now.year, now.month, now.day), end) - 1;

  static int _gap(DateTime a, DateTime b) => DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
}

final seasons = <MapleSeason>[
  MapleSeason(
    name: '챌린저스',
    start: DateTime(2026, 12, 17),
    end: DateTime(2027, 3, 18),
    last: DateTime(2027, 3, 31),
    moves: [
      (DateTime(2027, 1, 21), DateTime(2027, 2, 17), '사전 1차'),
      (DateTime(2027, 2, 18), DateTime(2027, 3, 17), '사전 2차'),
      (DateTime(2027, 3, 18), DateTime(2027, 3, 31), '종료'),
    ],
  ),
];

/// 지금 열려 있는 시즌 (종료 리프가 끝날 때까지)
MapleSeason? seasonAt(DateTime now) => seasons
    .where((s) => !now.isBefore(s.start) && now.isBefore(s.last.add(const Duration(days: 1))))
    .firstOrNull;
