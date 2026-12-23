import '../models/repeat.dart' show dayKey;
import '../models/task.dart';

/// ⏱ 집중 시간: 할 일 하나를 골라 정한 시간만큼. 시간은 "끝나는 시각"으로 셈해서 앱이 꺼져 있어도 어긋나지 않는다.
/// 지금 재는 것은 이 기기에만(`AppStore.focus`), 쌓인 시간은 할 일의 `focusLog`로 동기화. 화면은 `lib/screens/focus_screen.dart`
class FocusSession {
  const FocusSession({required this.taskId, required this.minutes, this.endsAt, this.left, this.rest = false});

  final String taskId;
  final int minutes;

  /// 도는 중이면 끝나는 시각, 멈춰 있으면 null
  final DateTime? endsAt;

  /// 멈춰 있을 때 남은 시간
  final Duration? left;

  /// 쉬는 시간 (쌓지 않는다)
  final bool rest;

  bool get paused => endsAt == null;
  Duration get total => Duration(minutes: minutes);

  Duration remaining(DateTime now) {
    final r = endsAt?.difference(now) ?? left ?? Duration.zero;
    return r.isNegative ? Duration.zero : (r > total ? total : r);
  }

  bool isOver(DateTime now) => endsAt != null && !endsAt!.isAfter(now);

  /// 지금까지 채운 분 (1분이 안 되면 0)
  int spent(DateTime now) => (total - remaining(now)).inMinutes;

  FocusSession pause(DateTime now) => paused ? this : FocusSession(taskId: taskId, minutes: minutes, left: remaining(now), rest: rest);
  FocusSession resume(DateTime now) => paused ? FocusSession(taskId: taskId, minutes: minutes, endsAt: now.add(remaining(now)), rest: rest) : this;

  Map<String, dynamic> toJson() => {
        'taskId': taskId,
        'minutes': minutes,
        if (endsAt != null) 'endsAt': endsAt!.toIso8601String(),
        if (left != null) 'left': left!.inSeconds,
        if (rest) 'rest': true,
      };

  /// 모양이 이상하면 null (없던 일로)
  static FocusSession? fromJson(Object? j) {
    if (j is! Map || j['taskId'] is! String || j['minutes'] is! int) return null;
    final ends = DateTime.tryParse('${j['endsAt']}');
    final left = j['left'] is int ? Duration(seconds: j['left'] as int) : null;
    if (ends == null && left == null) return null;
    return FocusSession(taskId: j['taskId'] as String, minutes: j['minutes'] as int, endsAt: ends, left: left, rest: j['rest'] == true);
  }
}

/// 75 → '1시간 15분'
String minutesLabel(int m) => m < 60 ? '$m분' : (m % 60 == 0 ? '${m ~/ 60}시간' : '${m ~/ 60}시간 ${m % 60}분');

/// 남은 시간 '24:59'. 0이 되기 전까지는 00:00을 안 보이게 올림
String clockLabel(Duration d) {
  final s = (d.inMilliseconds / 1000).ceil();
  return '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}

/// 날짜('YYYY-MM-DD') → 그날 집중한 분 (모든 할 일)
Map<String, int> focusByDay(Iterable<Task> tasks) {
  final out = <String, int>{};
  for (final t in tasks) {
    for (final e in t.focusLog.entries) {
      out[e.key] = (out[e.key] ?? 0) + e.value;
    }
  }
  return out;
}

/// 날마다 끝낸 할 일 수
Map<String, int> doneByDay(Iterable<Task> tasks) {
  final out = <String, int>{};
  for (final t in tasks) {
    for (final d in t.doneLog) {
      out[d] = (out[d] ?? 0) + 1;
    }
  }
  return out;
}

/// 며칠째 이어지고 있는지. 오늘 아직 없으면 어제까지로 센다 (하루가 안 끝났으니 끊긴 게 아니다)
int streak(Set<String> days, DateTime now) {
  var d = DateTime(now.year, now.month, now.day);
  if (!days.contains(dayKey(d))) d = DateTime(d.year, d.month, d.day - 1);
  var n = 0;
  while (days.contains(dayKey(d))) {
    n++;
    d = DateTime(d.year, d.month, d.day - 1);
  }
  return n;
}

/// 달력 칸 진하기 0~4: 끝낸 할 일 1개 = 1점, 집중 30분 = 1점
int dayLevel(int done, int minutes) => (done + (minutes / 30).ceil()).clamp(0, 4);
