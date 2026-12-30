import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/data/sync_row.dart';
import 'package:game_planner/maple/boss_cuts.dart';
import 'package:game_planner/maple/event_groups.dart';
import 'package:game_planner/maple/maple_extra.dart';
import 'package:game_planner/maple/maple_service.dart';
import 'package:game_planner/maple/meso_text.dart';
import 'package:game_planner/maple/nexon_api.dart';
import 'package:game_planner/maple/season.dart';
import 'package:game_planner/maple/spec_up.dart';
import 'package:game_planner/maple/upgrade_log.dart';
import 'package:game_planner/models/game.dart';
import 'package:game_planner/models/maple_character.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('보스 컷과 다음 벽', () {
    final suu = cutOf('익스트림 스우')!;
    test('판정: 1.25배 여유, 넘으면 될 만해요, 0.85배까지 빠듯해요', () {
      expect(judgeCut(suu, 300000000), (CutLevel.easy, 0));
      expect(judgeCut(suu, 240000000), (CutLevel.ok, 0));
      expect(judgeCut(suu, 210000000), (CutLevel.tight, 15));
      expect(judgeCut(suu, 182000000), (CutLevel.short, 32));
      expect(judgeCut(suu, 0).$1, CutLevel.short);
      expect(powerText(182000000), '1.82억');
      expect(cutText(suu), '2.4억~2.8억');
    });

    test('시즌 보스는 챌린저스 월드에서만. 표는 센 보스부터이고 이름은 앱 보스 목록과 같다', () {
      expect(ladderFor('스카니아').any((b) => b.season), isFalse);
      expect(ladderFor('챌린저스3').any((b) => b.season), isTrue);
      for (final (i, b) in bossCuts.indexed) {
        if (i > 0) expect(b.low, lessThanOrEqualTo(bossCuts[i - 1].low));
        if (!b.season) expect(bossCatalog.any((x) => x.name == b.name && x.difficulties.contains(b.difficulty)), isTrue, reason: b.title);
      }
    });

    test('다음 벽 넷: 바로 위 보스 둘과 환산 둘, 고른 것은 늘 남는다', () {
      final l = wallOptions(power: 182000000, score: 52000);
      expect([for (final w in l) w.label], ['익스트림 스우', '노멀 찬란한 흉성', '환산 9만', '환산 11만']);
      expect(currentWall(power: 182000000, score: 52000)!.key, '익스트림 스우');
      expect(wallOptions(power: 182000000, score: 52000, chosen: '이지 카링').first.label, '이지 카링');
      expect(currentWall(power: 1, score: null, chosen: 's:90000')!.score, 90000);
      expect(currentWall(power: 999000000, score: null)!.score, isNotNull, reason: '보스를 다 넘으면 환산');
      for (final bad in ['없는 보스', 's:', 's:-1', '']) {
        expect(Wall.parse(bad), isNull, reason: '새 버전이나 옛 버전이 적은 모르는 값');
      }
    });
  });

  test('시즌: 남은 날과 막대 자리, 시즌이 없는 때', () {
    final now = DateTime(2026, 12, 30, 20), s = seasonAt(now)!;
    expect(s.daysLeft(now), 77);
    expect((s.at(now) * 105).round(), 13);
    expect(seasonAt(DateTime(2026, 12, 16)), isNull);
    expect(seasonAt(DateTime(2027, 3, 31, 23)), isNotNull);
    expect(seasonAt(DateTime(2027, 4, 1)), isNull);
  });

  group('이벤트', () {
    NexonEvent e(String id, String t, DateTime? end) => NexonEvent(id: id, title: t, url: '', end: end);
    final d1 = DateTime(2026, 12, 30, 23, 59), d2 = DateTime(2027, 1, 20, 23, 59);
    test('끝나는 날로 묶고, 사는 것과 켜 두는 것은 접는다', () {
      final g = groupByEnd([e('1', '골드리치의 비밀금고', d2), e('2', '뷰티 익스프레스', d2), e('3', '겨울 버닝', d2), e('4', '카운트다운', d1), e('5', '끝을 모름', null)]);
      expect([for (final x in g) x.day.day], [30, 20]);
      expect([for (final x in g[1].todo) x.id], ['1']);
      expect([for (final x in g[1].rest) x.id], ['2', '3']);
    });

    test('넥슨은 20개만 주니, 전에 본 안 끝난 이벤트는 남긴다', () {
      final now = DateTime(2026, 12, 31);
      final l = mergeEvents([e('1', '새것', d2)], [e('1', '옛 제목', d2), e('2', '밀려난 것', d2), e('3', '끝난 것', d1)], now);
      expect({for (final x in l) x.id: x.title}, {'1': '새것', '2': '밀려난 것'});
    });

    test('별: 켜고 끄고, 끝난 지 한 달 지난 별은 치운다', () {
      final g = Game(id: 'g', name: '메이플')..stars['old'] = EventStar('옛것', DateTime(2026, 11, 1));
      toggleStar(g, e('1', '금고', d2), DateTime(2026, 12, 30));
      expect(g.stars.keys, ['1']);
      expect(starsEndingOn(g, DateTime(2027, 1, 20)).single.$2.title, '금고');
      toggleStar(g, e('1', '금고', d2), DateTime(2026, 12, 30));
      expect(g.stars, isEmpty);
    });
  });

  group('강화 기록', () {
    test('스타포스: 할인, 파괴 방지, 파괴를 읽는다', () {
      final l = UpgradeLog.starforce({
        'id': 'a', 'date_create': '2026-12-16T21:03+09:00', 'character_name': '별빛숍', 'target_item': '메이지팬츠', //
        'before_starforce_count': 21, 'after_starforce_count': 22, 'item_upgrade_result': '성공', 'destroy_defence': '파괴 방지 미적용',
        'starforce_event_list': [{'cost_discount_rate': '30', 'starforce_event_range': '21,22'}],
      })!;
      expect((l.date, l.starUp, l.discount, l.guard, l.boom), ('2026-12-16', true, 0.3, false, false));
      final back = UpgradeLog.fromJson(jsonDecode(jsonEncode(l.toJson())) as Map);
      expect((back.id, back.at, back.from, back.to, back.discount), (l.id, l.at, l.from, l.to, l.discount));
    });

    test('모르는 모양은 건너뛴다', () {
      expect(UpgradeLog.starforce({}), isNull);
      expect(UpgradeLog.starforce({'date_create': 'x', 'target_item': '모자', 'before_starforce_count': 1, 'after_starforce_count': 2}), isNull);
      expect(UpgradeLog.potential({'date_create': '2026-12-16T21:03+09:00'}), isNull);
      final p = UpgradeLog.potential({'date_create': '2026-12-16T21:03+09:00', 'target_item': '장갑', 'potential_type': '에디셔널 잠재능력 재설정'})!;
      expect((p.kind, p.fromGrade, p.gradeUp), (UpgradeKind.additional, null, false));
    });

    test('메소 어림: 표로 나온 값과 맞는다', () {
      expect(starCost(250, 21), greaterThan(starCost(200, 21)));
      expect(starCost(200, 17, guard: true), starCost(200, 17) * 3);
      expect(starCost(250, 21, discount: 0.3), closeTo(starCost(250, 21) * 0.7, 1));
      expect(resetCost(250, '유니크'), 42500000);
      expect(resetCost(200, '에픽', additional: true), 30800000);
    });

    UpgradeLog star(String id, DateTime at, int f, int to, {bool boom = false, String item = '팬츠'}) =>
        UpgradeLog(id: id, at: at, char: '별빛숍', item: item, kind: UpgradeKind.star, from: f, to: to, boom: boom);
    test('한 달 장부: 횟수, 파괴, 22성, 레벨을 모르는 장비', () {
      final d = DateTime(2026, 12, 10, 20);
      final b = UpgradeBook([
        star('1', d, 21, 21), star('2', d, 21, 22), star('3', d, 20, 12, boom: true, item: '벨트'), star('4', DateTime(2026, 11, 30), 21, 22), //
      ], d, levelOf: (n) => n == '팬츠' ? 250 : 0);
      expect((b.total, b.stars, b.booms, b.reached22, b.resets), (3, 3, 1, 1, 0));
      expect(b.items.first.detail, '스타포스 2번 · 21 → 22성');
      expect(b.partial, isTrue);
      expect(b.meso, starCost(250, 21) * 2);
    });

    test('왜 올랐나: 전투력이 오른 날과 강화한 날을 맞춘다', () {
      final c = MapleCharacter(id: 'c', name: '별빛숍', ocid: '')..gear.add(const GearItem(slot: '하의', name: '팬츠', star: 22));
      for (final (d, p) in [('2026-12-15', 100000000), ('2026-12-16', 105000000)]) {
        c.putSnapshot(MapleSnapshot(date: d, level: 280, expRate: 0, combatPower: p));
      }
      final u = whyUps(c, [star('1', DateTime(2026, 12, 16, 21), 21, 22), star('9', DateTime(2026, 12, 16, 21), 21, 22).copyFor('다른캐')], since: '2026-12-01').single;
      expect((u.title, u.date, u.detail), ('하의 21성 → 22성', '2026-12-16', '스타포스 1번'));
      expect(u.gain, closeTo(0.05, 1e-9));
    });
  });

  test('복사한 글에서 메소 읽기', () {
    expect(parseMeso('29억'), 2900000000);
    expect(parseMeso('29억 5,000만 메소'), 2950000000);
    expect(parseMeso('2,900,000,000'), 2900000000);
    expect(parseMeso('12.5억'), 1250000000);
    for (final x in [null, '', '안녕', '29', '전화 010-1234-5678', '29억 줄게', 'https://x']) {
      expect(parseMeso(x), isNull, reason: '$x');
    }
  });

  group('뭘 올릴까', () {
    Peer p(int power, String weapon, {int star = 22}) => Peer(date: '2026-12-29', level: 284, power: power, gear: [PeerItem('무기', weapon, star, 4), PeerItem('반지1', '링', 0)]);
    test('목표 구간 사람이 모자라면 제안하지 않는다', () {
      final l = [for (var i = 0; i < 10; i++) p(250000000, '제네시스 스태프')];
      expect(suggestUps([const GearItem(slot: '무기', name: '봉인된 제네시스 스태프', star: 22)], l, l), isEmpty);
    });

    test('많이 쓰는 장비는 교체나 해방, 같은 장비면 별 차이. 반지 자리는 섞어서 본다', () {
      final l = [for (var i = 0; i < 100; i++) p(200000000 + i * 1000000, i < 90 ? '제네시스 스태프' : '봉인된 제네시스 스태프')];
      final free = suggestUps([const GearItem(slot: '무기', name: '봉인된 제네시스 스태프', star: 22), const GearItem(slot: '반지4', name: '링', star: 0)], l, l).single;
      expect((free.kind, free.name, free.count, free.of, free.what), (UpKind.free, '제네시스 스태프', 90, 100, '해방'));
      final up = suggestUps([const GearItem(slot: '무기', name: '제네시스 스태프', star: 18)], l, l).single;
      expect((up.kind, up.what), (UpKind.star, '18성 → 22성'));
    });

    test('저장했다 읽어도 같고, 이름과 ocid는 없다', () {
      final raw = jsonEncode(peersToJson([p(200000000, '제네시스 스태프')]));
      final back = peersFromJson(jsonDecode(raw) as Map<String, dynamic>).single;
      expect((back.power, back.gear.first.name, back.gear.first.star, back.gear.first.grade), (200000000, '제네시스 스태프', 22, 4));
    });

    test('분포: 사람 수가 맞고 나는 가운데쯤, 순위는 높은 순', () {
      final l = [for (var i = 0; i < 500; i++) p(50000000 + i * 500000, 'x')];
      final b = PeerBins(l, 180000000);
      expect(b.counts.fold(0, (a, n) => a + n), 500);
      expect(b.indexOf(180000000), b.me);
      expect(b.targets(targetRange(180000000, 240000000)).contains(b.me), isFalse);
      expect(peerRank(l, 299500000), 1);
    });
  });

  group('넥슨에서 더 받는 것', () {
    final now = DateTime.utc(2026, 12, 30, 3); // 한국 12시
    Future<(MapleExtra, List<String>, SharedPreferences)> extra((int, String) Function(String path, Map<String, String> q) reply, {Map<String, Object> saved = const {}}) async {
      SharedPreferences.setMockInitialValues(saved);
      final prefs = await SharedPreferences.getInstance();
      final calls = <String>[];
      late final MapleExtra x;
      x = MapleExtra(prefs,
          clock: () => now,
          changed: () {},
          api: () => NexonApi('k', proxy: (path, q, _) async {
                calls.add(path);
                return reply(path, q);
              }, onCall: () => x.countCall()));
      x.gap = Duration.zero;
      return (x, calls, prefs);
    }

    test('강화 기록: 날마다 한 번만, 다음부터는 오늘과 어제만', () async {
      final (x, calls, prefs) = await extra((p, q) => (200, p.contains('starforce')
          ? jsonEncode({'next_cursor': q['cursor'] == null && q['date'] == '2026-12-30' ? 'n' : null, 'starforce_history': [
              {'id': '${q['date']}${q['cursor']}', 'date_create': '${q['date'] ?? '2026-12-30'}T10:00+09:00', 'character_name': 'a', 'target_item': 'b', 'before_starforce_count': 1, 'after_starforce_count': 2},
              '이상한 줄', {'id': 3},
            ]})
          : '{}'));
      await x.loadLogs();
      expect(x.logDaysDone.length, 31);
      expect(x.logs.length, 32, reason: '오늘은 두 쪽');
      final n = calls.length;
      await x.loadLogs(force: true);
      expect(calls.length - n, lessThan(10));
      expect(x.logs.length, 32, reason: '겹쳐서 쌓이지 않는다');
      expect(MapleExtra(prefs, api: x.api, clock: () => now, changed: () {}).logs.length, 32);
      x.clearAccount();
      expect(MapleExtra(prefs, api: x.api, clock: () => now, changed: () {}).logs, isEmpty, reason: '키를 바꾸면 앞 계정 기록은 지운다');
    });

    test('강화 기록: 한도에 걸리면 멈추고 말해 준다. 받은 날은 남는다', () async {
      final (x, calls, _) = await extra((p, q) => (429, '{"error":{"name":"OPENAPI00007","message":"x"}}'));
      await x.loadLogs();
      expect(calls.length, lessThan(5));
      expect(x.logError, contains('한도'));
      expect(x.logsLoading, isFalse);
    });

    test('하루 몫을 넘으면 더 부르지 않는다. 날이 바뀌면 다시', () async {
      final (x, calls, _) = await extra((p, q) => (200, '{}'), saved: {'nx_calls': '2026-12-30 ${MapleExtra.budget}'});
      final c = MapleCharacter(id: 'c', name: 'a', ocid: 'o', job: '비숍', level: 284, combatPower: 182000000);
      await x.loadLogs();
      await x.loadPractice(c);
      expect(calls, isEmpty);
      final (y, calls2, _) = await extra((p, q) => (200, '{}'), saved: {'nx_calls': '2026-12-29 ${MapleExtra.budget}'});
      await y.loadPractice(c);
      expect(calls2, isNotEmpty);
    });

    test('연무장 딜: 마지막 리플레이로, 없으면 비워 둔다', () async {
      final c = MapleCharacter(id: 'c', name: 'a', ocid: 'o');
      final (x, _, _) = await extra((p, q) => (200, p.contains('replay-id')
          ? '{"replay_list":[{"replay_id":"1","register_date":"2026-12-01"},{"replay_id":"2","register_date":"2026-12-20"}]}'
          : '{"total_damage":"6000000000000","total_play_time":"${q['replay_id'] == '2' ? 60000 : 1}"}'));
      await x.loadPractice(c);
      expect(x.dpsOf(c), 1e11);
      final (y, _, _) = await extra((p, q) => (200, '{"replay_list":null}'));
      await y.loadPractice(c);
      expect(y.dpsOf(c), isNull);
    });

    test('표본: 내 레벨대 쪽을 찾아 하루 60명만, 이름은 저장하지 않는다', () async {
      final (x, calls, prefs) = await extra((p, q) {
        if (p.contains('ranking')) {
          final page = int.parse(q['page']!);
          return (200, jsonEncode({'ranking': page > 40 ? [] : [for (var i = 0; i < 200; i++) {'character_name': '사람$page-$i', 'character_level': 300 - page}]}));
        }
        if (p.endsWith('/id')) return (200, jsonEncode({'ocid': 'ocid-${q['character_name']}'}));
        if (p.contains('stat')) return (200, jsonEncode({'final_stat': [{'stat_name': '전투력', 'stat_value': '200000000'}]}));
        if (p.contains('item-equipment')) return (200, jsonEncode({'item_equipment': [{'item_equipment_slot': '무기', 'item_name': '스태프', 'starforce': '22', 'item_icon': 'https://x/a.png'}]}));
        return (200, '{}');
      });
      final c = MapleCharacter(id: 'c', name: 'a', ocid: 'o', job: '비숍', level: 284, combatPower: 182000000);
      await x.collectPeers([c]);
      expect(x.peersOf(c).length, MapleExtra.peersPerDay);
      expect(x.peersOf(c).every((p) => p.level >= 280 && p.level < 290), isTrue);
      expect(calls.length, lessThan(300));
      final n = calls.length;
      await x.collectPeers([c]);
      expect(calls.length, n, reason: '하루에 한 번');
      final saved = [for (final k in prefs.getKeys()) '${prefs.get(k)}'].join();
      expect(saved.contains('사람') || saved.contains('ocid-'), isFalse);
    });

    test('30일 지난 표본은 지운다. 망가진 저장값이어도 켜진다', () async {
      final old = peersToJson([const Peer(date: '2026-11-01', level: 284, power: 1, gear: [PeerItem('무기', 'x', 0)])]);
      final (x, _, _) = await extra((p, q) => (200, '{}'), saved: {'nx_peers': jsonEncode({'비숍': old}), 'nx_upgrade_log': '{망가짐', 'nx_item_icons': '[]'});
      expect(x.peers['비숍'], isEmpty);
      expect(x.logs, isEmpty);
    });
  });

  group('옛 자료와 다른 버전의 기기', () {
    final oldGame = {
      'id': 'g', 'name': '메이플스토리', 'resetHour': 0, 'weeklyResetWeekday': 4, //
      'chores': [{'id': 'c1', 'title': '하드 윌', 'period': 'weekly', 'bossId': 'b1', 'charName': '첫째', 'partySize': 2}],
      'bosses': [{'id': 'b1', 'name': '하드 윌', 'price': 1000}],
      'goals': [{'id': 'o1', 'title': '아이템 사기', 'start': 0, 'current': 3, 'target': 10}],
      'itemPrices': {'모자': 5},
    };

    test('예전에 저장한 게임, 캐릭터, 완료 기록이 그대로 열린다', () {
      final g = Game.fromJson(jsonDecode(jsonEncode(oldGame)) as Map<String, dynamic>);
      expect((g.chores.single.partySize, g.bosses.single.price, g.goals.single.current, g.itemPrices['모자']), (2, 1000, 3.0, 5));
      expect([g.mapleRev, g.walls.length, g.stars.length, g.picks.length], [0, 0, 0, 0]);
      final m = DoneMark.fromJson({'id': 'm', 'gameId': 'g', 'choreId': 'c1', 'at': '2026-12-20T10:00:00.000', 'week': '2026-12-18', 'income': 500});
      expect((m.income, m.boss, m.power), (500, null, null));
    });

    test('모르는 칸은 지우지 않고 그대로 돌려준다', () {
      final j = Game.fromJson({...oldGame, 'somethingNew': [1, 2]}).toJson();
      expect(j['somethingNew'], [1, 2]);
    });

    Future<AppStore> open() async {
      SharedPreferences.setMockInitialValues({});
      return AppStore(await SharedPreferences.getInstance());
    }

    SyncRow row(String kind, Map<String, dynamic> data) =>
        SyncRow(id: '${data['id']}', kind: kind, data: data, deleted: false, updatedAt: DateTime.now().toUtc().add(const Duration(minutes: 1)));

    test('옛 버전 기기가 저장한 게임이 와도 벽·별·담은 것·시세 날짜가 안 사라진다', () async {
      final s = await open();
      final g = Game.fromJson(jsonDecode(jsonEncode(oldGame)) as Map<String, dynamic>)
        ..mapleRev = 1
        ..walls['c'] = '익스트림 스우'
        ..stars['1'] = EventStar('금고', DateTime(2027, 1, 20))
        ..picks['k'] = 1
        ..itemPriceDates['모자'] = '2026-12-29';
      s.games.add(g);
      s.commit();
      s.applyRemote([row('game', {...oldGame, 'itemPrices': {'모자': 7}})]);
      final now = s.games.single;
      expect(now.itemPrices['모자'], 7, reason: '옛 기기에서 바꾼 것은 받는다');
      expect((now.walls['c'], now.stars['1']?.title, now.picks['k'], now.itemPriceDates['모자']), ('익스트림 스우', '금고', 1, '2026-12-29'));

      // 새 버전 기기가 별을 끈 것은 그대로 따른다
      s.applyRemote([row('game', {...now.toJson(), 'stars': <String, dynamic>{}})]);
      expect(s.games.single.stars, isEmpty);
    });

    test('옛 버전 기기가 저장한 캐릭터가 와도 장비 그림이 안 사라진다', () async {
      final s = await open();
      final c = MapleCharacter(id: 'c', name: '첫째', ocid: 'o')..gear.add(const GearItem(slot: '모자', name: '햇', star: 18, icon: 'https://x/a.png', level: 250));
      s.characters.add(c);
      s.commit();
      final j = jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>;
      for (final g in j['gear'] as List) {
        (g as Map)
          ..remove('icon')
          ..remove('level');
      }
      s.applyRemote([row('maple', j)]);
      expect((s.characters.single.gear.single.icon, s.characters.single.gear.single.level), ('https://x/a.png', 250));
    });
  });
}

extension on UpgradeLog {
  UpgradeLog copyFor(String who) => UpgradeLog(id: id, at: at, char: who, item: item, kind: kind, from: from, to: to);
}
