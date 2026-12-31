import 'dart:math' as math;

import '../models/game.dart' show splitBossName;
import '../models/maple_character.dart';
import 'spec_up.dart' show gradeRank;

/// 아이템 메이커: 장비를 바꾸면 최종뎀·전투력이 얼마나 달라지는지.
///
/// 넥슨이 준 내 스탯을 고정값(심볼)과 %로 나눈 뒤 장비와 세트 효과만 바꿔 다시 곱한다. 전투력 식은 넥슨이 공개하지 않아
/// 유저가 맞춘 식이고, 절대값이 아니라 '지금 전투력 × 비율'로만 쓴다. 무기를 바꿀 때 소울은 같은 것으로 본다.
/// **손으로 바꾸는 표**: 별 능력치 [_starStat] 들, 세트 [_setTiers], 옵션 값 [optionLines].

const statNames = ['STR', 'DEX', 'INT', 'LUK'];

// ── 직업 ──

class JobStats {
  const JobStats(this.main, this.subs, this.attack);

  final String main;
  final List<String> subs;

  /// '공격력' 또는 '마력'
  final String attack;

  /// 주스탯이 하나인 직업만. 제논·데몬어벤져는 식이 달라서 null
  static JobStats? of(String job, Map<String, double> stats) {
    if (job == '제논' || job == '데몬어벤져') return null;
    final main = statNames.reduce((a, b) => (stats[b] ?? 0) > (stats[a] ?? 0) ? b : a);
    if ((stats[main] ?? 0) <= 0) return null;
    return switch (main) {
      'STR' => const JobStats('STR', ['DEX'], '공격력'),
      'DEX' => const JobStats('DEX', ['STR'], '공격력'),
      'INT' => const JobStats('INT', ['LUK'], '마력'),
      _ => JobStats('LUK', const ['섀도어', '듀얼블레이더', '카데나'].contains(job) ? const ['DEX', 'STR'] : const ['DEX'], '공격력'),
    };
  }
}

// ── 옵션 더하기 ──

/// 장비·잠재·세트가 주는 것을 모은 합
class Bonus {
  /// 이름 → 값. '%'가 붙은 이름은 비율 ('INT', 'INT%', '마력%', '보공', '데미지', '크뎀')
  final Map<String, double> v = {};

  /// 방어율 무시를 하나씩 곱한 나머지 (1 = 없음)
  double pass = 1;

  double operator [](String k) => v[k] ?? 0;
  void put(String k, num n) => v[k] = this[k] + n;
  void ignore(num percent) => pass *= 1 - percent / 100;

  void addAll(Bonus o) {
    o.v.forEach(put);
    pass *= o.pass;
  }

  static final _part = RegExp(r'^(.+?)\s*:?\s*\+\s*([\d.]+)\s*(%?)$');

  /// 'INT +9%', '캐릭터 기준 9레벨 당 INT +2', '올스탯  +10, 공격력  +10, 몬스터 방어율 무시  +10%'. 딜과 상관없는 것은 지나간다
  void text(String? t, int charLevel) {
    for (final p in (t ?? '').split(',')) {
      final m = _part.firstMatch(p.trim());
      if (m == null) continue;
      final n = double.parse(m[2]!), pct = m[3]!, name = m[1]!.trim();
      if (name.startsWith('캐릭터 기준 9레벨 당 ')) {
        put(name.split(' ').last, charLevel ~/ 9 * n);
      } else if (name == '올스탯') {
        for (final s in statNames) {
          put('$s$pct', n);
        }
      } else if (statNames.contains(name) || name == '공격력' || name == '마력') {
        put('$name$pct', n);
      } else if (pct.isNotEmpty) {
        switch (name) {
          case '보스 몬스터 데미지' || '보스 몬스터 공격 시 데미지':
            put('보공', n);
          case '데미지':
            put('데미지', n);
          case '크리티컬 데미지':
            put('크뎀', n);
          case '몬스터 방어율 무시':
            ignore(n);
        }
      }
    }
  }
}

double _num(Object? v) => double.tryParse('${v ?? 0}') ?? 0;

/// 넥슨 옵션 묶음(`item_base_option` 등) → 이름 → 값
Map<String, double> optionMap(Object? j) {
  if (j is! Map) return {};
  const names = {
    'str': 'STR', 'dex': 'DEX', 'int': 'INT', 'luk': 'LUK', 'attack_power': '공격력', 'magic_power': '마력', //
    'boss_damage': '보공', 'damage': '데미지', 'ignore_monster_armor': '방무', 'all_stat': '올스탯%',
  };
  return {
    for (final e in names.entries)
      if (_num(j[e.key]) != 0) e.value: _num(j[e.key]),
  };
}

void _putMap(Bonus b, Map<String, double> m) => m.forEach((k, n) {
      if (k == '올스탯%') {
        for (final s in statNames) {
          b.put('$s%', n);
        }
      } else if (k == '방무') {
        b.ignore(n);
      } else {
        b.put(k, n);
      }
    });

/// 지금 끼고 있는 장비 하나 (넥슨 응답 그대로)
Bonus wornBonus(Map item, int charLevel) {
  final b = Bonus();
  _putMap(b, optionMap(item['item_total_option']));
  for (var k = 1; k <= 3; k++) {
    b
      ..text(item['potential_option_$k'] as String?, charLevel)
      ..text(item['additional_potential_option_$k'] as String?, charLevel);
  }
  return b;
}

// ── 별이 주는 능력치 (유저가 정리한 표, 2026-12-31에 실제 장비와 맞춰 봄) ──

const _bands = [250, 200, 160, 150, 140, 130];
int _band(int level) => _bands.firstWhere((b) => level >= b || (b == 140 && level >= 138), orElse: () => 130);

/// 16성부터 22성까지 하나마다 오르는 주·부스탯
const _starStat = {130: 7, 140: 9, 150: 11, 160: 13, 200: 15, 250: 17};

/// 16성부터 쌓인 공격력·마력
const _starArmor = {
  130: [7, 15, 24, 34, 45],
  140: [8, 17, 27, 38, 50, 63, 78, 95, 114, 135, 157, 180, 204, 229, 255],
  150: [9, 19, 30, 42, 55, 69, 85, 103, 123, 145, 168, 192, 217, 243, 270],
  160: [10, 21, 33, 46, 60, 75, 92, 111, 132, 155, 179, 204, 230, 257, 285],
  200: [12, 25, 39, 54, 70, 87, 106, 127, 150, 175, 201, 228, 256, 285, 315],
  250: [14, 29, 45, 62, 80, 99, 120, 143, 168, 195, 223, 252, 282, 313, 345],
};
const _starWeapon = {
  130: [6, 13, 20, 28, 37],
  140: [7, 15, 23, 32, 42, 53, 65],
  150: [8, 17, 26, 36, 47, 59, 72],
  160: [9, 18, 28, 39, 51, 64, 78],
  200: [13, 26, 40, 54, 69, 85, 102, 136, 171, 207, 244, 282, 321, 361, 402],
  250: [16, 32, 49, 66, 84, 103, 123],
};

/// 이 메이커에서 고를 수 있는 가장 높은 별
int starLimit(int level, String part) {
  if (const ['엠블렘', '뱃지', '훈장', '포켓 아이템'].contains(part)) return 0;
  if (level < 95) return 5;
  if (level < 108) return 8;
  if (level < 118) return 10;
  if (level < 128) return 15;
  if (level < 138) return 20;
  return 15 + (part == '무기' ? _starWeapon : _starArmor)[_band(level)]!.length;
}

/// 별 [star]개가 주는 것. [base]는 기본 옵션, [scroll]은 주문서로 붙은 것
Map<String, double> starOptions(int level, String part, int star, Map<String, double> base, Map<String, double> scroll) {
  final out = <String, double>{};
  final low = math.min(star, 15), high = star - 15, band = _band(level);
  for (final s in statNames) {
    if ((base[s] ?? 0) <= 0) continue;
    final n = [for (var k = 1; k <= low; k++) k <= 5 ? 2 : 3].fold(0, (a, b) => a + b) +
        (high > 0 ? _starStat[band]! * math.min(high, 7) : 0);
    if (n > 0) out[s] = n.toDouble();
  }
  for (final a in ['공격력', '마력']) {
    final has = (base[a] ?? 0) > 0;
    var n = 0;
    if (part == '무기') {
      if (!has) continue;
      var now = ((base[a] ?? 0) + (scroll[a] ?? 0)).round();
      for (var k = 0; k < low; k++) {
        final up = now ~/ 50 + 1;
        now += up;
        n += up;
      }
    } else if (part == '장갑' && has) {
      n = [5, 7, 9, 11, 13, 14, 15].where((k) => k <= low).length;
    }
    if (high > 0) {
      final t = (part == '무기' ? _starWeapon : _starArmor)[band]!;
      n += t[math.min(high, t.length) - 1];
    }
    if (n > 0) out[a] = n.toDouble();
  }
  return out;
}

// ── 세트 효과 ──

const _classSets = ['에테르넬 세트', '아케인셰이드 세트', '앱솔랩스 세트', '루타비스 세트', '도전자의 장비 세트'];
const _setItems = {
  '보스 장신구 세트': [
    '가디언 엔젤 링', '고귀한 이피아의 반지', '골든 클로버 벨트', '데아 시두스 이어링', '도미네이터 펜던트', '로얄 블랙메탈 숄더', '매커네이터 펜던트', //
    '분노한 자쿰의 벨트', '블랙빈 마크', '실버블라썸 링', '아쿠아틱 레터 눈장식', '영생의 돌', '응축된 힘의 결정석', '지옥의 불꽃', '카오스 혼테일의 목걸이',
    '크리스탈 웬투스 뱃지', '파풀라투스 마크', '핑크빛 성배', '혼테일의 목걸이',
  ],
  '칠흑의 보스 세트': [
    '거대한 공포', '고통의 근원', '루즈 컨트롤 머신 마크', '마력이 깃든 안대', '몽환의 벨트', '창세의 뱃지', '커맨더 포스 이어링', '컴플리트 언더컨트롤', //
  ],
  '여명의 보스 세트': ['데이브레이크 펜던트', '에스텔라 이어링', '여명의 가디언 엔젤 링', '트와일라이트 마크'],
  '광휘의 보스 세트': ['굶주리는 핏빛 원혼', '근원의 속삭임', '불멸의 유산', '오만의 원죄', '죽음의 맹세', '황홀한 악몽'],
  '칠요 세트': ['칠요의 몬스터파커', '칠요의 뱃지'],
};

/// 몇 개째에 붙는 옵션 (국내, 직업군마다 같다. 루타비스의 스탯은 직업 스탯만 주지만 여기서는 네 가지로 적어도 결과가 같다)
const _setTiers = <String, Map<int, String>>{
  '에테르넬 세트': {
    2: '공격력 +40, 마력 +40, 보스 몬스터 데미지 +10%',
    3: '올스탯 +50, 공격력 +40, 마력 +40, 보스 몬스터 데미지 +10%',
    4: '공격력 +40, 마력 +40, 보스 몬스터 데미지 +10%',
    5: '공격력 +40, 마력 +40, 몬스터 방어율 무시 +20%',
    6: '공격력 +40, 마력 +40, 보스 몬스터 데미지 +15%',
    7: '올스탯 +50, 공격력 +40, 마력 +40, 보스 몬스터 데미지 +15%',
    8: '공격력 +40, 마력 +40, 보스 몬스터 데미지 +15%',
  },
  '아케인셰이드 세트': {
    2: '공격력 +30, 마력 +30, 보스 몬스터 데미지 +10%',
    3: '공격력 +30, 마력 +30, 몬스터 방어율 무시 +10%',
    4: '올스탯 +50, 공격력 +35, 마력 +35, 보스 몬스터 데미지 +10%',
    5: '공격력 +40, 마력 +40, 보스 몬스터 데미지 +10%',
    6: '공격력 +30, 마력 +30',
    7: '공격력 +30, 마력 +30, 몬스터 방어율 무시 +10%',
  },
  '앱솔랩스 세트': {
    2: '공격력 +20, 마력 +20, 보스 몬스터 데미지 +10%',
    3: '올스탯 +30, 공격력 +20, 마력 +20, 보스 몬스터 데미지 +10%',
    4: '공격력 +25, 마력 +25, 몬스터 방어율 무시 +10%',
    5: '공격력 +30, 마력 +30, 보스 몬스터 데미지 +10%',
    6: '공격력 +20, 마력 +20',
    7: '공격력 +20, 마력 +20, 몬스터 방어율 무시 +10%',
  },
  '루타비스 세트': {2: '올스탯 +20', 3: '공격력 +50, 마력 +50', 4: '보스 몬스터 데미지 +30%'},
  '도전자의 장비 세트': {
    2: '올스탯 +20, 공격력 +20, 마력 +20',
    3: '공격력 +20, 마력 +20, 몬스터 방어율 무시 +10%',
    4: '올스탯 +30, 공격력 +20, 마력 +20, 보스 몬스터 데미지 +10%',
    5: '공격력 +25, 마력 +25, 보스 몬스터 데미지 +10%',
    6: '공격력 +30, 마력 +30, 몬스터 방어율 무시 +10%',
    7: '공격력 +30, 마력 +30, 보스 몬스터 데미지 +10%',
    8: '공격력 +30, 마력 +30, 몬스터 방어율 무시 +10%',
  },
  '보스 장신구 세트': {
    3: '올스탯 +10, 공격력 +5, 마력 +5',
    5: '올스탯 +10, 공격력 +5, 마력 +5',
    7: '올스탯 +10, 공격력 +10, 마력 +10, 몬스터 방어율 무시 +10%',
    9: '올스탯 +15, 공격력 +10, 마력 +10, 보스 몬스터 데미지 +10%',
  },
  '칠흑의 보스 세트': {
    2: '올스탯 +10, 공격력 +10, 마력 +10, 보스 몬스터 데미지 +10%',
    3: '올스탯 +10, 공격력 +10, 마력 +10, 몬스터 방어율 무시 +10%',
    4: '올스탯 +15, 공격력 +15, 마력 +15, 크리티컬 데미지 +5%',
    5: '올스탯 +15, 공격력 +15, 마력 +15, 보스 몬스터 데미지 +10%',
    6: '올스탯 +15, 공격력 +15, 마력 +15, 몬스터 방어율 무시 +10%',
    7: '올스탯 +15, 공격력 +15, 마력 +15, 크리티컬 데미지 +5%',
    8: '올스탯 +15, 공격력 +15, 마력 +15, 보스 몬스터 데미지 +10%',
    9: '올스탯 +15, 공격력 +15, 마력 +15, 크리티컬 데미지 +5%',
    10: '올스탯 +20, 공격력 +20, 마력 +20, 보스 몬스터 데미지 +10%',
  },
  '여명의 보스 세트': {
    2: '올스탯 +10, 공격력 +10, 마력 +10, 보스 몬스터 데미지 +10%',
    3: '올스탯 +10, 공격력 +10, 마력 +10',
    4: '올스탯 +10, 공격력 +10, 마력 +10, 몬스터 방어율 무시 +10%',
  },
  '광휘의 보스 세트': {
    2: '올스탯 +20, 공격력 +20, 마력 +20, 보스 몬스터 데미지 +15%',
    3: '올스탯 +20, 공격력 +20, 마력 +20, 몬스터 방어율 무시 +15%',
    4: '올스탯 +20, 공격력 +20, 마력 +20, 크리티컬 데미지 +5%',
    5: '올스탯 +20, 공격력 +20, 마력 +20, 보스 몬스터 데미지 +15%',
    6: '올스탯 +20, 공격력 +20, 마력 +20, 크리티컬 데미지 +7.5%',
  },
  '마이스터 세트': {3: '공격력 +40, 마력 +40', 4: '보스 몬스터 데미지 +20%'},
  '칠요 세트': {2: '몬스터 방어율 무시 +10%'},
};

/// 아이템이 드는 세트 (모르면 null)
String? setOf(String name) {
  if (name.startsWith('에테르넬')) return '에테르넬 세트';
  if (name.startsWith('아케인셰이드')) return '아케인셰이드 세트';
  if (name.startsWith('앱솔랩스')) return '앱솔랩스 세트';
  if (name.startsWith('도전자의')) return '도전자의 장비 세트';
  if (RegExp('^(하이네스|이글아이|트릭스터|파프니르)').hasMatch(name)) return '루타비스 세트';
  if (name.startsWith('마이스터 ')) return '마이스터 세트';
  if (name.startsWith('미트라의 분노') || RegExp('^저주받은 .의 마도서').hasMatch(name)) return '칠흑의 보스 세트';
  return _setItems.entries.where((e) => e.value.contains(name)).firstOrNull?.key;
}

/// 세트마다 몇 개인지. 제네시스·데스티니 무기는 직업 세트에 하나 더 세어 준다 (에테르넬은 바로, 나머지는 3개부터)
Map<String, int> countSets(Iterable<String> names) {
  final n = <String, int>{};
  for (final x in names) {
    if (setOf(x) case final s?) n[s] = (n[s] ?? 0) + 1;
  }
  if (names.any((x) => x.startsWith('제네시스') || x.startsWith('데스티니'))) {
    for (final s in _classSets) {
      if ((n[s] ?? 0) >= (s == '에테르넬 세트' ? 1 : 3)) n[s] = n[s]! + 1;
    }
  }
  return n;
}

/// 달라진 세트 하나
class SetChange {
  const SetChange(this.name, this.from, this.to, this.options);

  final String name;
  final int from, to;

  /// 사라지거나 생기는 옵션 (딜과 상관있는 것만)
  final List<String> options;

  /// '올스탯 −10 · 마력 −10 · 방무 −10%'
  String text(String attack) {
    final sum = <String, double>{};
    for (final o in options) {
      for (final p in o.split(',')) {
        final m = Bonus._part.firstMatch(p.trim());
        if (m == null) continue;
        final n = switch (m[1]!.trim()) {
          '보스 몬스터 데미지' || '보스 몬스터 공격 시 데미지' => '보공',
          '몬스터 방어율 무시' => '방무',
          '크리티컬 데미지' => '크뎀',
          final x => x,
        };
        if (!(n == '올스탯' || n == attack || n == '보공' || n == '방무' || n == '크뎀' || n == '데미지')) continue;
        sum['$n|${m[3]}'] = (sum['$n|${m[3]}'] ?? 0) + double.parse(m[2]!);
      }
    }
    final sign = to < from ? '−' : '+';
    return [
      for (final e in sum.entries)
        '${e.key.split('|')[0]} $sign${e.value == e.value.roundToDouble() ? e.value.round() : e.value}${e.key.split('|')[1]}',
    ].join(' · ');
  }
}

// ── 만든 아이템 ──

/// 메이커가 고를 장비의 기본 옵션 (내 장비와 표본에서 본 것)
class ItemBase {
  const ItemBase({required this.name, required this.part, required this.level, required this.options, this.icon = ''});

  final String name;

  /// 부위 ('반지', '펜던트'. 뒤의 번호는 뗀다)
  final String part;
  final int level;
  final Map<String, double> options;
  final String icon;

  static String partOf(String slot) => slot.replaceFirst(RegExp(r'\s*\d+$'), '');

  static ItemBase? fromNexon(Map<String, dynamic> i) {
    final name = '${i['item_name'] ?? ''}', base = i['item_base_option'], options = optionMap(base);
    if (name.isEmpty || base is! Map || options.isEmpty) return null;
    return ItemBase(
      name: name,
      part: partOf('${i['item_equipment_slot'] ?? ''}'),
      level: _num(base['base_equipment_level']).toInt(),
      options: options,
      icon: '${i['item_icon'] ?? ''}',
    );
  }

  Map<String, dynamic> toJson() => {'p': part, 'l': level, 'o': options, if (icon.isNotEmpty) 'i': icon};

  factory ItemBase.fromJson(String name, Map<String, dynamic> j) => ItemBase(
        name: name,
        part: '${j['p'] ?? ''}',
        level: _num(j['l']).toInt(),
        options: _options(j['o']),
        icon: '${j['i'] ?? ''}',
      );
}

Map<String, double> _options(Object? j) => {for (final e in (j as Map? ?? {}).entries) '${e.key}': _num(e.value)};

/// 메이커에서 만든 아이템. 등록하면 게임 행의 `wishes`에 저장한다
class MadeItem {
  MadeItem({
    required this.id,
    required this.charId,
    required this.slot,
    required this.name,
    this.icon = '',
    this.level = 0,
    this.star = 0,
    Map<String, double>? base,
    Map<String, double>? flame,
    Map<String, double>? scroll,
    this.grade,
    this.addGrade,
    List<String>? lines,
    List<String>? addLines,
    this.price = 0,
    this.date = '',
    this.on = true,
  })  : base = base ?? {},
        flame = flame ?? {},
        scroll = scroll ?? {},
        lines = lines ?? ['', '', ''],
        addLines = addLines ?? ['', '', ''];

  final String id, charId;
  String slot, name, icon;
  int level, star;

  /// 기본 · 추옵 · 주문서
  Map<String, double> base, flame, scroll;
  String? grade, addGrade;

  /// 잠재·에디셔널 세 줄 (없으면 빈 글)
  final List<String> lines, addLines;
  int price;

  /// 가격을 적은 날
  String date;

  /// 살 아이템에서 골라 둔 것
  bool on;

  String get part => ItemBase.partOf(slot);
  Map<String, double> get starred => starOptions(level, part, star, base, scroll);

  Bonus bonus(int charLevel) {
    final b = Bonus();
    for (final m in [base, flame, scroll, starred]) {
      _putMap(b, m);
    }
    for (final l in [...lines, ...addLines]) {
      b.text(l, charLevel);
    }
    return b;
  }

  void setBase(ItemBase b) {
    name = b.name;
    icon = b.icon;
    level = b.level;
    base = {...b.options};
    star = math.min(star, starLimit(level, part));
  }

  /// 지금 끼고 있는 장비를 그대로 옮긴다
  static MadeItem fromWorn(String id, String charId, Map item) {
    final g = GearItem.fromNexon(item.cast<String, dynamic>());
    final etc = optionMap(item['item_etc_option']);
    optionMap(item['item_exceptional_option']).forEach((k, v) => etc[k] = (etc[k] ?? 0) + v);
    List<String> three(String key) => [for (var k = 1; k <= 3; k++) '${item['$key$k'] ?? ''}'];
    return MadeItem(
      id: id,
      charId: charId,
      slot: g.slot,
      name: g.name,
      icon: g.icon,
      level: g.level,
      star: math.min(g.star, starLimit(g.level, ItemBase.partOf(g.slot))),
      base: optionMap(item['item_base_option']),
      flame: optionMap(item['item_add_option']),
      scroll: etc,
      grade: g.grade,
      addGrade: g.addGrade,
      lines: three('potential_option_'),
      addLines: three('additional_potential_option_'),
    );
  }

  Map<String, dynamic> toJson() => {
        'char': charId,
        'slot': slot,
        'name': name,
        if (icon.isNotEmpty) 'icon': icon,
        'level': level,
        'star': star,
        'base': base,
        'flame': flame,
        'scroll': scroll,
        'grade': ?grade,
        'addGrade': ?addGrade,
        'lines': lines,
        'addLines': addLines,
        'price': price,
        'date': date,
        'on': on,
      };

  factory MadeItem.fromJson(String id, Map<String, dynamic> j) {
    List<String> three(Object? v) => [for (var k = 0; k < 3; k++) '${(v as List? ?? const []).elementAtOrNull(k) ?? ''}'];
    return MadeItem(
      id: id,
      charId: '${j['char'] ?? ''}',
      slot: '${j['slot'] ?? ''}',
      name: '${j['name'] ?? ''}',
      icon: '${j['icon'] ?? ''}',
      level: _num(j['level']).toInt(),
      star: _num(j['star']).toInt(),
      base: _options(j['base']),
      flame: _options(j['flame']),
      scroll: _options(j['scroll']),
      grade: j['grade'] as String?,
      addGrade: j['addGrade'] as String?,
      lines: three(j['lines']),
      addLines: three(j['addLines']),
      price: _num(j['price']).toInt(),
      date: '${j['date'] ?? ''}',
      on: j['on'] != false,
    );
  }
}

/// 잠재 한 줄에 고를 수 있는 옵션 ([grade] 등급과 바로 아래 등급, 딜과 상관있는 것만)
List<String> optionLines(JobStats job, String part, int level, String? grade, {bool additional = false}) {
  final rank = gradeRank(grade);
  if (rank == 0) return const [];
  final plus = level >= 250 ? 1 : 0, weapon = const ['무기', '보조무기', '엠블렘'].contains(part);
  final out = <String>[];
  for (final g in [rank - 1, if (rank > 1) rank - 2]) {
    void pct(String name, List<int> values) {
      if (values[g] > 0) out.add('$name +${values[g] + plus}%');
    }

    void flat(String name, List<int> values) {
      if (values[g] > 0) out.add('$name +${values[g] + plus}');
    }

    if (weapon) {
      pct(job.attack, const [3, 6, 9, 12]);
      if (additional) {
        pct('보스 몬스터 데미지', const [0, 0, 12, 18]);
      } else {
        for (final b in g == 3 ? const [40, 35] : (g == 2 ? const [30] : const <int>[])) {
          out
            ..add('보스 몬스터 데미지 +${b + (b == 40 && plus > 0 ? 5 : 0)}%')
            ..add('몬스터 방어율 무시 +$b%');
        }
      }
      pct('데미지', const [3, 6, 9, 12]);
      pct(job.main, const [3, 6, 9, 12]);
      continue;
    }
    if (part == '장갑') {
      if (additional) {
        if (g >= 2) out.add('크리티컬 데미지 +${g == 3 ? 3 : 1}%');
      } else if (g == 3) {
        out.add('크리티컬 데미지 +8%');
      }
    }
    pct(job.main, additional ? const [2, 4, 6, 8] : const [3, 6, 9, 12]);
    pct('올스탯', additional ? const [0, 2, 5, 6] : const [0, 3, 6, 9]);
    for (final s in job.subs) {
      pct(s, additional ? const [2, 4, 6, 8] : const [3, 6, 9, 12]);
    }
    if (additional) {
      flat(job.attack, const [10, 11, 14, 16]);
      if (g >= 2) out.add('캐릭터 기준 9레벨 당 ${job.main} +${g - 1}');
      flat(job.main, const [10, 14, 18, 20]);
    }
  }
  return out;
}

// ── 바꿔 보기 ──

/// 보스 방어율 (%), 페이즈마다 다르면 여럿. 모르는 보스는 380
List<int> bossDefense(String title) {
  final (difficulty, name) = splitBossName(title);
  if (name == '스우') return [difficulty == '익스트림' ? 380 : 300];
  if (name == '감시자 칼로스' && (difficulty == '이지' || difficulty == '노멀')) return const [330, 380];
  return const {'루시드', '윌', '거대 괴수 더스크', '더스크', '진 힐라', '친위대장 듄켈', '듄켈', '검은 마법사', '데미안', '가디언 엔젤 슬라임'}.contains(name)
      ? const [300]
      : const [380];
}

/// 바꿨을 때의 결과
class SwapResult {
  const SwapResult({required this.power, required this.damage, required this.sets, required this.diff});

  /// 지금의 몇 배
  final double power, damage;
  final List<SetChange> sets;

  /// 스탯이 달라지는 만큼 (세트까지)
  final Bonus diff;
}

/// 지금 내 스탯과 장비
class MySpec {
  MySpec._(this.job, this.stats, this.level, this.worn, this._setOffset, this._symbols);

  final JobStats job;
  final Map<String, double> stats;
  final int level;

  /// 자리 → 지금 낀 장비 (넥슨 응답)
  final Map<String, Map> worn;

  /// 이름으로 센 개수와 넥슨이 준 개수의 차이 (모르는 부위가 있을 때 맞춘다)
  final Map<String, int> _setOffset;
  final double _symbols;

  /// 셀 수 없으면 null (제논·데몬어벤져, 스탯을 못 받음)
  static MySpec? of(MapleCharacter c, Map<String, dynamic>? equipment, Map<String, dynamic>? stat, Map<String, dynamic>? sets) {
    final stats = {
      for (final s in (stat?['final_stat'] as List? ?? []).whereType<Map>()) '${s['stat_name']}': _num(s['stat_value']),
    };
    final job = JobStats.of(c.job, stats);
    final worn = {
      for (final i in (equipment?['item_equipment'] as List? ?? []).whereType<Map>()) '${i['item_equipment_slot']}': i,
    };
    if (job == null || worn.isEmpty || (stats[job.attack] ?? 0) <= 0) return null;
    final mine = countSets([for (final i in worn.values) '${i['item_name']}']);
    final offset = <String, int>{};
    for (final s in (sets?['set_effect'] as List? ?? []).whereType<Map>()) {
      final name = '${s['set_name']}'.replaceFirst(RegExp(r'\(.*\)$'), '').trim(), n = _num(s['total_set_count']).toInt();
      if (_setTiers.containsKey(name)) offset[name] = n - (mine[name] ?? 0);
    }
    // 심볼의 주스탯은 %가 안 붙는다. 그랜드 어센틱은 주스탯을 안 준다
    final symbols = c.symbols.fold(
        0.0, (a, s) => a + (s.level <= 0 || s.isGrand ? 0 : (s.isArcane ? 100 * (s.level + 2) : 200 * s.level + 300)));
    return MySpec._(job, stats, c.level, worn, offset, symbols);
  }

  late final Bonus _now = () {
    final b = Bonus();
    for (final i in worn.values) {
      b.addAll(wornBonus(i, level));
    }
    return b;
  }();

  double _stat(String s) => stats[s] ?? 0;

  Map<String, int> _sets(Iterable<String> names) {
    final n = countSets(names);
    for (final e in _setOffset.entries) {
      n[e.key] = math.max(0, (n[e.key] ?? 0) + e.value);
    }
    return n;
  }

  /// [items]를 한꺼번에 꼈을 때. 같은 자리에 둘이면 뒤엣것
  SwapResult swap(Iterable<MadeItem> items, {List<int> defense = const [380]}) {
    final put = {for (final i in items) i.slot: i};
    final plus = Bonus(), minus = Bonus();
    for (final e in put.entries) {
      plus.addAll(e.value.bonus(level));
      if (worn[e.key] case final old?) minus.addAll(wornBonus(old, level));
    }
    final before = _sets([for (final i in worn.values) '${i['item_name']}']);
    final after = _sets([
      for (final e in worn.entries) if (!put.containsKey(e.key)) '${e.value['item_name']}',
      for (final i in put.values) i.name,
    ]);
    final sets = <SetChange>[];
    for (final e in _setTiers.entries) {
      final a = before[e.key] ?? 0, b = after[e.key] ?? 0;
      if (a == b) continue;
      final lo = math.min(a, b), hi = math.max(a, b);
      final options = [for (final t in e.value.entries) if (t.key > lo && t.key <= hi) t.value];
      if (options.isEmpty) continue;
      for (final o in options) {
        (b > a ? plus : minus).text(o, level);
      }
      sets.add(SetChange(e.key, a, b, options));
    }
    final diff = Bonus();
    for (final k in {...plus.v.keys, ...minus.v.keys}) {
      diff.v[k] = plus[k] - minus[k];
    }
    diff.pass = plus.pass / math.max(0.01, minus.pass);
    final power = _index(diff) / _index(Bonus());
    final open = 1 - _stat('방어율 무시').clamp(0, 100) / 100;
    // shortcut: 페이즈마다 똑같이 때린다고 본다. 페이즈별 체력을 알게 되면 그만큼 무게를 준다
    double through(double left) =>
        defense.fold(0.0, (a, d) => a + math.max(0.01, 1 - d / 100 * left.clamp(0, 1))) / defense.length;
    return SwapResult(power: power, damage: power * through(open * diff.pass) / through(open), sets: sets, diff: diff);
  }

  /// 전투력에 비례하는 값
  double _index(Bonus d) {
    double total(String s, double fixed) {
      final rate = _now['$s%'], flat = (_stat(s) - fixed) / (1 + rate / 100);
      return (flat + d[s]) * (1 + (rate + d['$s%']) / 100) + fixed;
    }

    final main = total(job.main, math.min(_symbols, _stat(job.main)));
    final subs = job.subs.fold(0.0, (a, s) => a + total(s, 0));
    return (main * 4 + subs) *
        total(job.attack, 0) *
        (1 + (_stat('데미지') + _stat('보스 몬스터 데미지') + d['데미지'] + d['보공']) / 100) *
        (1.35 + (_stat('크리티컬 데미지') + d['크뎀']) / 100);
  }
}
