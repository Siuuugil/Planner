import '../models/game.dart';

/// 보스마다 '어디까지 잡나'의 근거. **유저가 쓴 글을 손으로 옮긴 어림값**이라 화면에는 늘 글 이름과 날짜를 같이 적는다.
/// 패치로 달라지면 이 파일의 숫자와 [cutPostDate]만 고치면 된다. 사이트에서 자동으로 가져오지 않는다.
///
/// - 전투력 컷: 게임지식 블로그 (도핑하고 혼자 여유 있게 잡는 기준)
/// - 환산 컷과 체력: 나무위키 보스 티어 문서
const cutPostName = '게임지식 블로그', cutPostDate = '2026년 12월 19일', cutPostShort = '12월 19일';
const scorePostName = '나무위키 보스 티어 문서';

class BossCut {
  const BossCut(this.title, this.short, this.low, this.high, {this.score, this.hp, this.points = 0, this.season = false});

  /// 앱 보스 목록의 이름 ('노멀 최초의 대적자')
  final String title;

  /// 격자에 쓰는 짧은 이름 ('대적자')
  final String short;

  /// 전투력 컷 (아래, 위)
  final int low, high;

  /// 환산 컷 (만)
  final double? score;

  /// 체력 (조)
  final double? hp;

  /// 챌린저스 월드에서 혼자 잡을 때 점수
  final int points;

  /// 챌린저스 월드에만 있는 시즌 보스
  final bool season;

  String get difficulty => splitBossName(title).$1;
  String get name => splitBossName(title).$2;
}

/// 센 보스부터
const bossCuts = <BossCut>[
  BossCut('노멀 찬란한 흉성', '흉성', 270000000, 290000000, score: 6.8, hp: 2235.84, points: 15000),
  BossCut('익스트림 스우', '스우', 240000000, 280000000, score: 6.4, hp: 1227.858, points: 15000),
  BossCut('익스트림 힐데', '힐데', 230000000, 270000000, points: 13000, season: true),
  BossCut('노멀 최초의 대적자', '대적자', 180000000, 180000000, score: 5.2, hp: 1118.7, points: 12000),
  BossCut('노멀 감시자 칼로스', '칼로스', 150000000, 150000000, score: 4.8, hp: 705.408, points: 10000),
  BossCut('하드 힐데', '힐데', 150000000, 150000000, points: 9000, season: true),
  BossCut('이지 벨로나', '벨로나', 120000000, 120000000, score: 4.3, hp: 779, points: 9000),
  BossCut('이지 카링', '카링', 100000000, 100000000, score: 4.0, hp: 531.085, points: 9000),
  BossCut('하드 선택받은 세렌', '세렌', 85000000, 85000000, hp: 327.957, points: 8000),
  BossCut('이지 최초의 대적자', '대적자', 68000000, 68000000, hp: 386.46, points: 7000),
  BossCut('이지 감시자 칼로스', '칼로스', 53000000, 53000000, hp: 238.476, points: 7000),
  BossCut('노멀 선택받은 세렌', '세렌', 38000000, 38000000, hp: 141.164, points: 6000),
  BossCut('하드 루시드', '루시드', 30000000, 30000000, hp: 87.732, points: 2000),
  BossCut('하드 진 힐라', '진힐라', 28000000, 28000000, hp: 122.451, points: 3000),
  BossCut('카오스 더스크', '더스크', 23000000, 23000000, hp: 86, points: 2500),
  BossCut('노멀 진 힐라', '진힐라', 19000000, 19000000, hp: 61.226, points: 2000),
  BossCut('하드 스우', '스우', 14000000, 14000000, hp: 22.8, points: 1500),
];

BossCut? cutOf(String title) => bossCuts.where((b) => b.title == title).firstOrNull;

/// 이 캐릭터 월드에서 볼 사다리 (시즌 보스는 챌린저스 월드에서만)
List<BossCut> ladderFor(String world) => [
      for (final b in bossCuts)
        if (!b.season || world.contains('챌린저스')) b,
    ];

/// 격자·사다리에 쓰는 짧은 보스 이름
String shortBoss(String boss) =>
    bossCuts.where((b) => b.name == boss).firstOrNull?.short ??
    const {'가디언 엔젤 슬라임': '가엔슬', '검은 마법사': '검마', '블러디퀸': '블러디퀸'}[boss] ??
    boss.split(' ').last;

/// 판정: 여유 / 될 만해요 / 빠듯해요 / 더 필요
enum CutLevel { easy, ok, tight, short }

(CutLevel, int) judgeCut(BossCut b, int power) {
  if (power <= 0) return (CutLevel.short, 0);
  final r = power / b.low;
  final need = ((1 / r - 1) * 100).ceil();
  if (r >= 1.25) return (CutLevel.easy, 0);
  if (r >= 1) return (CutLevel.ok, 0);
  return (r >= 0.85 ? CutLevel.tight : CutLevel.short, need);
}

/// 전투력 1.82억 → '1.82억', 2.4억 → '2.4억', 3120만 → '3120만'
String powerText(num v) {
  if (v < 10000000) return v < 10000 ? '${v.round()}' : '${v ~/ 10000}만';
  var t = (v / 100000000).toStringAsFixed(2);
  if (t.endsWith('0')) t = t.substring(0, t.length - 1);
  return '$t억';
}

String cutText(BossCut b) => b.low == b.high ? powerText(b.low) : '${powerText(b.low)}~${powerText(b.high)}';

// ── 다음 벽 ──

/// 다음 벽 하나: 보스이거나 환산 점수
class Wall {
  const Wall.boss(BossCut this.cut) : score = null;
  const Wall.score(int this.score) : cut = null;

  final BossCut? cut;
  final int? score;

  /// 저장하는 이름
  String get key => cut?.title ?? 's:$score';
  String get label => cut?.title ?? '환산 ${_man(score!)}';

  static String _man(int v) => v % 10000 == 0 ? '${v ~/ 10000}만' : '${v ~/ 10000}만 ${v % 10000}';

  static Wall? parse(String? key) {
    if (key == null) return null;
    if (key.startsWith('s:')) {
      final n = int.tryParse(key.substring(2));
      return n == null || n <= 0 ? null : Wall.score(n);
    }
    final c = cutOf(key);
    return c == null ? null : Wall.boss(c);
  }
}

const _scoreSteps = [10000, 20000, 30000, 50000, 90000, 110000, 130000, 150000, 200000, 250000, 300000];

/// 고를 수 있는 다음 벽 넷: 전투력 바로 위의 보스 둘(시즌 보스는 뺀다)과 환산 둘. 고른 것이 여기 없으면 맨 앞에 넣는다
List<Wall> wallOptions({required int power, required int? score, String? chosen}) {
  final bosses = [for (final b in bossCuts.reversed) if (!b.season && b.low > power) Wall.boss(b)].take(2).toList();
  // 적은 환산이 없으면 다음 보스의 환산 컷 언저리부터
  final from = score ?? ((bosses.firstOrNull?.cut?.score ?? 2) * 10000).round();
  final scores = [for (final s in _scoreSteps) if (s > from) Wall.score(s)].take(4 - bosses.length).toList();
  final out = [...bosses, ...scores];
  final mine = Wall.parse(chosen);
  if (mine != null && !out.any((w) => w.key == mine.key)) {
    out
      ..insert(0, mine)
      ..removeLast();
  }
  return out;
}

/// 지금 볼 벽: 고른 것, 없으면 바로 위 보스 (다 넘었으면 환산)
Wall? currentWall({required int power, required int? score, String? chosen}) =>
    Wall.parse(chosen) ?? wallOptions(power: power, score: score).firstOrNull;
