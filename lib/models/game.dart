enum ChorePeriod { daily, weekly }

/// 일일/주간 숙제. 게임의 초기화 시각이 지나면 자동으로 미완료 상태가 된다.
class Chore {
  Chore({
    required this.id,
    required this.title,
    required this.period,
    this.lastDone,
    this.bossId,
    this.partySize = 1,
    this.charName,
  });

  final String id;
  String title;
  ChorePeriod period;

  /// 마지막 완료 시각. 저장·동기화는 [DoneMark]로 하고, 여기에는 불러올 때 채운다.
  DateTime? lastDone;

  /// 보스 수확(결정석)이면 [Game.bosses]의 id. 주간 숙제로 취급된다.
  String? bossId;

  /// 파티 인원 — 결정석 판매 금액을 인원수로 나눈다.
  int partySize;

  /// 어느 캐릭터로 잡는지 (주간 결정석 판매 제한은 캐릭터별)
  String? charName;

  bool get isBoss => bossId != null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'period': period.name,
        // 완료 상태(lastDone)는 게임 레코드에 넣지 않고 DoneMark로 따로 동기화한다
        if (bossId != null) 'bossId': bossId,
        if (bossId != null) 'partySize': partySize,
        if (charName != null) 'charName': charName,
      };

  factory Chore.fromJson(Map<String, dynamic> j) => Chore(
        id: j['id'] as String,
        title: j['title'] as String,
        period: ChorePeriod.values.byName(j['period'] as String),
        lastDone: j['lastDone'] == null
            ? null
            : DateTime.parse(j['lastDone'] as String),
        bossId: j['bossId'] as String?,
        partySize: j['partySize'] as int? ?? 1,
        charName: j['charName'] as String?,
      );
}

/// 숙제·보스 완료 체크 한 건. 게임 레코드와 따로 동기화해서
/// 두 기기에서 서로 다른 숙제를 동시에 체크해도 덮어쓰지 않는다.
/// - 일반 숙제: id `done:<choreId>` (최근 완료만)
/// - 보스: id `done:<choreId>:<주 시작일>` (주마다 남아 결정석 수익 기록이 된다)
class DoneMark {
  DoneMark({
    required this.id,
    required this.gameId,
    required this.choreId,
    required this.at,
    this.week,
    this.income,
    this.who,
    this.boss,
    this.power,
  });

  final String id;
  final String gameId;
  final String choreId;
  final DateTime at;

  /// 보스: 주 시작일 'yyyy-MM-dd'
  final String? week;

  /// 보스: 체크할 때의 1인당 수익
  final int? income;

  /// 보스: 잡은 캐릭터 이름 (보스 목록에서 빼도 통계에 누가 벌었는지 남게)
  final String? who;

  /// 보스: 그때 잡은 보스 ('노멀 최초의 대적자'). 난이도를 바꿔도 기록이 섞이지 않게
  final String? boss;

  /// 보스: 잡은 날의 전투력 (어디까지 잡나의 '내가 잡은 기록')
  final int? power;

  /// 수익만 바꾼 사본
  DoneMark withIncome(int v) =>
      DoneMark(id: id, gameId: gameId, choreId: choreId, at: at, week: week, income: v, who: who, boss: boss, power: power);

  static String idFor(Chore c, String weekKey) => c.isBoss ? 'done:${c.id}:$weekKey' : 'done:${c.id}';

  Map<String, dynamic> toJson() => {
        'id': id,
        'gameId': gameId,
        'choreId': choreId,
        'at': at.toIso8601String(),
        if (week != null) 'week': week,
        if (income != null) 'income': income,
        'who': ?who,
        'boss': ?boss,
        'power': ?power,
      };

  factory DoneMark.fromJson(Map<String, dynamic> j) => DoneMark(
        id: j['id'] as String,
        gameId: j['gameId'] as String,
        choreId: j['choreId'] as String,
        at: DateTime.parse(j['at'] as String),
        week: j['week'] as String?,
        income: (j['income'] as num?)?.toInt(),
        who: j['who'] as String?,
        boss: j['boss'] as String?,
        power: (j['power'] as num?)?.toInt(),
      );
}

/// 보스 결정석 판매 가격 (패치마다 바뀌므로 사용자가 입력·수정).
class BossPrice {
  BossPrice({required this.id, required this.name, this.price = 0, this.monthly = false});

  final String id;

  /// 예: '하드 루시드'
  String name;

  /// 결정석 1개 판매가 (메소)
  int price;

  /// 월간 보스 (검은 마법사 등)
  bool monthly;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'price': price,
        if (monthly) 'monthly': true,
      };

  factory BossPrice.fromJson(Map<String, dynamic> j) => BossPrice(
        id: j['id'] as String,
        name: j['name'] as String,
        price: j['price'] as int? ?? 0,
        monthly: j['monthly'] as bool? ?? false,
      );
}

/// 기본 결정석 가격표 (이름, 메소, 월간 여부)
/// 출처: matsu1207.tistory.com/757 "메이플스토리 보스 결정 가격 정리" (2026.10.16 수정, 10/22 변경가 반영)
/// 패치로 가격이 바뀌면 앱의 가격표에서 직접 고치면 된다.
const bossPriceTableDate = '2026.10.22';
const defaultBossPrices = <(String, int, bool)>[
  // 일반 보스
  ('이지 자쿰', 114000, false), ('노멀 자쿰', 349000, false), ('카오스 자쿰', 4040000, false),
  ('이지 매그너스', 411000, false), ('노멀 매그너스', 1160000, false), ('하드 매그너스', 4280000, false),
  ('노멀 힐라', 455000, false), ('하드 힐라', 1280000, false),
  ('카웅', 712000, false),
  ('이지 파풀라투스', 390000, false), ('노멀 파풀라투스', 1200000, false), ('카오스 파풀라투스', 6550000, false),
  ('노멀 피에르', 551000, false), ('카오스 피에르', 4080000, false),
  ('노멀 반반', 551000, false), ('카오스 반반', 4070000, false),
  ('노멀 블러디퀸', 551000, false), ('카오스 블러디퀸', 4070000, false),
  ('노멀 벨룸', 551000, false), ('카오스 벨룸', 4640000, false),
  ('이지 반 레온', 602000, false), ('노멀 반 레온', 830000, false), ('하드 반 레온', 1070000, false),
  ('이지 혼테일', 502000, false), ('노멀 혼테일', 576000, false), ('카오스 혼테일', 770000, false),
  ('이지 아카이럼', 656000, false), ('노멀 아카이럼', 1110000, false),
  ('노멀 핑크빈', 799000, false), ('카오스 핑크빈', 1320000, false),
  ('노멀 시그너스', 1360000, false),
  // 검밑솔
  ('노멀 스우', 8350000, false), ('하드 스우', 48900000, false), ('익스트림 스우', 545000000, false),
  ('노멀 데미안', 8750000, false), ('하드 데미안', 46400000, false),
  ('노멀 가디언 엔젤 슬라임', 12700000, false), ('카오스 가디언 엔젤 슬라임', 71300000, false),
  ('이지 루시드', 14900000, false), ('노멀 루시드', 17800000, false), ('하드 루시드', 59700000, false),
  ('이지 윌', 16100000, false), ('노멀 윌', 20500000, false), ('하드 윌', 73200000, false),
  ('노멀 더스크', 22000000, false), ('카오스 더스크', 66300000, false),
  ('노멀 진 힐라', 67600000, false), ('하드 진 힐라', 100000000, false),
  ('노멀 듄켈', 23700000, false), ('하드 듄켈', 89600000, false),
  ('하드 검은 마법사', 465000000, true), ('익스트림 검은 마법사', 5680000000, true),
  // 그란디스
  ('노멀 선택받은 세렌', 167000000, false), ('하드 선택받은 세렌', 302000000, false),
  ('익스트림 선택받은 세렌', 1840000000, false),
  ('이지 감시자 칼로스', 238000000, false), ('노멀 감시자 칼로스', 479000000, false),
  ('카오스 감시자 칼로스', 1230000000, false), ('익스트림 감시자 칼로스', 4104000000, false),
  ('이지 카링', 320000000, false), ('노멀 카링', 593000000, false), ('하드 카링', 1560000000, false),
  ('익스트림 카링', 4845000000, false),
  ('이지 최초의 대적자', 261000000, false), ('노멀 최초의 대적자', 532000000, false),
  ('하드 최초의 대적자', 1390000000, false), ('익스트림 최초의 대적자', 4712000000, false),
  ('이지 벨로나', 396000000, false), ('노멀 벨로나', 824000000, false), ('하드 벨로나', 2950000000, false),
  ('노멀 찬란한 흉성', 576000000, false), ('하드 찬란한 흉성', 2678000000, false),
  ('노멀 림보', 995000000, false), ('하드 림보', 2385000000, false), ('익스트림 림보', 7500000000, false),
  ('노멀 발드릭스', 1320000000, false), ('하드 발드릭스', 3078000000, false),
  ('익스트림 발드릭스', 9600000000, false),
  ('노멀 유피테르', 1560000000, false), ('하드 유피테르', 5387000000, false),
];

/// 메포 시세 기본값 (원 / 1억 메소, 2026-12 사용자 입력): 본캐 월드(스카니아), 에오스(수수료 1% 뗀 값)
const defaultMainMesoPrice = 2343;
const defaultEosMesoPrice = 1197;

/// 에오스 결정석을 메포로 바꿔 본캐 월드로 넘길 때 실제로 받는 비율 = 에오스 시세 ÷ 본캐 월드 시세
const defaultEosRate = defaultEosMesoPrice / defaultMainMesoPrice;

/// 한 주에 캐릭터 하나가 잡을 수 있는 주간 보스 수 (넥슨 스케줄러의 `weekly_boss_clear_limit_count`)
const weeklyBossLimit = 12;

/// 한 주에 메이플ID 하나가 팔 수 있는 결정석 수 (2026-11-19부터, 월간 보스 제외). 캐릭터당 12개 제한은 2026-09-17에 없어졌다
const weeklyCrystalLimit = 90;

const bossDifficulties = ['이지', '노멀', '하드', '카오스', '익스트림'];

/// '하드 루시드' → ('하드', '루시드'), '카웅' → ('', '카웅')
(String, String) splitBossName(String name) {
  final i = name.indexOf(' ');
  if (i > 0 && bossDifficulties.contains(name.substring(0, i))) {
    return (name.substring(0, i), name.substring(i + 1));
  }
  return ('', name);
}

/// 보스 선택 화면에 나오는 보스와 난이도 (주간 결정석 대상)
class BossDef {
  const BossDef(this.name, this.difficulties, this.icon, {this.monthly = false, this.grandis = false});

  final String name;

  /// `assets/bosses/<icon>.png`
  final String icon;
  final List<String> difficulties;
  final bool monthly;

  /// 그란디스 보스 (세렌 이후)
  final bool grandis;
}

/// 보스 선택 목록. 결정석 4천만 이하(노멀·하드 등)는 뺐다.
/// 단, 노멀 루시드·윌·더스크·진 힐라·듄켈은 남긴다. 하드는 하드 스우부터.
const bossCatalog = <BossDef>[
  BossDef('스우', ['하드', '익스트림'], 'lotus'),
  BossDef('데미안', ['하드'], 'damien'),
  BossDef('가디언 엔젤 슬라임', ['카오스'], 'guardian_angel_slime'),
  BossDef('루시드', ['노멀', '하드'], 'lucid'),
  BossDef('윌', ['노멀', '하드'], 'will'),
  BossDef('더스크', ['노멀', '카오스'], 'gloom'),
  BossDef('진 힐라', ['노멀', '하드'], 'verus_hilla'),
  BossDef('듄켈', ['노멀', '하드'], 'darknell'),
  BossDef('선택받은 세렌', ['노멀', '하드', '익스트림'], 'chosen_seren', grandis: true),
  BossDef('감시자 칼로스', ['이지', '노멀', '카오스', '익스트림'], 'kalos_the_guardian', grandis: true),
  BossDef('최초의 대적자', ['이지', '노멀', '하드', '익스트림'], 'the_first_adversary', grandis: true),
  BossDef('카링', ['이지', '노멀', '하드', '익스트림'], 'kaling', grandis: true),
  BossDef('찬란한 흉성', ['노멀', '하드'], 'radiant_malefic_star', grandis: true),
  BossDef('벨로나', ['이지', '노멀', '하드'], 'bellona', grandis: true),
  BossDef('림보', ['노멀', '하드', '익스트림'], 'limbo', grandis: true),
  BossDef('발드릭스', ['노멀', '하드', '익스트림'], 'baldrix', grandis: true),
  BossDef('유피테르', ['노멀', '하드'], 'jupiter', grandis: true),
  BossDef('검은 마법사', ['하드', '익스트림'], 'black_mage', monthly: true),
];

/// 목록에서 뺀 저가 보스 (예전에 골라 둔 게 있으면 아이콘·해제용으로만 쓴다)
const retiredBossCatalog = <BossDef>[
  BossDef('자쿰', ['카오스'], 'zzakum'),
  BossDef('매그너스', ['하드'], 'magnus'),
  BossDef('파풀라투스', ['카오스'], 'papulatus'),
  BossDef('피에르', ['카오스'], 'pierre'),
  BossDef('반반', ['카오스'], 'von_bon'),
  BossDef('블러디퀸', ['카오스'], 'crimson_queen'),
  BossDef('벨룸', ['카오스'], 'vellum'),
];

/// '난이도 보스' 이름이 지금 보스 선택 목록에 있는지
bool isListedBoss(String name) {
  final (d, boss) = splitBossName(name);
  return bossCatalog.any((b) => b.name == boss && b.difficulties.contains(d));
}

/// 월간 보스인지 ('하드 검은 마법사' 등)
bool isMonthlyBossName(String name) {
  final boss = splitBossName(name).$2;
  return bossCatalog.any((b) => b.name == boss && b.monthly) ||
      defaultBossPrices.any((e) => e.$1 == name && e.$3);
}

/// 보스 이름 → 아이콘 파일 이름 (없으면 null)
String? bossIconOf(String boss) {
  for (final b in [...bossCatalog, ...retiredBossCatalog]) {
    if (b.name == boss) return b.icon;
  }
  return null;
}

enum BossPreset {
  geommilsol('검밑솔'),
  haseikal('하세이칼'),
  nojeoknokal('노적노칼');

  const BossPreset(this.label);
  final String label;
}

/// 프리셋의 (보스, 난이도) 목록. [price]는 '난이도 보스' 이름 → 판매가.
/// 규칙은 maple.ygh.kr 보스 수익 계산기와 같다.
List<(String, String)> presetBosses(BossPreset p, int Function(String name) price) {
  // 검밑솔 보스(자쿰~듄켈)를 가장 높은 난이도로 (스우는 하드), 비싼 순
  final lower = bossCatalog.takeWhile((b) => b.name != '선택받은 세렌').map((b) {
    final d = b.name == '스우' ? '하드' : b.difficulties.last;
    return (b.name, d);
  }).toList()
    ..sort((a, b) => price('${b.$2} ${b.$1}').compareTo(price('${a.$2} ${a.$1}')));
  final geom = lower.take(12).toList();
  final hasei = [
    ...lower.where((e) => e.$1 != '벨룸').take(9),
    ('선택받은 세렌', '하드'),
    ('감시자 칼로스', '이지'),
    ('최초의 대적자', '이지'),
  ];
  return switch (p) {
    BossPreset.geommilsol => geom,
    BossPreset.haseikal => [...hasei, ('검은 마법사', '하드')],
    BossPreset.nojeoknokal => [
        for (final e in hasei)
          if (e.$1 != '파풀라투스' && e.$1 != '스우')
            (e.$1 == '감시자 칼로스' || e.$1 == '최초의 대적자') ? (e.$1, '노멀') : e,
        ('카링', '이지'),
        ('벨로나', '이지'),
        ('검은 마법사', '하드'),
      ],
  };
}

/// 스펙업 목표. 예: "아이템 레벨 1640 → 1680", current=1640, target=1680.
class Goal {
  Goal({
    required this.id,
    required this.title,
    this.start = 0,
    this.current = 0,
    required this.target,
    this.unit = '',
    this.deadline,
    this.autoCharId,
    this.autoMetric,
    this.autoSince,
  });

  final String id;
  String title;
  double start;
  double current;
  double target;
  String unit;
  DateTime? deadline;

  /// 메이플 캐릭터와 연결되면 [current]를 캐릭터 갱신 때 자동으로 채운다.
  String? autoCharId;

  /// 'level' (레벨+경험치%), 'combat' (전투력), 'crystal' (결정석 누적 수익)
  String? autoMetric;

  /// 'crystal' 목표: 이 주(주 시작일) 이후 수익만 합산
  String? autoSince;

  double get progress {
    final span = target - start;
    if (span == 0) return current >= target ? 1 : 0;
    return ((current - start) / span).clamp(0, 1).toDouble();
  }

  bool get achieved => progress >= 1;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'start': start,
        // 결정석 목표의 현재값은 완료 기록에서 계산하므로 저장하지 않는다
        if (autoMetric != 'crystal') 'current': current,
        'target': target,
        'unit': unit,
        'deadline': deadline?.toIso8601String(),
        if (autoCharId != null) 'autoCharId': autoCharId,
        if (autoMetric != null) 'autoMetric': autoMetric,
        if (autoSince != null) 'autoSince': autoSince,
      };

  factory Goal.fromJson(Map<String, dynamic> j) => Goal(
        id: j['id'] as String,
        title: j['title'] as String,
        start: (j['start'] as num? ?? 0).toDouble(),
        current: (j['current'] as num? ?? 0).toDouble(),
        target: (j['target'] as num).toDouble(),
        unit: j['unit'] as String? ?? '',
        deadline: j['deadline'] == null
            ? null
            : DateTime.parse(j['deadline'] as String),
        autoCharId: j['autoCharId'] as String?,
        autoMetric: j['autoMetric'] as String?,
        autoSince: j['autoSince'] as String?,
      );
}

class Game {
  Game({
    required this.id,
    required this.name,
    this.colorValue = 0xFF5C6BC0,
    this.resetHour = 6,
    this.weeklyResetWeekday = DateTime.wednesday,
    List<Goal>? goals,
    List<Chore>? chores,
    List<BossPrice>? bosses,
    Map<String, String>? charWorlds,
    this.eosRate = defaultEosRate,
    this.mainMesoPrice,
    this.eosMesoPrice,
    Map<String, int>? crystalWeeks,
    List<CrystalSpend>? crystalSpent,
    Map<String, int>? itemPrices,
    Map<String, int>? choreTiers,
    this.mapleRev = 0,
    Map<String, String>? walls,
    Map<String, EventStar>? stars,
    Map<String, int>? picks,
    Map<String, String>? itemPriceDates,
    Map<String, Map<String, dynamic>>? wishes,
    Map<String, dynamic>? extra,
  })  : walls = walls ?? {},
        wishes = wishes ?? {},
        stars = stars ?? {},
        picks = picks ?? {},
        itemPriceDates = itemPriceDates ?? {},
        extra = extra ?? {},
        crystalSpent = crystalSpent ?? [],
        itemPrices = itemPrices ?? {},
        choreTiers = choreTiers ?? {},
        goals = goals ?? [],
        chores = chores ?? [],
        bosses = bosses ?? [],
        charWorlds = charWorlds ?? {},
        crystalWeeks = crystalWeeks ?? {};

  final String id;
  String name;
  int colorValue;

  /// 일일 초기화 시각 (0~23). 국내 게임은 대부분 오전 6시.
  int resetHour;

  /// 주간 초기화 요일 (DateTime.monday ~ DateTime.sunday).
  int weeklyResetWeekday;
  final List<Goal> goals;
  final List<Chore> chores;

  /// 보스 결정석 가격표
  final List<BossPrice> bosses;

  /// 캐릭터 이름 → 월드 구분. 'eos'면 에오스 캐릭터 (결정석을 메포로 바꿔 본캐 월드로 넘김)
  final Map<String, String> charWorlds;

  /// 에오스 결정석 → 본캐 월드(스카니아 등) 메소 환산 비율
  double eosRate;

  /// 메포 시세 (원 / 1억 메소). 넣으면 [eosRate]를 에오스 ÷ 본캐로 다시 계산
  int? mainMesoPrice;
  int? eosMesoPrice;

  void setMesoPrices(int main, int eos) {
    mainMesoPrice = main;
    eosMesoPrice = eos;
    eosRate = eos / main;
  }

  /// 화면용 "0.511"
  String get eosRateLabel => eosRate.toStringAsFixed(3);

  /// 매주 파는 결정석 수. 챌린저스 월드는 한도를 따로 세서, 일반 월드와 챌린저스 가운데 많은 쪽을 준다
  int weeklyCrystals(Set<String> challengers) {
    final weekly = activeChores.where((c) => c.isBoss && !isMonthly(c));
    final other = weekly.where((c) => challengers.contains(c.charName)).length;
    final main = weekly.length - other;
    return main > other ? main : other;
  }

  bool isEos(String? charName) => charName != null && charWorlds[charName] == 'eos';

  /// 예전 버전이 저장한 주간 결정석 수익 (주 시작일 → 메소). 이제는 읽기만 한다.
  final Map<String, int> crystalWeeks;

  /// 메소 목표로 만든 아이템의 마지막 가격 (이름 → 메소). 다음에 같은 걸 고르면 채워 준다
  final Map<String, int> itemPrices;

  /// 메이플 숙제 표의 등급 (규칙은 `lib/maple/chore_rows.dart`). 비어 있으면 아직 안 고른 것.
  /// `b:<묶음>`·`c:<이름표>` → 0 꼭 · 1 틈나면 · 2 안 봄, 묶음 안의 것은 3 (묶음을 따라감)
  final Map<String, int> choreTiers;

  // ── 메이플 탭 고도화 (2026-12-30) ──

  /// 아래 네 가지를 아는 버전이 저장했는지 (1). 0인 행을 받으면 옛 버전이 저장한 것이라 내 값을 이어받는다
  int mapleRev;

  /// 캐릭터 id → 다음 벽 ('익스트림 스우' 또는 환산 's:90000')
  final Map<String, String> walls;

  /// 챙기는 이벤트 (넥슨 공지 번호 → 제목·끝나는 날)
  final Map<String, EventStar> stars;

  /// 담은 스펙업 ('캐릭터 id|부위|아이템|별' → 담은 순서)
  final Map<String, int> picks;

  /// [itemPrices]를 적은 날 (이름 → 'yyyy-MM-dd')
  final Map<String, String> itemPriceDates;

  /// 살 아이템 (id → 아이템 메이커가 만든 것, 모양은 `lib/maple/item_maker.dart`의 [MadeItem.toJson])
  final Map<String, Map<String, dynamic>> wishes;

  /// 이 버전이 모르는 필드 (새 버전이 넣은 것). 그대로 다시 저장한다
  final Map<String, dynamic> extra;

  static const _known = {
    'id', 'name', 'colorValue', 'resetHour', 'weeklyResetWeekday', 'goals', 'chores', 'bosses', 'crystalWeeks', 'itemPrices',
    'choreTiers', 'crystalSpent', 'charWorlds', 'eosRate', 'mainMesoPrice', 'eosMesoPrice', 'mapleRev', 'walls', 'stars',
    'picks', 'itemPriceDates', 'wishes', //
  };

  /// 옛 버전이 저장한 행이면 그 버전이 모르는 값을 [mine]에서 이어받는다
  void inheritFrom(Game mine, Map<String, dynamic> row) {
    if (!row.containsKey('choreTiers')) choreTiers.addAll(mine.choreTiers);
    if (mapleRev > 0 || mine.mapleRev == 0) return;
    mapleRev = mine.mapleRev;
    walls.addAll(mine.walls);
    stars.addAll(mine.stars);
    picks.addAll(mine.picks);
    itemPriceDates.addAll(mine.itemPriceDates);
    if (!row.containsKey('wishes')) wishes.addAll(mine.wishes);
    for (final e in mine.extra.entries) {
      extra.putIfAbsent(e.key, () => e.value);
    }
  }

  /// 메소 목표를 달성해서 산 기록 (모은 돈에서 뺀다)
  final List<CrystalSpend> crystalSpent;

  /// 결정석 메소 목표 (리스트 순서 = 우선순위, 위가 1순위)
  List<Goal> get crystalGoals => goals.where((g) => g.autoMetric == 'crystal').toList();

  /// 메소 목표 순서 바꾸기: 결정석 목표들 사이에서 [from]번째를 [to]번째 자리로
  void moveCrystalGoal(int from, int to) {
    final list = crystalGoals;
    if (from == to || from < 0 || from >= list.length) return;
    final g = list.removeAt(from);
    list.insert(to.clamp(0, list.length), g);
    // 다른 목표(레벨·전투력)의 자리는 그대로 두고, 결정석 목표 자리에 새 순서로 채운다
    var i = 0;
    for (var k = 0; k < goals.length; k++) {
      if (goals[k].autoMetric == 'crystal') goals[k] = list[i++];
    }
  }

  /// 달성한 메소 목표를 샀다고 기록하고 지운다 (그 금액은 다음 목표로 넘어가지 않음)
  void buyCrystalGoal(Goal g) {
    final since = _crystalSince();
    crystalSpent.add(CrystalSpend(since: since, amount: (g.current - g.start).round()));
    goals.remove(g);
    if (g.id.startsWith('wish-')) wishes.remove(g.id.substring(5));
  }

  /// 메소 목표 저금이 시작된 주: 가장 먼저 만든 목표의 시작 주
  String _crystalSince() {
    final s = [for (final g in crystalGoals) g.autoSince ?? ''];
    s.sort();
    return s.isEmpty ? '' : s.first;
  }

  /// 비활성화한 캐릭터 이름. 저장하지 않는다 ([AppStore]가 캐릭터를 보고 채운다)
  final Set<String> offNames = {};

  /// 비활성화한 캐릭터 것을 뺀 숙제·보스. 세거나 보여 줄 때는 이것을, 저장·기록 계산에는 [chores]를 쓴다
  Iterable<Chore> get activeChores => offNames.isEmpty ? chores : chores.where((c) => !offNames.contains(c.charName));

  /// 완료 기록(DoneMark)에서 계산한 주간 수익 (월간 보스 제외). 저장하지 않는다.
  final Map<String, int> crystalLive = {};

  /// 완료 기록에서 계산한 월간 보스 수익 (월 키 'M2026-11' → 메소). 저장하지 않는다.
  final Map<String, int> crystalMonthly = {};

  /// 주간 결정석 수익 (예전 기록 + 완료 기록, 같은 주는 완료 기록 우선). 월간 보스는 빠진다.
  Map<String, int> get weekIncome => {...crystalWeeks, ...crystalLive};

  /// 월간 보스(검은 마법사 등)인지. 저장 형식은 주간 숙제 그대로 두고 보스로 구분한다
  /// (예전 앱이 모르는 값을 저장하지 않으려고).
  bool isMonthly(Chore c) {
    if (!c.isBoss) return false;
    final b = bossById(c.bossId);
    return b != null && (b.monthly || isMonthlyBossName(b.name));
  }

  /// 이번 달 시작 시각 (매월 1일, 초기화 시각 기준)
  DateTime monthStart(DateTime now) {
    final s = DateTime(now.year, now.month, 1, resetHour);
    return now.isBefore(s) ? DateTime(now.year, now.month - 1, 1, resetHour) : s;
  }

  /// 월 키 'M2026-11'
  String monthKey(DateTime now) {
    final s = monthStart(now);
    return 'M${s.year}-${s.month.toString().padLeft(2, '0')}';
  }

  /// 숙제의 이번 주기 시작 (월간 보스는 이번 달, 나머지는 일일/주간)
  DateTime periodStartOf(Chore c, DateTime now) => isMonthly(c) ? monthStart(now) : periodStart(c.period, now);

  /// 완료 기록에 쓸 주기 키 (보스: 주 또는 월)
  String markKey(Chore c, DateTime at) => isMonthly(c) ? monthKey(at) : weekKey(at);

  BossPrice? bossById(String? id) {
    for (final b in bosses) {
      if (b.id == id) return b;
    }
    return null;
  }

  /// 겹친 id를 정리한다: 첫 항목은 그대로 두고 나머지에 새 id.
  /// (숙제는 지금까지 첫 항목을 가리켜 왔으므로 동작이 바뀌지 않는다)
  bool fixDuplicateIds(String Function() newId) {
    var changed = false;
    final seen = <String>{};
    for (var i = 0; i < bosses.length; i++) {
      if (!seen.add(bosses[i].id)) {
        final b = bosses[i];
        bosses[i] = BossPrice(id: newId(), name: b.name, price: b.price, monthly: b.monthly);
        changed = true;
      }
    }
    seen.clear();
    for (var i = 0; i < chores.length; i++) {
      if (!seen.add(chores[i].id)) {
        final c = chores[i];
        chores[i] = Chore(
          id: newId(),
          title: c.title,
          period: c.period,
          lastDone: c.lastDone,
          bossId: c.bossId,
          partySize: c.partySize,
          charName: c.charName,
        );
        changed = true;
      }
    }
    return changed;
  }

  /// 기본 가격표 적용: 없는 보스는 추가, 같은 이름은 가격을 최신값으로. 바뀐 개수 반환.
  int applyDefaultBossPrices(String Function() newId) {
    var changed = 0;
    for (final (name, price, monthly) in defaultBossPrices) {
      final i = bosses.indexWhere((b) => b.name == name);
      if (i < 0) {
        bosses.add(BossPrice(id: newId(), name: name, price: price, monthly: monthly));
        changed++;
      } else if (bosses[i].price != price) {
        bosses[i].price = price;
        changed++;
      }
    }
    return changed;
  }

  /// '난이도 보스' 이름의 가격표 항목 (없으면 기본 가격으로 만든다)
  BossPrice bossPriceFor(String name, String Function() newId) {
    for (final b in bosses) {
      if (b.name == name) return b;
    }
    final d = defaultBossPrices.where((e) => e.$1 == name).firstOrNull;
    final b = BossPrice(id: newId(), name: name, price: d?.$2 ?? 0, monthly: d?.$3 ?? isMonthlyBossName(name));
    bosses.add(b);
    return b;
  }

  int priceOf(String name) {
    for (final b in bosses) {
      if (b.name == name) return b.price;
    }
    return defaultBossPrices.where((e) => e.$1 == name).firstOrNull?.$2 ?? 0;
  }

  /// [charName] 캐릭터가 잡는 보스: 보스 이름 → (난이도, 파티 인원, 숙제)
  Map<String, (String, int, Chore)> bossPlanOf(String? charName) => {
        for (final c in chores)
          if (c.isBoss && c.charName == charName && bossById(c.bossId) != null)
            splitBossName(bossById(c.bossId)!.name).$2: (splitBossName(bossById(c.bossId)!.name).$1, c.partySize, c),
      };

  /// 캐릭터의 보스 한 개 설정. [difficulty]가 null이면 뺀다.
  /// 같은 보스의 난이도만 바꾸면 이번 주 완료 상태는 유지한다.
  void setBoss(String? charName, String boss, String? difficulty, int partySize, String Function() newId) {
    final existing = bossPlanOf(charName)[boss]?.$3;
    if (difficulty == null) {
      if (existing != null) chores.remove(existing);
      return;
    }
    final name = difficulty.isEmpty ? boss : '$difficulty $boss';
    final price = bossPriceFor(name, newId);
    if (existing != null) {
      existing
        ..bossId = price.id
        ..title = name
        ..partySize = partySize;
    } else {
      chores.add(Chore(
        id: newId(),
        title: name,
        period: ChorePeriod.weekly,
        bossId: price.id,
        partySize: partySize,
        charName: charName,
      ));
    }
  }

  /// 프리셋 적용: 캐릭터의 보스를 전부 바꾼다 (파티 인원은 1인으로)
  void applyBossPreset(String? charName, BossPreset p, String Function() newId) {
    final keep = presetBosses(p, priceOf);
    final want = {for (final (b, d) in keep) b: d};
    for (final b in bossPlanOf(charName).keys.toList()) {
      if (!want.containsKey(b)) setBoss(charName, b, null, 1, newId);
    }
    for (final (b, d) in keep) {
      setBoss(charName, b, d, bossPlanOf(charName)[b]?.$2 ?? 1, newId);
    }
  }

  /// 공통 숙제를 캐릭터마다 따로 체크하게 나눈다. 첫 캐릭터가 원래 숙제(와 오늘 체크)를 이어받는다
  void splitChore(Chore c, List<String> names, String Function() newId) {
    if (names.isEmpty) return;
    c.charName = names.first;
    chores.insertAll(chores.indexOf(c) + 1, [
      for (final n in names.skip(1)) Chore(id: newId(), title: c.title, period: c.period, charName: n),
    ]);
  }

  /// 캐릭터의 보스 전부 해제
  void clearBosses(String? charName) =>
      chores.removeWhere((c) => c.isBoss && c.charName == charName);

  /// 보스 1회 클리어 수익 (파티 인원으로 나눔)
  int bossIncome(Chore c) {
    final raw = bossIncomeRaw(c);
    return isEos(c.charName) ? (raw * eosRate).round() : raw;
  }

  /// 결정석 1개 판매가를 파티 인원으로 나눈 값 (에오스 환산 전)
  int bossIncomeRaw(Chore c) {
    final b = bossById(c.bossId);
    if (b == null) return 0;
    return b.price ~/ (c.partySize < 1 ? 1 : c.partySize);
  }

  /// 이번 주 키 (주간 초기화 기준 시작일)
  String weekKey(DateTime now) {
    final s = periodStart(ChorePeriod.weekly, now);
    return '${s.year}-${s.month.toString().padLeft(2, '0')}-${s.day.toString().padLeft(2, '0')}';
  }

  /// 이번 주 결정석 수익을 다시 계산해 기록하고, 결정석 목표의 현재값을 맞춘다.
  void recomputeCrystals(DateTime now) {
    final weekly = chores.where((c) => c.isBoss && !isMonthly(c));
    final earned = weekly.where((c) => isChoreDone(c, now)).fold<int>(0, (a, c) => a + bossIncome(c));
    final key = weekKey(now);
    if (earned > 0 || weekIncome.containsKey(key)) crystalLive[key] = earned;
    final monthly = chores.where(isMonthly);
    final mEarned = monthly.where((c) => isChoreDone(c, now)).fold<int>(0, (a, c) => a + bossIncome(c));
    final mKey = monthKey(now);
    if (mEarned > 0 || crystalMonthly.containsKey(mKey)) crystalMonthly[mKey] = mEarned;
    // 메소 목표: 주간 + 월간 합계 (월 키는 그 달 1일로 비교)
    final all = [
      ...weekIncome.entries.map((e) => (e.key, e.value)),
      ...crystalMonthly.entries.map((e) => ('${e.key.substring(1)}-01', e.value)),
    ];
    // 우선순위대로 채운다: 모은 돈(가장 먼저 만든 목표의 시작 주부터, 산 것 빼고)을 1순위부터 다 채우고 남으면 다음으로
    final since = _crystalSince();
    var pool = all.where((e) => e.$1.compareTo(since) >= 0).fold<int>(0, (a, e) => a + e.$2).toDouble() -
        crystalSpent.where((x) => x.since.compareTo(since) >= 0).fold<int>(0, (a, x) => a + x.amount);
    if (pool < 0) pool = 0;
    for (final g in crystalGoals) {
      final need = (g.target - g.start).clamp(0, double.infinity).toDouble();
      final got = pool < need ? pool : need;
      g.current = g.start + got;
      pool -= got;
    }
  }

  /// 메소 목표마다 앞 순위까지 합쳐 남은 금액 (지금 속도로 몇 주 걸리는지 계산용)
  Map<String, double> crystalQueueLeft() {
    var sum = 0.0;
    return {
      for (final g in crystalGoals) g.id: sum += (g.target - g.current).clamp(0, double.infinity),
    };
  }
  /// [now] 기준으로 [period]가 시작된 시각.
  DateTime periodStart(ChorePeriod period, DateTime now) {
    var base = DateTime(now.year, now.month, now.day, resetHour);
    if (now.isBefore(base)) {
      base = DateTime(base.year, base.month, base.day - 1, resetHour);
    }
    if (period == ChorePeriod.weekly) {
      final back = (base.weekday - weeklyResetWeekday + 7) % 7;
      base = DateTime(base.year, base.month, base.day - back, resetHour);
    }
    return base;
  }

  bool isChoreDone(Chore c, DateTime now) =>
      c.lastDone != null && !c.lastDone!.isBefore(periodStartOf(c, now));

  Map<String, dynamic> toJson() => {
        ...extra,
        'id': id,
        'name': name,
        'colorValue': colorValue,
        'resetHour': resetHour,
        'weeklyResetWeekday': weeklyResetWeekday,
        'goals': goals.map((g) => g.toJson()).toList(),
        'chores': chores.map((c) => c.toJson()).toList(),
        if (bosses.isNotEmpty) 'bosses': bosses.map((b) => b.toJson()).toList(),
        if (crystalWeeks.isNotEmpty) 'crystalWeeks': crystalWeeks,
        if (itemPrices.isNotEmpty) 'itemPrices': itemPrices,
        if (choreTiers.isNotEmpty) 'choreTiers': choreTiers,
        if (crystalSpent.isNotEmpty) 'crystalSpent': crystalSpent.map((e) => e.toJson()).toList(),
        if (charWorlds.isNotEmpty) 'charWorlds': charWorlds,
        if (eosRate != defaultEosRate) 'eosRate': eosRate,
        'mainMesoPrice': ?mainMesoPrice,
        'eosMesoPrice': ?eosMesoPrice,
        if (mapleRev > 0) 'mapleRev': mapleRev,
        if (walls.isNotEmpty) 'walls': walls,
        if (stars.isNotEmpty) 'stars': stars.map((k, v) => MapEntry(k, v.toJson())),
        if (picks.isNotEmpty) 'picks': picks,
        if (itemPriceDates.isNotEmpty) 'itemPriceDates': itemPriceDates,
        if (wishes.isNotEmpty) 'wishes': wishes,
      };

  factory Game.fromJson(Map<String, dynamic> j) => Game(
        id: j['id'] as String,
        name: j['name'] as String,
        colorValue: j['colorValue'] as int? ?? 0xFF5C6BC0,
        resetHour: j['resetHour'] as int? ?? 6,
        weeklyResetWeekday:
            j['weeklyResetWeekday'] as int? ?? DateTime.wednesday,
        goals: (j['goals'] as List? ?? [])
            .map((e) => Goal.fromJson(e as Map<String, dynamic>))
            .toList(),
        chores: (j['chores'] as List? ?? [])
            .map((e) => Chore.fromJson(e as Map<String, dynamic>))
            .toList(),
        bosses: (j['bosses'] as List? ?? [])
            .map((e) => BossPrice.fromJson(e as Map<String, dynamic>))
            .toList(),
        charWorlds: (j['charWorlds'] as Map? ?? {}).cast<String, String>(),
        eosRate: (j['eosRate'] as num?)?.toDouble() ?? defaultEosRate,
        mainMesoPrice: (j['mainMesoPrice'] as num?)?.toInt(),
        eosMesoPrice: (j['eosMesoPrice'] as num?)?.toInt(),
        crystalWeeks: (j['crystalWeeks'] as Map? ?? {})
            .map((k, v) => MapEntry(k as String, (v as num).toInt())),
        itemPrices: (j['itemPrices'] as Map? ?? {}).map((k, v) => MapEntry('$k', (v as num).toInt())),
        choreTiers: (j['choreTiers'] as Map? ?? {}).map((k, v) => MapEntry('$k', (v as num).toInt())),
        crystalSpent: [
          for (final e in (j['crystalSpent'] as List? ?? []))
            if (e is Map) CrystalSpend.fromJson(e.cast<String, dynamic>()),
        ],
        mapleRev: (j['mapleRev'] as num?)?.toInt() ?? 0,
        walls: (j['walls'] as Map? ?? {}).map((k, v) => MapEntry('$k', '$v')),
        stars: {
          for (final e in (j['stars'] as Map? ?? {}).entries)
            if (e.value is Map) '${e.key}': EventStar.fromJson((e.value as Map).cast<String, dynamic>()),
        },
        picks: (j['picks'] as Map? ?? {}).map((k, v) => MapEntry('$k', (v as num).toInt())),
        itemPriceDates: (j['itemPriceDates'] as Map? ?? {}).map((k, v) => MapEntry('$k', '$v')),
        wishes: {
          for (final e in (j['wishes'] as Map? ?? {}).entries)
            if (e.value is Map) '${e.key}': (e.value as Map).cast<String, dynamic>(),
        },
        extra: {for (final e in j.entries) if (!_known.contains(e.key)) e.key: e.value},
      );
}

/// 챙기는 이벤트. 제목과 끝나는 날을 같이 둬서, 넥슨 키가 없는 기기의 캘린더에도 나온다
class EventStar {
  const EventStar(this.title, this.end);

  final String title;
  final DateTime end;

  Map<String, dynamic> toJson() => {'t': title, 'e': end.toIso8601String()};

  factory EventStar.fromJson(Map<String, dynamic> j) =>
      EventStar('${j['t'] ?? ''}', DateTime.tryParse('${j['e'] ?? ''}') ?? DateTime(2000));
}

/// 메소 목표를 사서 쓴 돈. [since]는 그때 저금 시작 주 (그 뒤로 모은 돈에서만 뺀다)
class CrystalSpend {
  const CrystalSpend({required this.since, required this.amount});

  final String since;
  final int amount;

  Map<String, dynamic> toJson() => {'since': since, 'amount': amount};

  factory CrystalSpend.fromJson(Map<String, dynamic> j) =>
      CrystalSpend(since: '${j['since'] ?? ''}', amount: (j['amount'] as num? ?? 0).toInt());
}
