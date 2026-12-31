import 'dart:math' as math;

import 'upgrade_log.dart';

/// 강화 손익: 쓴 메소를 '같은 조건으로 했을 때의 기대값'과 견준다.
///
/// 확률은 넥슨 공지와 유저 자료 세 곳이 같은 값(2025-03 개편, 스타캐치 상시 반영)이고, 흔적 복구 메소의 배수는
/// 유저가 정리한 어림값이다. **손으로 바꾸는 표**: [_up] [_boom] [_recover] [resetUps].

const _up = [
  99.75, 94.5, 89.25, 89.25, 84, 78.75, 73.5, 68.25, 63, 57.75, 52.5, 47.25, 42, 36.75, 31.5, //
  31.5, 31.5, 15.75, 15.75, 15.75, 31.5, 15.75, 15.75, 10.5, 10.5, 10.5, 7.35, 5.25, 3.15, 1.05,
];
const _boom = [2.055, 2.055, 6.74, 6.74, 8.425, 10.275, 12.6375, 16.85, 17.9, 17.9, 17.9, 18.53, 18.95, 19.37, 19.79];

/// 15~22성에서 터진 뒤 흔적을 원래 별로 복구하는 메소 (그 별 강화 한 번 값의 배수)
const _recover = [6.08, 12.46, 13.52, 12.4, 11.49, 79.0, 54.7, 127.4];

/// 메소 재설정으로 등급이 오를 확률과 보장 횟수 (레어 → 에픽 → 유니크 → 레전드리, 넥슨 공식)
const resetUps = [(0.15, 10), (0.035, 42), (0.014, 107)];
const additionalUps = [(0.02381, 62), (0.009804, 152), (0.007, 214)];

const maxStar = 30;

/// 강화할 때의 조건
class StarRule {
  const StarRule({this.discount = 0, this.lessBoom = 0, this.recoverOff = 0, this.guard = false});

  final double discount, lessBoom, recoverOff;
  final bool guard;

  static const plain = StarRule();

  /// 샤이닝 스타포스: 비용 30%, 21성까지 파괴 확률 30%, 복구 메소 20% 줄어든다
  static const shining = StarRule(discount: 0.3, lessBoom: 0.3, recoverOff: 0.2);

  factory StarRule.of(UpgradeLog l) =>
      StarRule(discount: l.discount, lessBoom: l.lessBoom, recoverOff: l.recoverOff, guard: l.guard);

  double up(int star) => _up[star] / 100;
  double boom(int star) =>
      star < 15 || (guard && star <= 17) ? 0 : _boom[star - 15] / 100 * (star <= 21 ? 1 - lessBoom : 1);
  int cost(int level, int star) => starCost(level, star, discount: discount, guard: guard);
  int recover(int level, int star) => (starRecover(level, star) * (1 - recoverOff)).round();

  @override
  bool operator ==(Object other) =>
      other is StarRule &&
      other.discount == discount &&
      other.lessBoom == lessBoom &&
      other.recoverOff == recoverOff &&
      other.guard == guard;

  @override
  int get hashCode => Object.hash(discount, lessBoom, recoverOff, guard);
}

/// 흔적을 원래 별로 복구하면 돌아가는 별 (23성부터는 22성)
int starBack(int star) => math.min(star, 22);

int starRecover(int level, int star) =>
    star < 15 ? 0 : (starCost(level, starBack(star)) * _recover[starBack(star) - 15]).round();

/// 아스트라 보조무기를 원래 별로 복구할 때 더 내는 메소 (넥슨 2026-03-19 공지, 이벤트 할인 없음)
int astraExtra(int star) => switch (starBack(star)) { < 19 => 0, < 21 => 1000000000, 21 => 2000000000, _ => 3000000000 };

/// 원래 별로 복구할 때 드는 같은 장비 수
int recoverSpares(int star, {bool astra = false}) => astra ? 1 : switch (starBack(star)) { < 19 => 1, < 21 => 2, 21 => 3, _ => 4 };

/// 별마다 다음 별까지 가는 데 드는 평균 메소와 파괴 횟수. 터지면 별마다 흔적 복구와 12성부터 다시 올리기 가운데 싼 쪽으로
/// 한다. [low]를 주면 한 가지로만 하고, [spare]는 터질 때마다 드는 장비값이다
class StarPlan {
  StarPlan(this.level, int top, StarRule Function(int star) ruleOf, {bool? low, double spare = 0, this.astra = false}) {
    for (var s = 0; s < top; s++) {
      final r = rules[s] = ruleOf(s), b = r.boom(s);
      (double, double) from(int back, double fix) => (fix + _sum(meso, back, s), 1 + _sum(boom, back, s));
      final a = from(starBack(s), fix(s)), z = from(math.min(s, 12), 0);
      final useLow = s >= 15 && (low ?? z.$1 + z.$2 * spare < a.$1 + a.$2 * spare);
      lows.add(useLow);
      final (again, booms) = useLow ? z : a;
      // 한 번 해서 오르거나, 그대로거나, 터져서 되돌아왔다가 다시 여기로: E = 비용 + (1-오름)·E + 터짐·되돌아오는 값
      meso.add((r.cost(level, s) + (b > 0 ? b * again : 0)) / r.up(s));
      boom.add(b * booms / r.up(s));
    }
  }

  final int level;
  final bool astra;
  final Map<int, StarRule> rules = {};

  /// 이 별에서 터졌을 때 원래 별로 복구하는 메소
  double fix(int star) => (rules[star]!.recover(level, star) + (astra ? astraExtra(star) : 0)).toDouble();

  /// 이 별에서 터지면 12성부터 다시 올리는지
  final List<bool> lows = [];
  int back(int star) => lows[star] ? 12 : starBack(star);

  final List<double> meso = [], boom = [];

  double mesoOf(int from, int to) => _sum(meso, from, to);
  double boomOf(int from, int to) => _sum(boom, from, to);
  static double _sum(List<double> l, int from, int to) {
    var t = 0.0;
    for (var k = from; k < to; k++) {
      t += l[k];
    }
    return t;
  }

  /// 한 번 돌려 본 결과 (메소, 파괴)
  (double, int) roll(int from, int to, math.Random r) {
    var s = from, spent = 0.0, booms = 0;
    while (s < to) {
      final rule = rules[s]!, x = r.nextDouble(), up = rule.up(s);
      spent += rule.cost(level, s);
      if (x < up) {
        s++;
      } else if (x < up + rule.boom(s)) {
        booms++;
        if (!lows[s]) spent += fix(s);
        s = back(s);
      }
    }
    return (spent, booms);
  }
}

/// 보장 [cap]번, 이미 [done]번 실패했을 때 오를 때까지의 평균 횟수
double triesToUp(double p, int cap, [int done = 0]) {
  final left = math.max(1, cap - done);
  return p >= 1 ? 1 : (1 - math.pow(1 - p, left)) / p;
}

/// 레어에서 [grade]까지 재설정으로 올리는 평균 메소
double gradeMeso(int level, String grade, {bool additional = false, bool miracle = false}) {
  const names = ['레어', '에픽', '유니크'];
  final ups = additional ? additionalUps : resetUps;
  var t = 0.0;
  for (var g = 0; g < UpgradeLog.rankOf(grade) - 1; g++) {
    t += triesToUp(math.min(1, ups[g].$1 * (miracle ? 2 : 1)), ups[g].$2) * resetCost(level, names[g], additional: additional);
  }
  return t;
}

/// 이어진 강화 한 줄기: 어디서 시작해 어디까지 노렸고 지금 어디인지
class _Run {
  _Run(this.start) : cur = start;

  final int start;

  /// 지금 별이나 등급. 터진 채면 [broken]에 터진 별
  int cur;
  int? broken;
  int goal = 0;
  int fails = 0;
  final List<UpgradeLog> logs = [];

  /// 원래 별로 복구한 것 (터진 기록)
  final List<UpgradeLog> direct = [];
}

/// 장비 하나에 한 스타포스·잠재·에디셔널의 손익
class LuckItem {
  LuckItem._(this.item, this.kind, this.logs);

  final String item;
  final UpgradeKind kind;

  /// 시간순. 운에서 뺀 것도 들어 있다
  final List<UpgradeLog> logs;

  /// 기대값을 계산한 횟수
  int counted = 0;

  /// 쓴 메소, 여기까지 오는 데 보통 드는 메소, 그 가운데 복구에 쓴 것
  double spent = 0, expected = 0, recovered = 0;

  /// 터져서 잃은 별을 되돌리는 데 드는 값. 아직 안 쓴 메소라 [spent]와 따로 두지만 손해에는 들어간다
  double lost = 0;

  /// 복구하는 데 쓴 같은 장비 수
  int spares = 0;

  /// 보통 이만큼 터진다
  double expectedBooms = 0;

  /// 샤타포스로 아낀 메소
  double saved = 0;
  int rebuy = 0;

  /// 레전드리에서 옵션을 고르느라 돌린 횟수와 메소. 목표를 몰라 운에서 뺀다
  int rolling = 0, rollingMeso = 0;

  /// 목표까지 더 들 값까지 넣은 내 결과와, 똑같이 한 번 돌려 본 결과
  double _mine = 0, _steps = 0;
  final List<double Function(math.Random)> _rolls = [];

  int get tries => logs.length;
  int get booms => logs.where((l) => l.boom).length;
  int get shines => logs.where((l) => l.shine).length;
  int get miracles => logs.where((l) => l.miracle).length;

  /// 0보다 크면 이득
  double get net => expected - spent - lost;
  double? get rate => expected > 0 ? net / expected : null;

  /// 앞뒤가 달라진 것: '17 → 22성', '유니크 → 레전드리'
  String? get change {
    if (kind == UpgradeKind.star) {
      final a = logs.first.from!, b = logs.last.boom ? null : logs.last.to;
      return b == null || b <= a ? null : '$a → $b성';
    }
    final a = logs.first.fromGrade, b = logs.last.toGrade;
    return a == null || b == null || UpgradeLog.rankOf(b) <= UpgradeLog.rankOf(a) ? null : '$a → $b';
  }

  String get kindName =>
      switch (kind) { UpgradeKind.star => '스타포스', UpgradeKind.potential => '잠재', UpgradeKind.additional => '에디셔널' };

  String get detail => ['$kindName $tries번', ?change, if (booms > 0) '파괴 $booms번'].join(' · ');

  /// 별마다 (별, 시도, 파괴)
  List<(int, int, int)> get byStar {
    final m = <int, (int, int)>{};
    for (final l in logs) {
      final (a, b) = m[l.from!] ?? (0, 0);
      m[l.from!] = (a + 1, b + (l.boom ? 1 : 0));
    }
    return [for (final k in m.keys.toList()..sort()) (k, m[k]!.$1, m[k]!.$2)];
  }

  /// 상위 몇 % (이 장비만)
  late final int? top = UpgradeLuck._top([this]).$1;
}

/// 한 달의 손익
class UpgradeLuck {
  UpgradeLuck(Iterable<UpgradeLog> all, DateTime month, {required int Function(String item) levelOf, int Function(String item)? rebuyOf}) {
    final by = <(String, UpgradeKind, bool), List<UpgradeLog>>{};
    for (final l in all.where((l) => l.at.year == month.year && l.at.month == month.month).toList()
      ..sort((a, b) => a.at.compareTo(b.at))) {
      (by[(l.item, l.kind, l.cube)] ??= []).add(l);
    }
    for (final e in by.entries) {
      final i = LuckItem._(e.key.$1, e.key.$2, e.value);
      final level = [for (final l in e.value) l.level, levelOf(i.item)].reduce(math.max);
      if (level > 0 && !e.key.$3) {
        i.kind == UpgradeKind.star ? _stars(i, level, rebuyOf?.call(i.item) ?? 0) : _grades(i, level);
      }
      (i.counted > 0 ? items : skipped).add(i);
    }
    items.sort((a, b) => b.spent.compareTo(a.spent));
    skipped.sort((a, b) => b.tries.compareTo(a.tries));
  }

  /// 손익을 센 것 (많이 쓴 순), 횟수만 보여 줄 것 (큐브 · 레전드리 옵션 고르기 · 레벨을 모르는 장비)
  final List<LuckItem> items = [], skipped = [];

  double get spent => items.fold(0, (a, i) => a + i.spent);
  double get expected => items.fold(0, (a, i) => a + i.expected);
  double get recovered => items.fold(0, (a, i) => a + i.recovered);
  double get saved => items.fold(0, (a, i) => a + i.saved);
  int get rollingMeso => [...items, ...skipped].fold(0, (a, i) => a + i.rollingMeso);
  double get lost => items.fold(0, (a, i) => a + i.lost);
  double get net => expected - spent - lost;
  double? get rate => expected > 0 ? net / expected : null;
  Iterable<LuckItem> of(UpgradeKind k) => [...items, ...skipped].where((i) => i.kind == k);

  /// (상위 몇 %, 돌려 본 횟수). 셀 것이 없으면 null
  late final (int?, int) top = _top(items);

  static (int?, int) _top(List<LuckItem> items) {
    if (items.isEmpty) return (null, 0);
    // shortcut: 한 화면에서 바로 계산한다. 강화를 수천 번 한 달은 돌려 보는 횟수를 줄이고, 줄인 횟수를 화면에 적는다
    final steps = items.fold(0.0, (a, i) => a + i._steps);
    final n = (10000000 / math.max(1, steps)).floor().clamp(500, 10000);
    final mine = items.fold(0.0, (a, i) => a + i._mine), r = math.Random(20261231);
    final rolls = [for (final i in items) ...i._rolls];
    var luckier = 0;
    for (var k = 0; k < n; k++) {
      var t = 0.0;
      for (final f in rolls) {
        t += f(r);
      }
      if (t < mine) luckier++;
    }
    return ((luckier / n * 100).ceil().clamp(1, 99), n);
  }

  static void _stars(LuckItem i, int level, int rebuy) {
    // 같은 이름의 장비가 여러 개일 수 있어서, 앞 기록과 이어지는 것끼리 한 줄기로 묶는다
    final runs = <_Run>[], astra = i.item.startsWith('아스트라');
    for (final l in i.logs) {
      final from = l.from!;
      if (from >= maxStar) continue;
      var run = runs.reversed
          .where((r) =>
              r.logs.last.char == l.char && (r.broken == null ? r.cur == from : from == 12 || from == starBack(r.broken!)))
          .firstOrNull;
      if (run == null) {
        runs.add(run = _Run(from));
      } else if (run.broken != null) {
        i.spares += from == 12 ? 1 : recoverSpares(run.broken!, astra: astra);
        if (from != 12) run.direct.add(run.logs.last);
      }
      run
        ..logs.add(l)
        ..broken = l.boom ? from : null
        ..cur = l.boom ? from : l.to!
        ..goal = math.max(run.goal, from + 1);
    }
    final booms = i.booms;
    i.rebuy = booms > 0 ? rebuy : 0;
    final each = booms > 0 ? rebuy / booms : 0.0;
    for (final run in runs) {
      final ruleAt = <int, StarRule>{};
      for (final s in {for (final l in run.logs) l.from!}) {
        ruleAt[s] = _most([for (final l in run.logs) if (l.from == s) StarRule.of(l)])!;
      }
      final usual = _most([for (final l in run.logs) StarRule.of(l)])!;
      StarRule ruleOf(int s) => ruleAt[s] ?? usual;
      final plan = StarPlan(level, run.goal, ruleOf, spare: each, astra: astra);
      var paid = 0.0;
      for (final l in run.logs) {
        paid += StarRule.of(l).cost(level, l.from!);
        i.saved += StarRule(guard: l.guard).cost(level, l.from!) - StarRule.of(l).cost(level, l.from!);
      }
      for (final l in run.direct) {
        final more = astra ? astraExtra(l.from!) : 0, v = StarRule.of(l).recover(level, l.from!) + more;
        paid += v;
        i.recovered += v;
        i.saved += starRecover(level, l.from!) + more - v;
      }
      // 아직 목표 별에 못 갔으면 남은 길의 평균을 양쪽에서 같이 본다
      final at = run.broken == null ? run.cur : plan.back(run.broken!);
      final fix = run.broken == null || plan.lows[run.broken!] ? 0.0 : plan.fix(run.broken!);
      final left = fix + plan.mesoOf(at, run.goal), leftBooms = plan.boomOf(at, run.goal);
      final all = plan.mesoOf(run.start, run.goal), allBooms = plan.boomOf(run.start, run.goal);
      // 시작한 때보다 갈 길이 멀어졌으면 그만큼 잃은 것이다
      final gone = all - left + (allBooms - leftBooms) * each;
      i
        ..counted += run.logs.length
        ..spent += paid
        ..expected += math.max(0, gone)
        ..lost += math.max(0, -gone)
        ..expectedBooms += math.max(0, allBooms - leftBooms)
        .._mine += paid + left + leftBooms * each
        .._steps += _tries(plan, run.start, run.goal)
        .._rolls.add((r) {
          final (m, b) = plan.roll(run.start, run.goal, r);
          return m + b * each;
        });
    }
    i
      ..spent += i.rebuy
      .._mine += i.rebuy;
  }

  static double _tries(StarPlan p, int from, int to) {
    final t = <double>[];
    for (var s = 0; s < to; s++) {
      final r = p.rules[s]!;
      t.add((1 + r.boom(s) * StarPlan._sum(t, p.back(s), s)) / r.up(s));
    }
    return StarPlan._sum(t, from, to);
  }

  static void _grades(LuckItem i, int level) {
    final add = i.kind == UpgradeKind.additional, ups = add ? additionalUps : resetUps;
    const names = ['', '레어', '에픽', '유니크'];
    final runs = <_Run>[];
    for (final l in i.logs) {
      final from = UpgradeLog.rankOf(l.fromGrade);
      if (from == 4) {
        i
          ..rolling += 1
          ..rollingMeso += resetCost(level, l.fromGrade, additional: add);
      }
      if (from < 1 || from > 3) continue;
      var run = runs.reversed.where((r) => r.logs.last.char == l.char && r.cur == from).firstOrNull;
      if (run == null) runs.add(run = _Run(from));
      run
        ..logs.add(l)
        ..goal = math.max(run.goal, from + 1)
        ..fails = l.gradeUp ? 0 : run.fails + 1
        ..cur = l.gradeUp ? UpgradeLog.rankOf(l.toGrade) : from;
    }
    for (final run in runs) {
      final lucky = {
        for (var g = run.start; g < run.goal; g++)
          g: _most([for (final l in run.logs) if (UpgradeLog.rankOf(l.fromGrade) == g) l.miracle]) ?? _most([for (final l in run.logs) l.miracle])!,
      };
      double p(int g) => math.min(1, ups[g - 1].$1 * (lucky[g]! ? 2 : 1));
      double unit(int g) => resetCost(level, names[g], additional: add).toDouble();
      double way(int from, int done) {
        var t = 0.0;
        for (var g = from; g < run.goal; g++) {
          t += triesToUp(p(g), ups[g - 1].$2, g == from ? done : 0) * unit(g);
        }
        return t;
      }

      final paid = run.logs.fold(0.0, (a, l) => a + unit(UpgradeLog.rankOf(l.fromGrade)));
      final left = way(run.cur, run.fails), all = way(run.start, 0);
      i
        ..counted += run.logs.length
        ..spent += paid
        ..expected += math.max(0, all - left)
        .._mine += paid + left
        .._steps += [for (var g = run.start; g < run.goal; g++) triesToUp(p(g), ups[g - 1].$2)].fold(0, (a, b) => a + b)
        .._rolls.add((r) {
          var t = 0.0;
          for (var g = run.start; g < run.goal; g++) {
            var n = 1;
            while (n < ups[g - 1].$2 && r.nextDouble() >= p(g)) {
              n++;
            }
            t += n * unit(g);
          }
          return t;
        });
    }
  }
}

/// 가장 많은 것 (빈 목록이면 null)
T? _most<T>(List<T> l) {
  final n = <T, int>{};
  for (final x in l) {
    n[x] = (n[x] ?? 0) + 1;
  }
  return n.entries.fold<MapEntry<T, int>?>(null, (a, e) => a == null || e.value > a.value ? e : a)?.key;
}
