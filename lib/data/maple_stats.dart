import '../models/game.dart';
import '../models/maple_character.dart';
import 'app_store.dart';

/// 누가 벌었는지 모르는 예전 수익
const unknownEarner = '예전 기록';
const noChar = '캐릭터 미지정';

Map<String, Chore> _byId(Game g) => {for (final c in g.chores) c.id: c};

bool _monthly(Game g, DoneMark m, Chore? c) => m.week!.startsWith('M') || (c != null && g.isMonthly(c));

/// 주(또는 월 'M2026-12') → 캐릭터 → 메소. 합계는 [Game.weekIncome]·[Game.crystalMonthly]에서
/// 비활성화한 캐릭터 것을 뺀 값
Map<String, Map<String, int>> incomeByChar(AppStore store, Game g, DateTime now, {bool monthly = false}) {
  final byId = _byId(g);
  final current = monthly ? g.monthKey(now) : g.weekKey(now);
  final out = <String, Map<String, int>>{};
  void add(String key, String who, int v) {
    final m = out.putIfAbsent(key, () => {});
    m[who] = (m[who] ?? 0) + v;
  }

  for (final m in store.marks.values) {
    if (m.gameId != g.id || m.week == null || m.income == null) continue;
    final c = byId[m.choreId];
    if (_monthly(g, m, c) != monthly) continue;
    final key = monthly ? g.monthKey(m.at) : m.week!;
    if (key != current) add(key, c?.charName ?? m.who ?? (c == null ? unknownEarner : noChar), m.income!);
  }
  // 이번 주기는 앱 합계처럼 지금 고른 보스로 계산한다
  for (final c in g.chores) {
    if (c.isBoss && g.isMonthly(c) == monthly && g.isChoreDone(c, now)) add(current, c.charName ?? noChar, g.bossIncome(c));
  }
  for (final e in (monthly ? g.crystalMonthly : g.weekIncome).entries) {
    final rest = e.value - (out[e.key]?.values.fold<int>(0, (a, b) => a + b) ?? 0);
    if (rest > 0) add(e.key, unknownEarner, rest);
  }
  for (final m in out.values) {
    m.removeWhere((who, _) => g.offNames.contains(who));
  }
  return out;
}

/// [incomeByChar]를 주(월)마다 더한 것
Map<String, int> incomeTotals(AppStore store, Game g, DateTime now, {bool monthly = false}) => {
      for (final e in incomeByChar(store, g, now, monthly: monthly).entries)
        if (e.value.isNotEmpty) e.key: e.value.values.fold(0, (a, b) => a + b),
    };

/// 메이플 통계 숫자. [who]가 null이면 캐릭터 전체
class MapleIncome {
  MapleIncome(AppStore store, this.g, this.now, {this.who})
      : _weeks = incomeByChar(store, g, now),
        _months = incomeByChar(store, g, now, monthly: true);

  final Game g;
  final DateTime now;
  final String? who;
  final Map<String, Map<String, int>> _weeks, _months;

  int _sum(Map<String, int>? m) => m == null ? 0 : (who == null ? m.values.fold(0, (a, b) => a + b) : m[who] ?? 0);

  /// 최근 [n]주 시작일 (이번 주가 마지막)
  List<DateTime> weekStarts([int n = 12]) {
    final s = g.periodStart(ChorePeriod.weekly, now);
    return [for (var k = n - 1; k >= 0; k--) DateTime(s.year, s.month, s.day - 7 * k)];
  }

  static String key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// 그 주 캐릭터별 수익 ([who]가 있으면 그 캐릭터만)
  Map<String, int> week(DateTime start) => {
        for (final e in (_weeks[key(start)] ?? const <String, int>{}).entries)
          if (e.value > 0 && (who == null || e.key == who)) e.key: e.value,
      };

  int weekTotal(DateTime start) => _sum(_weeks[key(start)]);

  /// 그달 수익: 그달에 시작한 주 + 월간 보스 ([back]달 전)
  int month([int back = 0]) {
    final ym = key(DateTime(now.year, now.month - back)).substring(0, 7);
    return _weeks.entries.where((e) => e.key.startsWith(ym)).fold<int>(0, (a, e) => a + _sum(e.value)) + _sum(_months['M$ym']);
  }

  int get total => [..._weeks.values, ..._months.values].fold(0, (a, m) => a + _sum(m));

  /// 수익이 있던 지난 주들 (이번 주는 아직 안 끝나서 뺌)
  List<int> get _past => [
        for (final e in _weeks.entries)
          if (e.key.compareTo(g.weekKey(now)) < 0 && _sum(e.value) > 0) _sum(e.value),
      ];

  int? get weekAverage => _past.isEmpty ? null : _past.reduce((a, b) => a + b) ~/ _past.length;

  int get bestWeek => _weeks.values.map(_sum).fold(0, (a, b) => a > b ? a : b);

  /// 최근 12주에 많이 번 캐릭터 순. 색은 이 화면에서 늘 같게 [colorSlots]로 정한다
  List<String> earners() {
    final t = <String, int>{};
    for (final w in weekStarts()) {
      for (final e in (_weeks[key(w)] ?? const <String, int>{}).entries) {
        if (e.value > 0) t[e.key] = (t[e.key] ?? 0) + e.value;
      }
    }
    return t.keys.toList()..sort((a, b) => t[b]!.compareTo(t[a]!));
  }
}

/// 캐릭터 → 색 번호 (많이 번 다섯까지, 나머지는 회색). 필터를 바꿔도 색이 안 바뀌게 전체 기준으로 부른다
Map<String, int> colorSlots(List<String> earners) {
  final top = earners.where((n) => n != unknownEarner && n != noChar).take(5).toList()..sort();
  return {for (final (i, n) in top.indexed) n: i};
}

/// 최근 [weeks]주 보스별 수익 (많은 순): (보스 이름, 메소, 잡은 횟수). 월간 보스도 포함
List<(String, int, int)> incomeByBoss(AppStore store, Game g, DateTime now, {String? who, int weeks = 12}) {
  final byId = _byId(g);
  final s = g.periodStart(ChorePeriod.weekly, now);
  final from = DateTime(s.year, s.month, s.day - 7 * (weeks - 1), s.hour);
  final sum = <String, (int, int)>{};
  for (final m in store.marks.values) {
    final c = byId[m.choreId];
    if (m.gameId != g.id || m.income == null || c == null || !c.isBoss || m.at.isBefore(from)) continue;
    if (who != null ? c.charName != who : g.offNames.contains(c.charName)) continue;
    final old = sum[c.title] ?? (0, 0);
    sum[c.title] = (old.$1 + m.income!, old.$2 + 1);
  }
  return [for (final e in sum.entries) (e.key, e.value.$1, e.value.$2)]..sort((a, b) => b.$2.compareTo(a.$2));
}

/// 최근 [days]일 동안 오른 레벨 (기록이 이틀 이상일 때만)
double? levelGain(MapleCharacter c, DateTime now, int days) {
  final from = DateTime(now.year, now.month, now.day - days);
  final h = c.history.where((x) => !DateTime.parse(x.date).isBefore(from)).toList();
  return h.length < 2 ? null : h.last.levelProgress - h.first.levelProgress;
}
