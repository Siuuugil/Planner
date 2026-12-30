import '../models/game.dart';
import 'chore_rows.dart';

/// 게임 속 메이플 스케줄러 한 줄 (일일·주간 콘텐츠나 퀘스트)
class SchedulerContent {
  SchedulerContent(this.name, {required this.registered, required this.done});

  /// '[일일 퀘스트] 세르니움 조사' → '세르니움 조사'
  final String name;

  /// 게임 스케줄러에 등록해 둔 것
  final bool registered;
  final bool done;

  factory SchedulerContent.fromNexon(Map j) {
    final raw = '${j['content_name'] ?? ''}';
    final name = raw.replaceFirst(RegExp(r'^\s*\[[^\]]*\]\s*'), '').trim();
    final now = (j['now_count'] as num?) ?? 0, max = (j['max_count'] as num?) ?? 0;
    return SchedulerContent(
      name.isEmpty ? raw : name,
      registered: '${j['registration_flag']}' == 'true',
      // 퀘스트는 횟수가 뜻이 없고 상태("2" = 완료)로만 안다. 상한이 없는(0) 점수형은 한 번이라도 했으면 끝낸 것으로,
      // 단 점수를 모아 가는 '미션'은 알 수 없어서 뺀다
      done: j['type'] == 'quest'
          ? '${j['quest_state']}' == '2'
          : max > 0
              ? now >= max
              : now > 0 && !raw.contains('미션'),
    );
  }
}

/// 게임 스케줄러의 보스 한 줄. 이름·난이도는 앱 보스 목록 말로 바꿔 둔다
class SchedulerBoss {
  SchedulerBoss(this.boss, this.difficulty, {required this.registered, required this.done});

  final String boss;
  final String difficulty;
  final bool registered;
  final bool done;

  String get title => difficulty.isEmpty ? boss : '$difficulty $boss';

  static const _diff = {'easy': '이지', 'normal': '노멀', '노말': '노멀', 'hard': '하드', 'chaos': '카오스', 'extreme': '익스트림'};

  factory SchedulerBoss.fromNexon(Map j) {
    final d = '${j['difficulty'] ?? ''}'.trim();
    final name = '${j['content_name'] ?? ''}'.trim();
    return SchedulerBoss(
      _appName(name),
      _diff[d.toLowerCase()] ?? d,
      registered: '${j['registration_flag']}' == 'true',
      done: '${j['complete_flag']}' == 'true',
    );
  }

  /// '세렌'·'선택받은 세렌' 모두 앱 이름으로. '힐라'와 '진 힐라'가 섞이지 않게 별명은 그란디스 보스만 줄여 본다
  static String _appName(String name) {
    final n = squash(name);
    for (final b in [...bossCatalog, ...retiredBossCatalog]) {
      if (n == squash(b.name) || (b.grandis && n == b.name.split(' ').last)) return b.name;
    }
    return name;
  }
}

/// 띄어쓰기·표기 차이를 없앤 비교용 이름 ('몬스터 파크' = '몬스터파크')
String squash(String s) => s.replaceAll(RegExp(r'\s'), '').replaceAll('컨텐츠', '콘텐츠');

/// 캐릭터 한 명의 게임 스케줄러
class SchedulerState {
  SchedulerState({this.date, this.daily = const [], this.weekly = const [], this.bosses = const [], this.bossCleared = 0, this.bossLimit = 0});

  /// 기준일 'yyyy-MM-dd'
  final String? date;
  final List<SchedulerContent> daily, weekly;
  final List<SchedulerBoss> bosses;
  final int bossCleared, bossLimit;

  factory SchedulerState.fromNexon(Map<String, dynamic> j) {
    List<T> list<T>(String k, T Function(Map) f) => [for (final e in (j[k] as List? ?? []).whereType<Map>()) f(e)];
    final d = '${j['date'] ?? ''}';
    final limit = (j['weekly_boss_clear_limit_count'] as num?)?.toInt() ?? 0;
    return SchedulerState(
      date: d.length >= 10 ? d.substring(0, 10) : null,
      daily: list('daily_contents', SchedulerContent.fromNexon),
      weekly: list('weekly_contents', SchedulerContent.fromNexon),
      bosses: list('boss_contents', SchedulerBoss.fromNexon),
      bossCleared: (j['weekly_boss_clear_count'] as num?)?.toInt() ?? 0,
      bossLimit: limit > 0 ? limit : weeklyCrystalLimit,
    );
  }

  /// 게임 스케줄러에 등록한 숙제 (보스 빼고, 이름표마다 하나)
  late final List<ChoreContent> registered = {
    for (final (p, l) in [(ChorePeriod.daily, daily), (ChorePeriod.weekly, weekly)])
      for (final c in l)
        if (c.registered) ChoreContent(p, c.name).key: ChoreContent(p, c.name),
  }.values.toList();

  /// 숙제 이름표 → 했는지 (등록하지 않은 것도, 지난 기록용)
  Map<String, bool> get doneByKey {
    final out = <String, bool>{};
    for (final (p, l) in [(ChorePeriod.daily, daily), (ChorePeriod.weekly, weekly)]) {
      for (final c in l) {
        final k = ChoreContent(p, c.name).key;
        out[k] = (out[k] ?? false) || c.done;
      }
    }
    return out;
  }

  /// 게임에서 끝난 앱 숙제·보스 ([charName] 것만). 보스는 난이도까지 같아야 한다 (수익이 달라서)
  List<Chore> doneChores(Game g, String charName, DateTime now) {
    final bossDone = {for (final b in bosses) if (b.done) b.title};
    final done = doneByKey;
    return [
      for (final c in g.chores)
        if (c.charName == charName && _current(g, c, now))
          if (c.isBoss ? bossDone.contains(g.bossById(c.bossId)?.name) : done[ChoreContent(c.period, c.title).key] == true) c,
    ];
  }

  /// 초기화 전 자료로 이번 주기를 체크하지 않게
  bool _current(Game g, Chore c, DateTime now) {
    if (date == null) return true;
    final s = g.periodStartOf(c, now);
    return DateTime.parse(date!).compareTo(DateTime(s.year, s.month, s.day)) >= 0;
  }

  /// 게임 스케줄러에 등록했는데 앱에는 아직 없는 숙제 (이 캐릭터 것이나 공통으로 이미 있으면 뺌)
  List<(ChorePeriod, String)> newChores(Game? g, String charName) {
    bool has(ChorePeriod p, String n) =>
        g?.chores.any((c) =>
            !c.isBoss &&
            c.period == p &&
            (c.charName == null || c.charName == charName) &&
            ChoreContent(p, c.title).key == ChoreContent(p, n).key) ??
        false;
    return [
      for (final c in daily) if (c.registered && !has(ChorePeriod.daily, c.name)) (ChorePeriod.daily, c.name),
      for (final c in weekly) if (c.registered && !has(ChorePeriod.weekly, c.name)) (ChorePeriod.weekly, c.name),
    ];
  }

  /// 등록했거나 이미 잡았는데 앱 보스 목록에 없는 보스 (앱에서 고를 수 있는 보스만, 보스마다 하나: 잡은 것 → 비싼 것)
  List<SchedulerBoss> newBosses(Game? g, String charName) {
    final have = g?.bossPlanOf(charName).keys.toSet() ?? {};
    int price(SchedulerBoss b) =>
        g?.priceOf(b.title) ?? defaultBossPrices.where((e) => e.$1 == b.title).firstOrNull?.$2 ?? 0;
    final best = <String, SchedulerBoss>{};
    for (final b in bosses) {
      if (!(b.registered || b.done) || !isListedBoss(b.title) || have.contains(b.boss)) continue;
      final old = best[b.boss];
      if (old == null || (b.done && !old.done) || (b.done == old.done && price(b) > price(old))) best[b.boss] = b;
    }
    return best.values.toList();
  }

  /// [newChores]·[newBosses]를 앱에 넣는다. 넣은 개수 (commit은 부르는 쪽에서).
  /// 화면에서는 [bossesOnly]로만 쓴다: 숙제는 등급을 고른 것만 `addKnownChores`가 넣는다
  int importInto(Game g, String charName, String Function() newId, {bool bossesOnly = false}) {
    final chores = bossesOnly ? const <(ChorePeriod, String)>[] : newChores(g, charName), boss = newBosses(g, charName);
    for (final (p, n) in chores) {
      g.chores.add(Chore(id: newId(), title: n, period: p, charName: charName));
    }
    for (final b in boss) {
      g.setBoss(charName, b.boss, b.difficulty, 1, newId);
    }
    return chores.length + boss.length;
  }
}
