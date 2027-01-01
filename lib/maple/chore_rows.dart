import '../models/game.dart';
import '../models/maple_character.dart';
import 'scheduler.dart';

/// 메이플 숙제 표의 규칙 (화면은 `lib/screens/chore_table.dart`).
///
/// 숙제([Chore])는 지금까지처럼 캐릭터마다 하나씩 저장하고, 여기서 줄로 묶어 캐릭터를 한 표에 모은다.
/// 등급은 [Game.choreTiers]에 줄마다 한 번만 적고 모든 캐릭터에 같이 쓴다.
enum ChoreTier {
  must('꼭'),
  later('틈나면'),
  hidden('안 봄');

  const ChoreTier(this.label);
  final String label;
}

/// [Game.choreTiers]에서 '묶음을 따라감' (0~2는 [ChoreTier])
const followsBundle = 3;

/// 여러 숙제를 한 줄로 묶는 것
class ChoreBundle {
  const ChoreBundle(this.id, this.name, this.period, this.parts, {this.unit = '남은 수', this.symbol = false});

  final String id;
  final String name;
  final ChorePeriod period;

  /// 이름에 이 말이 들어 있으면 이 묶음 (심볼은 지역 이름)
  final List<String> parts;

  /// 이름 밑 작은 글
  final String unit;
  final bool symbol;

  String get key => 'b:$id';
}

const choreBundles = [
  ChoreBundle('gr', '그란디스 심볼', ChorePeriod.daily,
      ['세르니움', '아르크스', '오디움', '도원경', '아르테리아', '카르시온', '탈라하트', '기어드락'],
      unit: '남은 지역 수', symbol: true),
  ChoreBundle('ar', '아케인리버 심볼', ChorePeriod.daily, ['소멸의 여로', '츄츄 아일랜드', '레헬른', '아르카나', '모라스', '에스페라'],
      unit: '남은 지역 수', symbol: true),
  ChoreBundle('ep', '에픽 던전', ChorePeriod.weekly, ['하이마운틴', '앵글러 컴퍼니', '악몽선경', '아우룸 레기스']),
  ChoreBundle('aw', '아케인리버 주간', ChorePeriod.weekly,
      ['에르다 스펙트럼', '배고픈 무토', '미드나잇 체이서', '스피릿 세이비어', '엔하임 디펜스', '프로텍트 에스페라']),
  ChoreBundle('hv', '헤이븐·크리티아스·세계수', ChorePeriod.weekly,
      ['크리티아스', '헤이븐', '꾸준한 의뢰', '타락한 세계수', '성실한 조사']),
  ChoreBundle('tn', '테네브리스 일일', ChorePeriod.daily, ['문브릿지', '고통의 미궁', '리멘']),
];

/// [Game.choreTiers]에 처음 고르기([presetTiers])를 마쳤다는 표시. 없으면 처음 보는 숙제도 묻지 않고 그대로 넣는다
const _pickedKey = 'picked';

bool tiersPicked(Game g) => g.choreTiers.containsKey(_pickedKey);

/// 만렙 심볼의 일일 퀘스트를 모으는 줄
const maxedSymbolKey = 'b:mx';

/// 넥슨 이름이 길거나 낯선 것만 짧게
const _short = {'길드주간미션포인트': '길드 주간 미션', '주간드래곤퇴치': '유니온 드래곤'};

/// 묶음이 아닌 줄의 순서 (없는 것은 그 뒤에 들어온 순서로)
const _order = ['몬스터파크', '무릉도장', '지하수로', '길드주간미션포인트', '시즌보스힐데', '익스트림몬스터파커', '주간드래곤퇴치', '플래그레이스'];

/// 숙제 하나의 이름표: 어느 묶음의 무엇인지. [key]는 '일일·주간 + 이름'(심볼은 지역 이름만 남겨 말이 달라도 같게)
class ChoreContent {
  ChoreContent._(this.period, this.title, this.bundle, this.region) : key = '${period == ChorePeriod.daily ? 'd' : 'w'}:${squash(region ?? title)}';

  factory ChoreContent(ChorePeriod period, String title) {
    final n = squash(title);
    for (final b in choreBundles) {
      if (b.period != period) continue;
      for (final p in b.parts) {
        if (n.contains(squash(p))) return ChoreContent._(period, title, b, b.symbol ? p : null);
      }
    }
    // 아직 목록에 없는 새 지역의 심볼 ([MapleService.syncSymbolChore]가 '○○ 심볼'로 넣은 것)
    if (period == ChorePeriod.daily && n.length > 2 && n.endsWith('심볼')) {
      return ChoreContent._(period, title, choreBundles.first, title.replaceFirst(RegExp(r'\s*심볼\s*$'), ''));
    }
    return ChoreContent._(period, title, null, null);
  }

  final ChorePeriod period;
  final String title;
  final ChoreBundle? bundle;

  /// 심볼 지역 이름
  final String? region;
  final String key;

  /// [Game.choreTiers]의 이 숙제 칸
  String get tierKey => 'c:$key';

  /// 화면 이름 (심볼은 지역 이름)
  String get label => region ?? _short[squash(title)] ?? title;

  /// 묶음에서 떨어져 나와 혼자 한 줄일 때의 이름
  String get aloneName => region == null ? label : '$region 심볼 일일';

  /// 이 숙제가 들어갈 줄
  String rowKey(Map<String, int> tiers) {
    final own = tiers[tierKey];
    return bundle == null || (own != null && own < followsBundle) ? tierKey : bundle!.key;
  }
}

ChoreTier tierOf(Map<String, int> tiers, String rowKey) {
  final v = tiers[rowKey];
  if (v != null && v < ChoreTier.values.length) return ChoreTier.values[v];
  return rowKey == maxedSymbolKey ? ChoreTier.hidden : ChoreTier.must;
}

/// 표의 한 줄
class ChoreRow {
  ChoreRow(this.key, this.name, this.period, this.tier, this.bundle, this._at);

  final String key;
  final String name;
  final ChorePeriod period;
  final ChoreTier tier;
  final ChoreBundle? bundle;
  final int _at;

  /// 캐릭터 이름 → 그 캐릭터의 숙제 (표의 한 칸)
  final Map<String, List<Chore>> cells = {};

  /// 이 줄에 들어온 숙제 종류 (이름표 → 화면 이름)
  final Map<String, String> contents = {};

  /// 게임 스케줄러에 등록된 줄 수 (캐릭터마다 센다)
  int registered = 0;

  bool get maxed => key == maxedSymbolKey;

  /// 표에서 이름 밑에 남은 수를 적는 줄인지
  bool get grouped => bundle != null || maxed || cells.values.any((l) => l.length > 1);
}

/// 만렙이라 할 필요가 없는 심볼 지역인지
bool isMaxedRegion(MapleCharacter c, String region) =>
    c.symbols.any((s) => s.isMax && squash(s.region).contains(squash(region)));

/// 숙제를 줄로 묶는다. [states](캐릭터 id → 게임 스케줄러)를 주면 앱에 안 넣은 것도 줄에 센다 (정리 화면용).
/// 아직 등급을 안 고른 '새로 들어온 것'은 [withNew]일 때만 센다
List<ChoreRow> buildChoreRows(Game g, List<MapleCharacter> chars,
    {Map<String, SchedulerState> states = const {}, bool withNew = false}) {
  final byName = {for (final c in chars) c.name: c};
  final rows = <String, ChoreRow>{};
  ChoreRow rowOf(ChoreContent x, MapleCharacter c) {
    final maxed = x.region != null && isMaxedRegion(c, x.region!);
    final key = maxed ? maxedSymbolKey : x.rowKey(g.choreTiers);
    final bundle = key == x.bundle?.key ? x.bundle : null;
    final i = _order.indexOf(squash(x.title));
    return rows.putIfAbsent(
        key,
        () => ChoreRow(
              key,
              maxed ? '이미 만렙인 심볼' : bundle?.name ?? (x.bundle == null ? x.label : x.aloneName),
              x.period,
              tierOf(g.choreTiers, key),
              bundle,
              bundle != null ? choreBundles.indexOf(bundle) : (i >= 0 ? 100 + i : 200 + rows.length),
            ))
      ..contents[x.key] = x.label;
  }

  final have = <String>{};
  for (final c in g.chores) {
    final who = byName[c.charName];
    if (c.isBoss || who == null) continue;
    final x = ChoreContent(c.period, c.title);
    have.add(x.key);
    (rowOf(x, who).cells[who.name] ??= []).add(c);
  }
  for (final c in chars) {
    for (final x in states[c.id]?.registered ?? const <ChoreContent>[]) {
      final fresh = !withNew && tiersPicked(g) && !g.choreTiers.containsKey(x.tierKey) && !have.contains(x.key);
      if (fresh && (x.region == null || !isMaxedRegion(c, x.region!))) continue;
      rowOf(x, c).registered++;
    }
  }
  return rows.values.toList()
    ..sort((a, b) => a.period != b.period ? a.period.index - b.period.index : a._at.compareTo(b._at));
}

/// 캐릭터가 안 정해졌거나 목록에 없는 이름의 숙제 (한 번 체크하면 끝)
List<Chore> commonChores(Game g, List<MapleCharacter> chars) {
  final names = {for (final c in chars) c.name};
  return g.activeChores.where((c) => !c.isBoss && !names.contains(c.charName)).toList();
}

/// 알림·위젯·오늘 화면이 세는 숙제 한 칸
typedef ChoreCell = ({String name, String? charName, ChorePeriod period, List<Chore> chores});

/// '꼭' 하는 숙제를 표와 같은 칸으로 (보스 빼고). 메이플이 아닌 게임은 숙제마다 한 칸
List<ChoreCell> choreCells(Game g, List<MapleCharacter> chars) {
  if (!g.name.contains('메이플')) {
    return [
      for (final c in g.activeChores)
        if (!c.isBoss) (name: c.title, charName: c.charName, period: c.period, chores: [c]),
    ];
  }
  return [
    for (final r in buildChoreRows(g, chars))
      if (r.tier == ChoreTier.must)
        for (final e in r.cells.entries) (name: r.name, charName: e.key, period: r.period, chores: e.value),
    for (final c in commonChores(g, chars)) (name: c.title, charName: c.charName, period: c.period, chores: [c]),
  ];
}

extension ChoreCellX on ChoreCell {
  Iterable<Chore> left(Game g, DateTime now) => chores.where((c) => !g.isChoreDone(c, now));
  bool done(Game g, DateTime now) => left(g, now).isEmpty;
}

// ── 새로 들어온 것 ──

/// 게임에서 새로 보였는데 아직 등급을 안 고른 것
class NewChore {
  NewChore({required this.row, required this.name, required this.why, required this.suggest});

  /// 고르면 등급이 적힐 줄 (묶음 전체가 처음이면 묶음, 묶음에 하나 더 생긴 거면 그 숙제)
  final String row;
  final String name;
  final String why;
  final ChoreTier suggest;
  final List<(MapleCharacter, ChoreContent)> items = [];
}

/// 캐릭터가 지금 할 수 있는 것: 게임 스케줄러에 등록한 것 + 만렙이 아닌 심볼. 만렙 심볼은 뺀다
List<ChoreContent> openContents(MapleCharacter c, SchedulerState? s, {bool symbols = true}) {
  final out = <String, ChoreContent>{};
  for (final x in s?.registered ?? const <ChoreContent>[]) {
    if (x.region == null || !isMaxedRegion(c, x.region!)) out[x.key] = x;
  }
  if (symbols) {
    for (final m in c.symbols.where((m) => !m.isMax)) {
      final x = ChoreContent(ChorePeriod.daily, symbolChoreTitle(m));
      out.putIfAbsent(x.key, () => x);
    }
  }
  return out.values.toList();
}

String symbolChoreTitle(MapleSymbol s) => '${s.region} 심볼';

List<NewChore> newChoresOf(Game g, List<MapleCharacter> chars, Map<String, SchedulerState> states,
    {bool symbols = true, ChoreTier Function(ChoreRow row)? suggest}) {
  final tiers = g.choreTiers;
  if (!tiersPicked(g)) return const [];
  final have = {for (final c in g.chores) if (!c.isBoss) ChoreContent(c.period, c.title).key};
  final out = <String, NewChore>{};
  Map<String, ChoreRow>? rows;
  for (final c in chars) {
    for (final x in openContents(c, states[c.id], symbols: symbols)) {
      if (tiers.containsKey(x.tierKey) || have.contains(x.key)) continue;
      final b = x.bundle;
      final joins = b != null && (tiers.containsKey(b.key) || have.any((k) => _inBundle(g, k, b)));
      final row = b != null && !joins ? b.key : x.tierKey;
      final item = out.putIfAbsent(row, () {
        rows ??= {for (final r in buildChoreRows(g, chars, states: states, withNew: true)) r.key: r};
        final r = rows![b?.key ?? row];
        return NewChore(
          row: row,
          name: b == null ? x.label : (joins ? x.aloneName : b.name),
          why: !joins
              ? '게임 스케줄러에 새로 생겼어요.'
              : b.symbol
                  ? '${withJosa(c.name, '이', '가')} 새로 열었어요. 다른 심볼은 "${tierOf(tiers, b.key).label}"${josa(tierOf(tiers, b.key).label, '이에요', '예요')}.'
                  : '"${b.name}"에 새로 생겼어요.',
          suggest: joins ? tierOf(tiers, b.key) : (r == null ? null : suggest?.call(r)) ?? ChoreTier.hidden,
        );
      });
      item.items.add((c, x));
    }
  }
  return out.values.toList();
}

bool _inBundle(Game g, String key, ChoreBundle b) => g.chores.any((c) {
      if (c.isBoss) return false;
      final x = ChoreContent(c.period, c.title);
      return x.key == key && x.bundle == b;
    });

/// 받침에 맞는 조사
String josa(String word, String withFinal, String without) {
  final c = word.isEmpty ? 0 : word.codeUnitAt(word.length - 1);
  return c >= 0xAC00 && c <= 0xD7A3 && (c - 0xAC00) % 28 > 0 ? withFinal : without;
}

String withJosa(String word, String a, String b) => '$word${josa(word, a, b)}';

/// 새로 들어온 것의 등급을 고른다 (숙제 만들기는 [addKnownChores])
void chooseNew(Game g, NewChore n, ChoreTier tier) {
  for (final (_, x) in n.items) {
    final b = x.bundle;
    if (b == null) {
      g.choreTiers[x.tierKey] = tier.index;
    } else if (n.row == b.key) {
      g.choreTiers[b.key] = tier.index;
      g.choreTiers[x.tierKey] = followsBundle;
    } else {
      // 묶음과 같은 등급이면 묶음에 넣고, 다르면 혼자 한 줄
      g.choreTiers[x.tierKey] = tierOf(g.choreTiers, b.key) == tier ? followsBundle : tier.index;
    }
  }
}

/// 이미 고른 것('안 봄' 빼고) 가운데 그 캐릭터에 아직 없는 숙제를 만든다. 만든 개수 (commit은 부르는 쪽에서)
int addKnownChores(Game g, MapleCharacter c, SchedulerState? s, String Function() newId, {bool symbols = true}) {
  if (!tiersPicked(g)) return 0;
  final have = {
    for (final x in g.chores)
      if (!x.isBoss && (x.charName == null || x.charName == c.name)) ChoreContent(x.period, x.title).key,
  };
  var n = 0;
  for (final x in openContents(c, s, symbols: symbols)) {
    if (have.contains(x.key) || !g.choreTiers.containsKey(x.tierKey)) continue;
    if (tierOf(g.choreTiers, x.rowKey(g.choreTiers)) == ChoreTier.hidden) continue;
    final symbol = x.region != null;
    g.chores.add(Chore(
      id: symbol ? symbolChoreId(c, x.region!) : newId(),
      title: symbol ? '${x.region} 심볼' : x.title,
      period: x.period,
      charName: c.name,
    ));
    n++;
  }
  return n;
}

/// 심볼 일일 숙제의 id: 캐릭터와 지역으로 정해져 있어 여러 기기에서 겹치지 않는다
String symbolChoreId(MapleCharacter c, String region) => 'sym-${c.id}-${squash(region)}';

/// 처음 고르기: 지금 앱에 있거나 게임에 등록된 것을 모두 '본 것'으로 적고, 줄마다 [tier]로 고른다 (이미 손으로 고른 줄은 그대로)
void presetTiers(Game g, List<MapleCharacter> chars, Map<String, SchedulerState> states, ChoreTier Function(ChoreRow row) tier) {
  final rows = buildChoreRows(g, chars, states: states);
  g.choreTiers[_pickedKey] = 1;
  for (final r in rows) {
    if (r.maxed) continue;
    g.choreTiers.putIfAbsent(r.key, () => tier(r).index);
    if (r.bundle != null) {
      for (final k in r.contents.keys) {
        g.choreTiers['c:$k'] = followsBundle;
      }
    }
  }
}

// ── 지난 14일 기록 ──

const historyDays = 14;

/// 캐릭터 id → 날짜 'yyyy-MM-dd' → 숙제 이름표 → 했는지. 접속하지 않은 날은 빈 칸('모름')
typedef ChoreHistory = Map<String, Map<String, Map<String, bool>>>;

typedef RowHistory = ({List<bool?> days, int hit, int known});

/// 한 줄을 지난 [historyDays]일 동안 얼마나 했는지. [days]는 오래된 날부터, null은 자료가 없는 날.
/// 어느 캐릭터로든 하나라도 했으면 한 것으로 본다. 주간은 [hit]가 끝낸 주의 수 (최대 2)
RowHistory rowHistory(Game g, ChoreRow r, ChoreHistory h, DateTime today) {
  String key(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final days = <bool?>[];
  var weeks = 0;
  bool? prev;
  String? week;
  for (var k = historyDays; k >= 1; k--) {
    final d = DateTime(today.year, today.month, today.day - k);
    final data = [for (final c in h.values) ?c[key(d)]].where((m) => m.isNotEmpty);
    final bool? on = data.isEmpty ? null : data.any((m) => r.contents.keys.any((x) => m[x] == true));
    days.add(on);
    if (on == null) continue;
    final w = g.weekKey(DateTime(d.year, d.month, d.day, 23));
    if (on && (prev != true || w != week)) weeks++;
    prev = on;
    week = w;
  }
  final known = days.nonNulls.length;
  return (
    days: days,
    hit: r.period == ChorePeriod.daily ? days.where((x) => x == true).length : (weeks > 2 ? 2 : weeks),
    known: known,
  );
}

/// 기록으로 고르는 등급: 일일은 자료 있는 날의 70% 이상이면 꼭, 20% 이상이면 틈나면. 주간은 두 주 다 했으면 꼭, 한 주면 틈나면
ChoreTier suggestTier(ChoreRow r, RowHistory h) => switch (r.period) {
      _ when h.known == 0 => ChoreTier.must,
      ChorePeriod.daily => h.hit >= h.known * 0.7
          ? ChoreTier.must
          : h.hit >= h.known * 0.2
              ? ChoreTier.later
              : ChoreTier.hidden,
      ChorePeriod.weekly => h.hit >= 2 ? ChoreTier.must : (h.hit == 1 ? ChoreTier.later : ChoreTier.hidden),
    };

/// 이 줄이 넥슨 기록에 한 번이라도 나온 것인지 (아니면 직접 적은 숙제)
bool inHistory(ChoreRow r, ChoreHistory h) =>
    r.registered > 0 || h.values.any((d) => d.values.any((m) => r.contents.keys.any(m.containsKey)));
