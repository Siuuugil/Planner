import 'dart:math' as math;

import '../models/maple_character.dart';

/// 같은 직업 표본으로 '뭘 올릴까'를 정한다. 표본은 이 기기에만 두고 **이름과 ocid는 저장하지 않는다**.

/// 표본이 이만큼 모여야 분포와 제안을 보여 준다
const peersNeeded = 300;

/// 목표 구간에 이만큼은 있어야 비교한다
const targetNeeded = 20;

class PeerItem {
  const PeerItem(this.slot, this.name, this.star, [this.grade = 0]);

  final String slot, name;
  final int star;

  /// 잠재 등급 0 없음 · 1 레어 … 4 레전드리
  final int grade;
}

class Peer {
  const Peer({required this.date, required this.level, required this.power, required this.gear, this.hexa, this.union, this.dojang});

  /// 받은 날 'yyyy-MM-dd' (30일이 지나면 지운다)
  final String date;
  final int level;
  final int power;
  final List<PeerItem> gear;

  /// HEXA 코어 레벨 합, 유니온, 무릉 최고 층 (목표 구간에 든 사람만 받는다)
  final int? hexa, union, dojang;

  int get stars22 => gear.where((g) => g.star >= 22).length;
}

/// 표본 묶음 ↔ JSON (아이템 이름은 표로 빼서 줄인다)
Map<String, dynamic> peersToJson(List<Peer> list) {
  final names = <String, int>{};
  int at(String s) => names.putIfAbsent(s, () => names.length);
  final rows = [
    for (final p in list)
      [
        p.date, p.level, p.power, p.hexa, p.union, p.dojang, //
        [for (final g in p.gear) ...[at(g.slot), at(g.name), g.star * 10 + g.grade]],
      ],
  ];
  return {'names': names.keys.toList(), 'rows': rows};
}

List<Peer> peersFromJson(Map<String, dynamic> j) {
  final names = (j['names'] as List).cast<String>();
  return [
    for (final r in (j['rows'] as List).cast<List>())
      Peer(
        date: r[0] as String,
        level: r[1] as int,
        power: r[2] as int,
        hexa: r[3] as int?,
        union: r[4] as int?,
        dojang: r[5] as int?,
        gear: [
          for (var i = 0; i + 2 < (r[6] as List).length; i += 3)
            PeerItem(names[r[6][i] as int], names[r[6][i + 1] as int], (r[6][i + 2] as int) ~/ 10, (r[6][i + 2] as int) % 10),
        ],
      ),
  ];
}

/// 전투력 분포: 막대 8개, 나는 다섯째 막대
class PeerBins {
  PeerBins(List<Peer> peers, int power) {
    final sorted = [for (final p in peers) p.power]..sort();
    final spread = sorted.isEmpty ? power : sorted[(sorted.length * 0.9).floor().clamp(0, sorted.length - 1)] - sorted[sorted.length ~/ 10];
    step = _nice(math.max(spread / 6, power * 0.05));
    var first = (power / step).floor() - 3;
    if (first < 1) first = 1;
    edges = [for (var i = 0; i < 7; i++) (first + i) * step];
    for (final v in sorted) {
      counts[indexOf(v)]++;
    }
    me = indexOf(power);
  }

  late final int step;

  /// 막대 사이 눈금 7개
  late final List<int> edges;
  final List<int> counts = List.filled(8, 0);
  late final int me;

  int indexOf(int v) => edges.where((e) => v >= e).length;

  /// 목표 구간에 드는 막대 ([me]는 빼고)
  Set<int> targets((int, int) range) => {
        for (var i = 0; i < 8; i++)
          if (i != me)
            if (i < 7
                ? _mid(i) >= range.$1 && _mid(i) <= range.$2
                : range.$2 >= edges.last + step ~/ 2)
              i,
      };

  num _mid(int i) => i == 0 ? edges.first - step / 2 : edges[i - 1] + step / 2;

  static int _nice(num v) {
    final p = math.pow(10, (math.log(v) / math.ln10).floor());
    for (final m in [1, 2, 4, 5, 10]) {
      if (p * m >= v) return (p * m).round();
    }
    return (p * 10).round();
  }
}

/// 전투력 높은 순으로 몇 번째인지 (1부터)
int peerRank(List<Peer> peers, int power) => peers.where((p) => p.power > power).length + 1;

/// 다음 벽에 맞춘 비교 구간: 보스면 컷의 0.9~1.25배, 아니면 지금의 1.2~1.65배
(int, int) targetRange(int power, int? cut) => cut == null || cut <= power
    ? ((power * 1.2).round(), (power * 1.65).round())
    : ((cut * 0.9).round(), (cut * 1.25).round());

String slotGroup(String slot) => slot.startsWith('반지') ? '반지' : (slot.startsWith('펜던트') ? '펜던트' : slot);

enum UpKind { free, swap, star }

/// 제안 하나
class SpecUp {
  SpecUp({required this.kind, required this.from, required this.name, required this.star, required this.count, required this.of, this.grade = 0, this.low, this.high});

  final UpKind kind;

  /// 지금 내 장비
  final GearItem from;
  final String name;

  /// 목표 별 (0이면 별이 없는 장비)
  final int star;

  /// 목표 구간 [of]명 가운데 이렇게 한 사람
  final int count, of;

  /// 그 사람들이 가장 많이 쓰는 잠재 등급
  final int grade;

  /// 전투력이 오르는 어림 범위 (0.03 = 3%). 표본으로 못 가르면 null
  double? low, high;

  String key(String charId) => '$charId|${from.slot}|$name|$star';

  /// '교체', '18성 → 22성', '해방'
  String get what => switch (kind) {
        UpKind.free => '해방',
        UpKind.swap => '교체',
        UpKind.star => '${from.star}성 → $star성',
      };
}

/// 목표 구간 사람들이 많이 하는데 나는 안 한 것 (많은 순, [max]개까지)
List<SpecUp> suggestUps(List<GearItem> mine, List<Peer> all, List<Peer> target, {int max = 5}) {
  if (target.length < targetNeeded || mine.isEmpty) return const [];
  final by = <String, List<GearItem>>{};
  for (final g in mine) {
    (by[slotGroup(g.slot)] ??= []).add(g);
  }
  int median(List<int> l) => (l..sort())[l.length ~/ 2];
  int gradeOf(String group, String name) {
    final n = List.filled(5, 0);
    for (final p in target) {
      for (final g in p.gear) {
        if (slotGroup(g.slot) == group && g.name == name) n[g.grade]++;
      }
    }
    return n.indexOf(n.reduce(math.max));
  }

  final out = <SpecUp>[];
  for (final e in by.entries) {
    final use = <String, int>{};
    for (final p in target) {
      for (final n in {for (final g in p.gear) if (slotGroup(g.slot) == e.key) g.name}) {
        use[n] = (use[n] ?? 0) + 1;
      }
    }
    if (use.isEmpty) continue;
    final names = use.keys.toList()..sort((a, b) => use[b]!.compareTo(use[a]!));
    final have = {for (final g in e.value) g.name};
    final best = names.where((n) => !have.contains(n)).firstOrNull;
    List<int> starsOf(String n) => [
          for (final p in target)
            for (final g in p.gear)
              if (slotGroup(g.slot) == e.key && g.name == n) g.star,
        ];
    if (best != null && use[best]! >= target.length * 0.5) {
      final from = (e.value.toList()..sort((a, b) => (use[a.name] ?? 0).compareTo(use[b.name] ?? 0))).first;
      if ((use[from.name] ?? 0) < use[best]!) {
        out.add(SpecUp(
          kind: from.name.contains('봉인된 제네시스') && best.contains('제네시스') ? UpKind.free : UpKind.swap,
          from: from,
          name: best,
          star: median(starsOf(best)),
          count: use[best]!,
          of: target.length,
          grade: gradeOf(e.key, best),
        ));
        continue;
      }
    }
    for (final g in e.value) {
      final stars = starsOf(g.name);
      if (stars.length < target.length * 0.4) continue;
      final m = median(stars), n = stars.where((s) => s >= m).length;
      if (m > g.star && n >= target.length * 0.4) {
        out.add(SpecUp(kind: UpKind.star, from: g, name: g.name, star: m, count: n, of: target.length, grade: gradeOf(e.key, g.name)));
        break;
      }
    }
  }
  out.sort((a, b) => b.count.compareTo(a.count));
  final picked = out.take(max).toList();
  _estimate(picked, all);
  return picked;
}

/// 표본 전체에서 레벨과 다른 장비를 맞춰 놓고, 그 장비를 낀 사람이 얼마나 더 센지 견준다 (로그 전투력의 회귀).
/// 장비 말고도 다른 게 섞여 있어 어림값이고, 갈리지 않으면 비워 둔다
void _estimate(List<SpecUp> ups, List<Peer> all) {
  final list = [for (final p in all) if (p.power > 0) p];
  final k = ups.length + 3;
  if (ups.isEmpty || list.length < k * 10) return;
  final meanLv = list.fold(0, (a, p) => a + p.level) / list.length;
  final meanStar = list.fold(0, (a, p) => a + p.stars22) / list.length;
  List<double> row(Peer p) => [
        1,
        p.level - meanLv,
        p.stars22 - meanStar,
        for (final u in ups)
          p.gear.any((g) => slotGroup(g.slot) == slotGroup(u.from.slot) && g.name == u.name && g.star >= u.star) ? 1 : 0,
      ];
  final x = [for (final p in list) row(p)], y = [for (final p in list) math.log(p.power)];
  final a = List.generate(k, (i) => List.generate(k * 2, (j) => j - k == i ? 1.0 : 0.0));
  final b = List.filled(k, 0.0);
  for (final (n, r) in x.indexed) {
    for (var i = 0; i < k; i++) {
      b[i] += r[i] * y[n];
      for (var j = 0; j < k; j++) {
        a[i][j] += r[i] * r[j];
      }
    }
  }
  for (var i = 1; i < k; i++) {
    a[i][i] += 1; // 표본이 적은 칸이 튀지 않게
  }
  // 역행렬 (가우스 소거)
  for (var c = 0; c < k; c++) {
    var p = c;
    for (var r = c + 1; r < k; r++) {
      if (a[r][c].abs() > a[p][c].abs()) p = r;
    }
    if (a[p][c].abs() < 1e-9) return;
    final t = a[c];
    a[c] = a[p];
    a[p] = t;
    final d = a[c][c];
    for (var j = 0; j < k * 2; j++) {
      a[c][j] /= d;
    }
    for (var r = 0; r < k; r++) {
      if (r == c) continue;
      final f = a[r][c];
      if (f == 0) continue;
      for (var j = 0; j < k * 2; j++) {
        a[r][j] -= f * a[c][j];
      }
    }
  }
  final beta = [for (var i = 0; i < k; i++) [for (var j = 0; j < k; j++) a[i][k + j] * b[j]].fold(0.0, (s, v) => s + v)];
  var sse = 0.0;
  for (final (n, r) in x.indexed) {
    var e = y[n];
    for (var i = 0; i < k; i++) {
      e -= r[i] * beta[i];
    }
    sse += e * e;
  }
  final s2 = sse / (list.length - k);
  for (final (i, u) in ups.indexed) {
    final m = beta[i + 3], se = math.sqrt(math.max(0, s2 * a[i + 3][k + i + 3]));
    // 갈리지 않거나, 너무 넓어서 말이 안 되는 범위면 숫자를 안 보여 준다
    if (m - se < 0.005 || math.exp(m + se) - math.exp(m - se) > 0.2) continue;
    u
      ..low = math.exp(m - se) - 1
      ..high = math.exp(m + se) - 1;
  }
}

/// 담은 것을 다 했을 때의 배율 (낮게, 높게)
(double, double) gainOf(Iterable<SpecUp> ups) {
  var lo = 1.0, hi = 1.0;
  for (final u in ups) {
    lo *= 1 + (u.low ?? 0);
    hi *= 1 + (u.high ?? 0);
  }
  return (lo, hi);
}

/// 목표 구간의 가운데값 (열 명은 있어야)
int? peerMedian(Iterable<int?> values) {
  final l = values.whereType<int>().toList()..sort();
  return l.length < 10 ? null : l[l.length ~/ 2];
}

/// 앱의 직업 이름을 랭킹 주소의 '직업군-전직' 말로
String? rankingClass(String job) {
  const groups = {
    '전사': ['히어로', '팔라딘', '다크나이트'],
    '마법사': ['아크메이지(불,독)', '아크메이지(썬,콜)', '비숍'],
    '궁수': ['보우마스터', '신궁', '패스파인더'],
    '도적': ['나이트로드', '섀도어', '듀얼블레이더'],
    '해적': ['바이퍼', '캡틴', '캐논마스터'],
    '기사단': ['소울마스터', '플레임위자드', '윈드브레이커', '나이트워커', '스트라이커', '미하일'],
    '레지스탕스': ['데몬슬레이어', '데몬어벤져', '배틀메이지', '와일드헌터', '메카닉', '제논', '블래스터'],
    '초월자': ['제로'],
    '프렌즈 월드': ['키네시스'],
  };
  for (final g in groups.entries) {
    if (g.value.contains(job)) return '${g.key}-$job';
  }
  return job.isEmpty ? null : '$job-전체 전직';
}

int gradeRank(String? grade) => const {'레어': 1, '에픽': 2, '유니크': 3, '레전드리': 4}[grade] ?? 0;
