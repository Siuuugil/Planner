import '../models/game.dart';
import 'maple_service.dart' show NexonEvent;

/// 이벤트 종류. 제목의 말로 어림한 것이라, 틀려도 되게 지우지 않고 접어 두기만 한다
enum EventKind {
  /// 할 게 있음
  todo,

  /// 켜 두면 끝 (버닝, 링크…)
  auto,

  /// 사는 것과 홍보
  buy,
}

const _buyWords = [
  '옥션', '익스프레스', '기프트샵', 'PC방', '카드', '사우나', '캐시', '패키지', '할인', '프로모션', '굿즈', '마일리지', '뷰티', '로얄', '쿠폰', '제휴', '사전예약', //
];
const _autoWords = ['버닝', '링크', '아티팩트', '월드', '출격', '핫타임', '경험치 2배', '점핑', '서버'];

EventKind eventKind(String title) {
  if (_buyWords.any(title.contains)) return EventKind.buy;
  if (_autoWords.any(title.contains)) return EventKind.auto;
  return EventKind.todo;
}

/// 같은 날 끝나는 이벤트 묶음
class EndGroup {
  EndGroup(this.day, this.todo, this.rest);

  final DateTime day;

  /// 할 게 있는 것, 접어 둔 것
  final List<NexonEvent> todo, rest;

  /// 접었을 때 보이는 것: 챙기는 것은 모두, 모자라면 둘까지
  List<NexonEvent> shown(bool Function(NexonEvent) starred) {
    final mine = todo.where(starred).toList();
    return [...mine, ...todo.where((e) => !starred(e))].take(mine.length > 2 ? mine.length : 2).toList();
  }

  int get length => todo.length + rest.length;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// 끝나는 날 순서로 묶는다
List<EndGroup> groupByEnd(Iterable<NexonEvent> events) {
  final by = <DateTime, List<NexonEvent>>{};
  for (final e in events) {
    if (e.end != null) (by[_day(e.end!)] ??= []).add(e);
  }
  final days = by.keys.toList()..sort();
  return [
    for (final d in days)
      EndGroup(
        d,
        [for (final e in by[d]!) if (eventKind(e.title) == EventKind.todo) e],
        [for (final e in by[d]!) if (eventKind(e.title) != EventKind.todo) e],
      ),
  ];
}

/// 새로 받은 목록(넥슨은 최신 20개만 준다)에 전에 본 것 가운데 아직 안 끝난 것을 더한다
List<NexonEvent> mergeEvents(List<NexonEvent> fresh, List<NexonEvent> known, DateTime now) {
  final ids = {for (final e in fresh) e.id};
  return [
    ...fresh,
    for (final e in known)
      if (e.id.isNotEmpty && !ids.contains(e.id) && e.end != null && e.end!.isAfter(now)) e,
  ]..sort((a, b) => (a.end ?? DateTime(2100)).compareTo(b.end ?? DateTime(2100)));
}

/// 별을 켜고 끈다. 끝난 지 한 달 넘은 별은 치운다. commit은 부르는 쪽에서
void toggleStar(Game g, NexonEvent e, DateTime now) {
  g.mapleRev = 1;
  g.stars.removeWhere((_, s) => s.end.isBefore(now.subtract(const Duration(days: 30))));
  if (g.stars.remove(e.id) == null && e.end != null) g.stars[e.id] = EventStar(e.title, e.end!);
}

/// [day]에 끝나는 챙기는 이벤트
List<(String, EventStar)> starsEndingOn(Game? g, DateTime day) => [
      for (final e in (g?.stars ?? const <String, EventStar>{}).entries)
        if (_day(e.value.end) == _day(day)) (e.key, e.value),
    ];
