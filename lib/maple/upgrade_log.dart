import 'dart:math' as math;

import '../models/maple_character.dart';

/// 넥슨에 남은 내 강화 기록 (스타포스 · 잠재 재설정 · 큐브).
/// 기록에는 쓴 메소가 없어서, 메소는 시도마다 비용표를 곱한 **어림값**이다 (이벤트 할인은 기록에 있는 것만 뺀다. MVP·PC방 할인은 모른다).

enum UpgradeKind { star, potential, additional }

class UpgradeLog {
  const UpgradeLog({
    required this.id,
    required this.at,
    required this.char,
    required this.item,
    required this.kind,
    this.from,
    this.to,
    this.fromGrade,
    this.toGrade,
    this.boom = false,
    this.level = 0,
    this.discount = 0,
    this.guard = false,
    this.cube = false,
    this.lessBoom = 0,
    this.recoverOff = 0,
    this.miracle = false,
  });

  final String id;

  /// 한국 시간 (벽시계 그대로)
  final DateTime at;
  final String char;
  final String item;
  final UpgradeKind kind;

  /// 스타포스
  final int? from, to;

  /// 잠재 등급
  final String? fromGrade, toGrade;

  /// 파괴됨
  final bool boom;

  /// 장비 레벨 (스타포스 기록에는 없어서 0)
  final int level;

  /// 비용 할인율 0~1 (스타포스 이벤트), 파괴 방지 사용
  final double discount;
  final bool guard;

  /// 큐브를 쓴 것 (메소가 안 든다)
  final bool cube;

  /// 샤타포스: 파괴 확률이 줄어든 비율, 흔적 복구 메소 할인율 0~1
  final double lessBoom, recoverOff;

  /// 미라클 타임 (잠재 등급 상승 확률 2배)
  final bool miracle;

  /// 스타포스 이벤트를 받은 것
  bool get shine => discount > 0 || lessBoom > 0;

  String get date => '${at.year}-${at.month.toString().padLeft(2, '0')}-${at.day.toString().padLeft(2, '0')}';
  String get id2 => id.isEmpty ? '$at|$item|$from|$to' : id;

  bool get gradeUp => rankOf(toGrade) > rankOf(fromGrade) && fromGrade != null;
  bool get starUp => kind == UpgradeKind.star && !boom && (to ?? 0) > (from ?? 0);

  static int rankOf(String? g) => const {'레어': 1, '에픽': 2, '유니크': 3, '레전드리': 4}[g] ?? 0;

  static DateTime? _time(Object? v) {
    // '2026-12-16T21:03+09:00' → 한국 벽시계 그대로
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?').firstMatch('${v ?? ''}');
    if (m == null) return null;
    int n(int i) => int.parse(m[i] ?? '0');
    return DateTime(n(1), n(2), n(3), n(4), n(5));
  }

  static double _rate(Object? v) {
    final n = double.tryParse('${v ?? ''}'.replaceAll('%', '').trim()) ?? 0;
    return (n > 1 ? n / 100 : n).clamp(0, 0.9).toDouble();
  }

  static UpgradeLog? starforce(Map j) {
    final at = _time(j['date_create']);
    final from = (j['before_starforce_count'] as num?)?.toInt(), to = (j['after_starforce_count'] as num?)?.toInt();
    final item = '${j['target_item'] ?? ''}';
    if (at == null || from == null || to == null || item.isEmpty) return null;
    var off = 0.0, less = 0.0, recover = 0.0;
    for (final e in (j['starforce_event_list'] as List? ?? []).whereType<Map>()) {
      final range = {for (final m in RegExp(r'\d+').allMatches('${e['starforce_event_range'] ?? ''}')) int.parse(m[0]!)};
      if (range.isNotEmpty && !range.contains(from)) continue;
      off = math.max(off, _rate(e['cost_discount_rate']));
      less = math.max(less, _rate(e['destroy_decrease_rate']));
      recover = math.max(recover, _rate(e['recovery_cost_discount_rate']));
    }
    final guard = '${j['destroy_defence'] ?? ''}'.replaceAll(' ', '');
    return UpgradeLog(
      id: '${j['id'] ?? ''}',
      at: at,
      char: '${j['character_name'] ?? ''}',
      item: item,
      kind: UpgradeKind.star,
      from: from,
      to: to,
      boom: '${j['item_upgrade_result'] ?? ''}'.contains('파괴'),
      discount: off,
      guard: guard.contains('적용') && !guard.contains('미적용'),
      lessBoom: less,
      recoverOff: recover,
    );
  }

  /// 잠재 재설정, 또는 [cube]면 큐브
  static UpgradeLog? potential(Map j, {bool cube = false}) {
    final at = _time(j['date_create']);
    final item = '${j['target_item'] ?? ''}';
    if (at == null || item.isEmpty) return null;
    final type = '${j[cube ? 'cube_type' : 'potential_type'] ?? ''}';
    final add = type.contains('에디셔널') || type.toLowerCase().contains('additional');
    String? grade(String key, String now) {
      final l = (j[key] as List? ?? []).whereType<Map>();
      final g = '${l.firstOrNull?['grade'] ?? j[now] ?? ''}'.trim();
      return g.isEmpty ? null : g;
    }

    final miracle = '${j['miracle_time_flag'] ?? ''}'.replaceAll(' ', '');
    final a = add ? 'additional_potential_option' : 'potential_option';
    return UpgradeLog(
      id: '${j['id'] ?? ''}',
      at: at,
      char: '${j['character_name'] ?? ''}',
      item: item,
      kind: add ? UpgradeKind.additional : UpgradeKind.potential,
      fromGrade: grade('before_$a', '${a}_grade'),
      toGrade: grade('after_$a', '${a}_grade'),
      level: (j['item_level'] as num?)?.toInt() ?? 0,
      cube: cube,
      miracle: miracle.contains('적용') && !miracle.contains('않') && !miracle.contains('미적용'),
    );
  }

  Map<String, dynamic> toJson() => {
        'i': id,
        't': at.toIso8601String(),
        'c': char,
        'n': item,
        'k': kind.index,
        'f': ?from,
        'to': ?to,
        'g': ?fromGrade,
        'h': ?toGrade,
        if (boom) 'b': 1,
        if (level > 0) 'l': level,
        if (discount > 0) 'd': discount,
        if (guard) 'p': 1,
        if (cube) 'q': 1,
        if (lessBoom > 0) 's': lessBoom,
        if (recoverOff > 0) 'r': recoverOff,
        if (miracle) 'm': 1,
      };

  factory UpgradeLog.fromJson(Map j) => UpgradeLog(
        id: '${j['i'] ?? ''}',
        at: DateTime.parse('${j['t']}'),
        char: '${j['c'] ?? ''}',
        item: '${j['n'] ?? ''}',
        kind: UpgradeKind.values[(j['k'] as num).toInt()],
        from: (j['f'] as num?)?.toInt(),
        to: (j['to'] as num?)?.toInt(),
        fromGrade: j['g'] as String?,
        toGrade: j['h'] as String?,
        boom: j['b'] == 1,
        level: (j['l'] as num?)?.toInt() ?? 0,
        discount: (j['d'] as num?)?.toDouble() ?? 0,
        guard: j['p'] == 1,
        cube: j['q'] == 1,
        lessBoom: (j['s'] as num?)?.toDouble() ?? 0,
        recoverOff: (j['r'] as num?)?.toDouble() ?? 0,
        miracle: j['m'] == 1,
      );
}

/// 스타포스 한 번의 메소 (국내 공식을 유저들이 정리한 식). [star]성 → 다음 성
int starCost(int level, int star, {double discount = 0, bool guard = false}) {
  final l3 = math.pow(level ~/ 10 * 10, 3), n = star + 1;
  final base = star < 10
      ? l3 * n / 36
      : l3 *
          math.pow(n, 2.7) /
          switch (star) { 10 => 571, 11 => 314, 12 => 214, 13 => 157, 14 => 107, 17 => 150, 18 => 70, 19 => 45, 21 => 125, _ => 200 };
  final full = ((1000 + base) / 100).round() * 100;
  // 파괴 방지는 15~17성에서 원래 값의 두 배가 더 든다 (할인은 안 붙는다)
  return (full * (1 - discount)).round() + (guard && star >= 15 && star <= 17 ? full * 2 : 0);
}

/// 잠재 재설정 한 번의 메소 (장비 레벨 구간 × 지금 등급)
int resetCost(int level, String? grade, {bool additional = false}) {
  final col = switch (grade) { '레어' => 0, '에픽' => 1, '유니크' => 2, _ => 3 };
  final row = level >= 250 ? 3 : (level >= 200 ? 2 : (level >= 160 ? 1 : 0));
  const pot = [
    [4000000, 16000000, 34000000, 40000000],
    [4250000, 17000000, 36125000, 42500000],
    [4500000, 18000000, 38250000, 45000000],
    [5000000, 20000000, 42500000, 50000000],
  ];
  const add = [
    [9750000, 27300000, 66300000, 78000000],
    [10375000, 29050000, 70550000, 83000000],
    [11000000, 30800000, 74800000, 88000000],
    [12250000, 34300000, 83300000, 98000000],
  ];
  return (additional ? add : pot)[row][col];
}

/// 장비 하나에 한 강화 (스타포스와 잠재는 따로)
class UpgradeItem {
  UpgradeItem(this.item, this.kind, this.logs, this.levelOf);

  final String item;
  final UpgradeKind kind;

  /// 시간순
  final List<UpgradeLog> logs;
  final int Function(String item) levelOf;

  int get tries => logs.length;
  int get booms => logs.where((l) => l.boom).length;

  /// 어림한 메소. 장비 레벨을 몰라 계산 못 하면 null
  late final int? meso = _meso();

  int? _meso() {
    var sum = 0;
    for (final l in logs) {
      if (l.cube) continue;
      final level = l.level > 0 ? l.level : levelOf(item);
      if (level <= 0) return null;
      sum += l.kind == UpgradeKind.star
          ? starCost(level, l.from!, discount: l.discount, guard: l.guard)
          : resetCost(level, l.fromGrade, additional: l.kind == UpgradeKind.additional);
    }
    return logs.every((l) => l.cube) ? null : sum;
  }

  /// '21 → 22성', '유니크 → 레전드리' (달라진 게 없으면 null)
  String? get change {
    if (kind == UpgradeKind.star) {
      final a = logs.first.from!, b = logs.last.boom ? null : logs.last.to!;
      return b == null || b <= a ? null : '$a → $b성';
    }
    final a = logs.first.fromGrade, b = logs.last.toGrade;
    return a == null || b == null || UpgradeLog.rankOf(b) <= UpgradeLog.rankOf(a) ? null : '$a → $b';
  }

  String get detail {
    final name = switch (kind) { UpgradeKind.star => '스타포스', UpgradeKind.potential => '잠재', UpgradeKind.additional => '에디셔널' };
    return ['$name $tries번', if (change != null) change! else if (booms > 0) '파괴 $booms번'].join(' · ');
  }
}

/// 한 달 강화 장부
class UpgradeBook {
  UpgradeBook(Iterable<UpgradeLog> all, DateTime month, {int Function(String item)? levelOf})
      : logs = [for (final l in all) if (l.at.year == month.year && l.at.month == month.month) l]
          ..sort((a, b) => a.at.compareTo(b.at)) {
    items = groupItems(logs, levelOf ?? (_) => 0)
      ..sort((a, b) => (b.meso ?? 0) != (a.meso ?? 0) ? (b.meso ?? 0).compareTo(a.meso ?? 0) : b.tries.compareTo(a.tries));
  }

  final List<UpgradeLog> logs;
  late final List<UpgradeItem> items;

  Iterable<UpgradeLog> get _stars => logs.where((l) => l.kind == UpgradeKind.star);
  Iterable<UpgradeLog> get _resets => logs.where((l) => l.kind != UpgradeKind.star);
  int get total => logs.length;
  int get stars => _stars.length;

  /// 22성을 찍은 횟수
  int get reached22 => _stars.where((l) => l.starUp && l.to! >= 22 && l.from! < 22).length;
  int get booms => _stars.where((l) => l.boom).length;
  int get resets => _resets.length;
  int get gradeUps => _resets.where((l) => l.gradeUp).length;
  int get meso => items.fold(0, (a, i) => a + (i.meso ?? 0));

  /// 레벨을 몰라 메소를 못 센 장비가 있는지
  bool get partial => items.any((i) => i.meso == null && !i.logs.every((l) => l.cube));
}

List<UpgradeItem> groupItems(Iterable<UpgradeLog> logs, int Function(String item) levelOf) {
  final by = <(String, UpgradeKind), List<UpgradeLog>>{};
  for (final l in logs) {
    (by[(l.item, l.kind)] ??= []).add(l);
  }
  return [for (final e in by.entries) UpgradeItem(e.key.$1, e.key.$2, e.value, levelOf)];
}

/// '왜 올랐나' 한 줄
class WhyUp {
  const WhyUp(this.item, this.title, this.date, this.detail, this.gain);

  final UpgradeItem item;

  /// '하의 21성 → 22성'
  final String title;
  final String date;

  /// '스타포스 9번'
  final String detail;

  /// 그날 전투력이 오른 비율. 같은 날 다른 강화와 섞이면 앞엣것에만 적는다
  final double? gain;
}

/// 전투력 기록과 강화 기록을 날짜로 맞춘다. 올라간 강화만, 새것부터
List<WhyUp> whyUps(MapleCharacter c, Iterable<UpgradeLog> logs, {required String since}) {
  final power = [for (final h in c.history) if (h.combatPower != null) h];
  final slots = {for (final g in c.gear) g.name: g.slot};
  final out = <WhyUp>[], used = <String>{};
  final mine = [for (final l in logs) if (l.char == c.name && l.date.compareTo(since) >= 0) l]
    ..sort((a, b) => a.at.compareTo(b.at));
  for (final i in groupItems(mine, (_) => 0)..sort((a, b) => a.logs.last.at.compareTo(b.logs.last.at))) {
    final ups = [for (final l in i.logs) if (l.starUp || l.gradeUp) l];
    final reset = i.kind != UpgradeKind.star;
    if (ups.isEmpty && !reset) continue;
    final last = (ups.isEmpty ? i.logs : ups).last, date = last.date;
    final before = power.where((h) => h.date.compareTo(date) < 0).lastOrNull;
    final next = DateTime.parse(date).add(const Duration(days: 1)).toIso8601String().substring(0, 10);
    final after = power.where((h) => h.date == date || h.date == next).lastOrNull;
    double? gain;
    if (before != null && after != null && before.combatPower! > 0 && used.add(date)) {
      gain = after.combatPower! / before.combatPower! - 1;
    }
    final change = i.change;
    // 등급이 그대로인 재설정은 전투력이 오른 날만 보여 준다
    if (change == null && (gain == null || gain <= 0)) {
      if (gain != null) used.remove(date);
      continue;
    }
    final where = slots[i.item] ?? i.item;
    out.add(WhyUp(
      i,
      i.kind == UpgradeKind.star
          ? '$where ${change!.replaceFirst(' → ', '성 → ')}'
          : '$where ${i.kind == UpgradeKind.potential ? '잠재' : '에디셔널'}${change == null ? '' : ' ${last.toGrade}'}',
      date,
      '${i.kind == UpgradeKind.star ? '스타포스' : '재설정'} ${i.logs.where((l) => l.date == date).length}번',
      gain != null && gain > 0.0005 ? gain : null,
    ));
  }
  return out.reversed.toList();
}
