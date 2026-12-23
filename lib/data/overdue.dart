import '../models/task.dart';

/// 밀린 할 일 정리 규칙. 화면은 `lib/screens/overdue_screen.dart`

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// 마감이 어제까지였는데 안 끝난 것 (오래된 것부터)
List<Task> overdueTasks(Iterable<Task> tasks, DateTime now) =>
    tasks.where((t) => !t.done && t.due != null && _day(t.due!).isBefore(_day(now))).toList()
      ..sort((a, b) => a.due!.compareTo(b.due!));

/// 옮길 날 고르기: 오늘 · 내일 · (이번) 토요일 · 다음 월요일. 겹치는 날은 한 번만
List<(String, DateTime)> moveChoices(DateTime now) {
  final today = _day(now);
  DateTime plus(int n) => DateTime(today.year, today.month, today.day + n);
  final out = [('오늘', today), ('내일', plus(1))];
  for (final (label, wd) in const [('토요일', DateTime.saturday), ('다음 월요일', DateTime.monday)]) {
    final n = (wd - today.weekday + 7) % 7;
    final d = plus(n == 0 ? 7 : n);
    if (!out.any((o) => o.$2 == d)) out.add((label, d));
  }
  return out;
}

/// 반복 할 일의 밀린 회차 건너뛰기: 마감을 오늘부터 처음 오는 회차로 (끝낸 기록은 안 남긴다). 반복이 끝났으면 완료로.
/// 마감을 아무 날로 옮기면 반복 요일까지 바뀌므로(회차는 마감에서 센다) 반복 할 일은 옮기기 대신 이것만 쓴다
void skipMissed(Task t, DateTime now) {
  final next = t.repeat!.nextAfter(t.due!, DateTime(now.year, now.month, now.day - 1));
  if (next == null) {
    t.done = true;
    return;
  }
  t.due = next;
  for (final s in t.steps) {
    s.done = false;
  }
}
