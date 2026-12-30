import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/data/home_widget_sync.dart';
import 'package:game_planner/data/sync_row.dart';
import 'package:game_planner/main.dart';
import 'package:game_planner/maple/chore_rows.dart';
import 'package:game_planner/maple/maple_service.dart';
import 'package:game_planner/maple/scheduler.dart';
import 'package:game_planner/models/game.dart';
import 'package:game_planner/models/maple_character.dart';
import 'package:game_planner/screens/chore_table.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

const d = ChorePeriod.daily, w = ChorePeriod.weekly;

MapleSymbol sym(String region, {int level = 5}) => MapleSymbol(name: '어센틱심볼 : $region', level: level);

Map<String, dynamic> row(String name, {bool done = false, bool registered = true}) => {
      'content_name': name,
      'type': 'contents',
      'registration_flag': '$registered',
      'now_count': done ? 1 : 0,
      'max_count': 1,
    };

SchedulerState state({List<Map<String, dynamic>> daily = const [], List<Map<String, dynamic>> weekly = const []}) =>
    SchedulerState.fromNexon({'daily_contents': daily, 'weekly_contents': weekly});

void main() {
  test('이름표: 말이 달라도 같은 심볼이면 같고, 묶음은 이름으로 안다', () {
    expect(ChoreContent(d, '세르니움 조사').key, ChoreContent(d, '세르니움 심볼').key);
    expect(ChoreContent(d, '호텔 아르크스 심볼').region, '아르크스');
    expect(ChoreContent(w, '프로텍트 에스페라').bundle!.name, '아케인리버 주간');
    expect(ChoreContent(d, '새로운땅 심볼').bundle!.id, 'gr', reason: '목록에 없는 새 지역');
    // 심볼이 아닌 묶음은 하나하나가 따로다
    expect(ChoreContent(w, '타락한 세계수 주간 임무').key, isNot(ChoreContent(w, '타락한 세계수 정화에 대한 보답').key));
    expect(ChoreContent(w, '주간 드래곤 퇴치').label, '유니온 드래곤');
  });

  group('줄로 묶기', () {
    final a = MapleCharacter(id: 'a', name: '첫째', ocid: 'a', symbols: [sym('세르니움', level: 11), sym('오디움'), sym('도원경')]);
    final b = MapleCharacter(id: 'b', name: '둘째', ocid: 'b');
    Game game() => Game(id: 'g', name: '메이플', resetHour: 0, weeklyResetWeekday: DateTime.thursday, chores: [
          Chore(id: '1', title: '오디움 심볼', period: d, charName: '첫째'),
          Chore(id: '2', title: '도원경 심볼', period: d, charName: '첫째'),
          Chore(id: '3', title: '세르니움 조사', period: d, charName: '첫째'),
          Chore(id: '4', title: '몬스터파크', period: d, charName: '둘째'),
          Chore(id: '5', title: '길드 출석', period: d),
        ]);

    test('캐릭터를 한 줄에 모으고, 만렙 심볼은 안 보는 줄로 뺀다', () {
      final g = game();
      final rows = buildChoreRows(g, [a, b]);
      expect([for (final r in rows) (r.name, r.tier)], [
        ('그란디스 심볼', ChoreTier.must),
        ('몬스터파크', ChoreTier.must),
        ('이미 만렙인 심볼', ChoreTier.hidden),
      ]);
      expect(rows.first.cells['첫째']!.map((c) => c.id), ['1', '2']);
      expect(rows.first.cells['둘째'], isNull);
      expect(commonChores(g, [a, b]).single.title, '길드 출석');
      expect([for (final c in choreCells(g, [a, b])) c.name], ['그란디스 심볼', '몬스터파크', '길드 출석']);
    });

    test('안 봄으로 고르면 알림·위젯에서 빠지고, 숙제와 기록은 지우지 않는다', () {
      final g = game()..choreTiers['c:d:몬스터파크'] = ChoreTier.hidden.index;
      expect([for (final c in choreCells(g, [a, b])) c.name], ['그란디스 심볼', '길드 출석']);
      expect(g.chores.length, 5);
      expect(Game.fromJson(jsonDecode(jsonEncode(g.toJson())) as Map<String, dynamic>).choreTiers, g.choreTiers);
    });
  });

  test('새로 들어온 것은 고르기 전에는 안 넣고, 고르면 그 등급으로 넣는다', () {
    final a = MapleCharacter(id: 'a', name: '별빛숍', ocid: 'a', symbols: [sym('세르니움'), sym('기어드락', level: 1)]);
    final g = Game(id: 'g', name: '메이플', chores: [Chore(id: '1', title: '세르니움 심볼', period: d, charName: '별빛숍')]);
    final s = {'a': state(weekly: [row('PC방 주간 드래곤 퇴치'), row('무릉도장')])};
    expect(newChoresOf(g, [a], s), isEmpty, reason: '처음 고르기 전');
    presetTiers(g, [a], const {}, (_) => ChoreTier.must);
    g.choreTiers['c:w:무릉도장'] = 0;
    var n = 0;
    String id() => 'n${n++}';
    expect(addKnownChores(g, a, s['a'], id), 1, reason: '이미 고른 무릉도장만');

    final list = newChoresOf(g, [a], s);
    expect([for (final x in list) (x.name, x.suggest)],
        [('PC방 주간 드래곤 퇴치', ChoreTier.hidden), ('기어드락 심볼 일일', ChoreTier.must)]);
    expect(list.last.why, '별빛숍이 새로 열었어요. 다른 심볼은 "꼭"이에요.');

    chooseNew(g, list.first, ChoreTier.hidden);
    chooseNew(g, list.last, ChoreTier.must);
    expect(addKnownChores(g, a, s['a'], id), 1);
    expect(g.chores.last.id, 'sym-a-기어드락');
    expect(newChoresOf(g, [a], s), isEmpty);
    expect(buildChoreRows(g, [a]).first.cells['별빛숍']!.length, 2, reason: '같은 줄에 들어간다');
  });

  test('묶음과 다른 등급을 고르면 혼자 한 줄이 된다', () {
    final a = MapleCharacter(id: 'a', name: '별빛숍', ocid: 'a', symbols: [sym('세르니움'), sym('기어드락', level: 1)]);
    final g = Game(id: 'g', name: '메이플', chores: [Chore(id: '1', title: '세르니움 심볼', period: d, charName: '별빛숍')]);
    presetTiers(g, [a], const {}, (_) => ChoreTier.must);
    chooseNew(g, newChoresOf(g, [a], const {}).single, ChoreTier.later);
    addKnownChores(g, a, null, newId);
    expect([for (final r in buildChoreRows(g, [a])) (r.name, r.tier)],
        [('그란디스 심볼', ChoreTier.must), ('기어드락 심볼 일일', ChoreTier.later)]);
  });

  test('지난 14일 기록으로 등급을 고른다 (접속 안 한 날은 모름)', () {
    final today = DateTime(2026, 12, 30);
    String day(int k) => DateTime(2026, 12, 30 - k).toIso8601String().substring(0, 10);
    final a = MapleCharacter(id: 'a', name: '첫째', ocid: 'a');
    final g = Game(id: 'g', name: '메이플', resetHour: 0, weeklyResetWeekday: DateTime.thursday, chores: [
      for (final t in ['매일하는것', '가끔하는것', '안하는것']) Chore(id: t, title: t, period: d, charName: '첫째'),
      for (final t in ['두주다', '한주만', '안함']) Chore(id: t, title: t, period: w, charName: '첫째'),
    ]);
    final ChoreHistory h = {
      'a': {
        for (var k = 1; k <= 14; k++)
          day(k): k == 5
              ? {} // 접속 안 한 날
              : {
                  'd:매일하는것': k != 3,
                  'd:가끔하는것': k % 4 == 0,
                  'd:안하는것': false,
                  // 12/17(목)~12/23(수), 12/24(목)~12/29
                  'w:두주다': k <= 4 || (k >= 7 && k <= 9),
                  'w:한주만': k <= 2,
                  'w:안함': false,
                },
      },
    };
    final rows = {for (final r in buildChoreRows(g, [a])) r.name: r};
    (int, ChoreTier) of(String n) {
      final x = rowHistory(g, rows[n]!, h, today);
      return (x.hit, suggestTier(rows[n]!, x));
    }

    expect(rowHistory(g, rows['매일하는것']!, h, today).known, 13);
    expect(of('매일하는것'), (12, ChoreTier.must));
    expect(of('가끔하는것'), (3, ChoreTier.later));
    expect(of('안하는것'), (0, ChoreTier.hidden));
    expect(of('두주다'), (2, ChoreTier.must));
    expect(of('한주만'), (1, ChoreTier.later));
    expect(of('안함'), (0, ChoreTier.hidden));
  });

  group('서비스', () {
    final now = DateTime(2026, 12, 30, 20, 42); // 수요일
    late AppStore store;
    late List<String> calls;
    late SharedPreferences prefs;

    Future<MapleService> open({Map<String, dynamic> Function(String? date)? reply}) async {
      calls = [];
      SharedPreferences.setMockInitialValues({'nexon_api_key': 'test'});
      prefs = await SharedPreferences.getInstance();
      store = AppStore(prefs, clock: () => now);
      store.characters.add(MapleCharacter(id: 'a', name: '첫째', ocid: 'oa'));
      store.commit();
      return MapleService(store, prefs, clock: () => now, proxy: () => (path, query, key) async {
            calls.add(query['date'] ?? '오늘');
            final j = reply?.call(query['date']);
            return j == null ? (400, '{"error":{"name":"OPENAPI00004","message":"x"}}') : (200, jsonEncode(j));
          })
        ..historyGap = Duration.zero;
    }

    test('처음 열면 14일치를 보고 한 것만 꼭으로, 안 한 것은 숙제로도 안 만든다', () async {
      final m = await open(
          reply: (date) => {
                'date': '${date ?? '2026-12-30'}T00:00+09:00',
                'daily_contents': [row('몬스터파크', done: true), row('문브릿지'), row('리멘')],
                'weekly_contents': [row('무릉도장', done: true), row('플래그 레이스')],
              });
      await m.prepareChores();
      expect(calls.length, 15);
      expect(calls.toSet().length, 15);
      final g = store.findMapleGame()!;
      expect([for (final c in g.chores) c.title], ['몬스터파크', '무릉도장']);
      expect(g.chores.every((c) => g.isChoreDone(c, now)), isTrue, reason: '오늘 끝낸 것도 체크');
      expect({for (final r in buildChoreRows(g, store.characters, states: m.schedulerCache)) r.name: r.tier}, {
        '몬스터파크': ChoreTier.must,
        '테네브리스 일일': ChoreTier.hidden,
        '무릉도장': ChoreTier.must,
        '플래그 레이스': ChoreTier.hidden,
      });
      expect(m.newChores(now), isEmpty);

      // 다시 켜도 받은 자료와 시각이 남고, 14일치를 다시 부르지 않는다
      final again = MapleService(store, prefs, clock: () => now);
      expect(again.choresReceivedAt, now);
      expect(again.choreHistory['a']!.length, 14);
      expect(again.choresStale(now), isFalse);
      expect(again.choresStale(DateTime(2026, 12, 31, 1)), isTrue, reason: '초기화 뒤에는 오래된 자료');
      calls.clear();
      await m.prepareChores(force: true);
      expect(calls, ['오늘']);
    });

    test('기록이 없으면 있던 숙제는 꼭으로 두고 나머지는 묻는다', () async {
      final m = await open(
          reply: (date) => date != null
              ? {'daily_contents': [], 'weekly_contents': []}
              : {
                  'daily_contents': [row('몬스터파크'), row('문브릿지')],
                  'weekly_contents': [],
                });
      store.mapleGame().chores.add(Chore(id: 'x', title: '몬스터 파크', period: d, charName: '첫째'));
      store.commit();
      await m.prepareChores();
      expect(store.findMapleGame()!.chores.single.id, 'x');
      expect([for (final n in m.newChores(now)) n.name], ['테네브리스 일일']);
    });

    test('못 받으면 있던 숙제를 건드리지 않는다', () async {
      final m = await open();
      store.mapleGame().chores.add(Chore(id: 'x', title: '몬스터파크', period: d, charName: '첫째'));
      store.commit();
      await m.prepareChores();
      expect(store.findMapleGame()!.choreTiers, isEmpty);
      expect(store.findMapleGame()!.chores.length, 1);
      expect(m.schedulerError['a'], isNotNull);
    });

    test('예전 심볼 숙제 한 줄은 지역마다 나누고 오늘 체크를 이어받는다', () async {
      final m = await open();
      final g = store.mapleGame();
      final old = Chore(id: 'sym-a', title: '심볼 일일 · 첫째 (어센틱 2)', period: d, charName: '첫째');
      g.chores.add(old);
      store.commit();
      store.toggleChore(g, old);
      final c = MapleCharacter(id: 'a', name: '첫째', ocid: 'oa', symbols: [sym('세르니움'), sym('오디움'), sym('도원경', level: 11)]);
      m.syncSymbolChore(c);
      expect([for (final x in g.chores) (x.id, x.title)], [('sym-a-세르니움', '세르니움 심볼'), ('sym-a-오디움', '오디움 심볼')]);
      expect(g.chores.every((x) => g.isChoreDone(x, now)), isTrue);
      store.deleteCharacter(store.characters.single);
      expect(g.chores, isEmpty);
    });

    test('등급을 모르는 옛 버전이 저장한 게임을 받아도 내 등급은 남는다', () async {
      await open();
      final g = store.mapleGame()..choreTiers['b:gr'] = 1;
      store.commit();
      final old = Game.fromJson(g.toJson()).toJson()..remove('choreTiers');
      store.applyRemote([
        SyncRow(id: g.id, kind: 'game', data: {...old, 'colorValue': 1}, deleted: false, updatedAt: now.toUtc().add(const Duration(minutes: 1))),
      ]);
      expect(store.findMapleGame()!.colorValue, 1);
      expect(store.findMapleGame()!.choreTiers, {'b:gr': 1});
    });

    test('위젯 한 줄은 표의 한 칸이고, 누르면 그 칸을 다 끝낸다', () async {
      await open();
      final g = store.mapleGame();
      g.chores.addAll([
        Chore(id: '1', title: '세르니움 심볼', period: d, charName: '첫째'),
        Chore(id: '2', title: '오디움 심볼', period: d, charName: '첫째'),
      ]);
      store.commit();
      final items = widgetItems(store, now);
      expect(items, [{'i': 'c|maple-game|1,2', 't': '그란디스 심볼 · 첫째'}]);
      expect(applyWidgetCheck(store, items.single['i']!, now), isTrue);
      expect(g.chores.every((c) => g.isChoreDone(c, now)), isTrue);
      expect(applyWidgetCheck(store, items.single['i']!, now), isFalse);
    });
  });

  test('글: 초기화 시각과 받은 시각, 캐릭터 글자', () {
    final now = DateTime(2026, 12, 30, 20, 42);
    expect(resetLabel(DateTime(2026, 12, 31), now), '오늘 밤 0시');
    expect(resetLabel(DateTime(2027, 1, 7), now), '수요일 밤 0시');
    expect(resetLabel(DateTime(2026, 12, 31, 6), now), '내일 6시');
    expect(resetLabel(DateTime(2026, 12, 30, 6), DateTime(2026, 12, 30, 1)), '오늘 6시');
    expect(receivedLabel(DateTime(2026, 12, 30, 20, 31), now), '20:31에 받은 자료');
    expect(receivedLabel(DateTime(2026, 12, 28, 8, 10), now), '이틀 전 자료');
    expect(charMarks(['별빛숍', '단풍이', '단풍둘', '보돌이']), ['별', '단', '둘', '보']);
  });

  group('화면', () {
    Future<AppStore> pump(WidgetTester t, {int chars = 2, Size size = const Size(390, 1000)}) async {
      SharedPreferences.setMockInitialValues({});
      await initializeDateFormatting('ko_KR');
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      addTearDown(t.view.reset);
      final prefs = await SharedPreferences.getInstance();
      final store = AppStore(prefs);
      final g = store.mapleGame();
      for (var i = 0; i < chars; i++) {
        final n = '${'가나다라마바사아'[i]}캐릭';
        store.characters.add(MapleCharacter(id: 'c$i', name: n, ocid: 'o$i'));
        g.chores.addAll([
          Chore(id: 'a$i', title: '세르니움 심볼', period: d, charName: n),
          Chore(id: 'b$i', title: '오디움 심볼', period: d, charName: n),
          Chore(id: 'm$i', title: '몬스터파크', period: d, charName: n),
          Chore(id: 'w$i', title: '무릉도장', period: w, charName: n),
        ]);
      }
      store.commit();
      await t.pumpWidget(MapleScope(maple: MapleService(store, prefs), child: MyPlannerApp(store: store)));
      await t.tap(find.text('메이플').last);
      await t.pumpAndSettle();
      return store;
    }

    bool done(AppStore s, String id) {
      final g = s.findMapleGame()!;
      return g.isChoreDone(g.chores.firstWhere((c) => c.id == id), DateTime.now());
    }

    testWidgets('한 개짜리 칸은 바로 체크되고 되돌릴 수 있다', (t) async {
      final h = t.ensureSemantics();
      final store = await pump(t);
      await t.tap(find.bySemanticsLabel('가캐릭 몬스터파크 안 함'));
      await t.pumpAndSettle();
      expect((done(store, 'm0'), done(store, 'm1')), (true, false));
      expect(find.text('가캐릭 몬스터파크'), findsOneWidget);
      await t.tap(find.text('되돌리기'));
      await t.pumpAndSettle();
      expect(done(store, 'm0'), isFalse);
      h.dispose();
    });

    testWidgets('묶음 칸은 고르는 창이 뜨고, 다 끝낸 칸을 누르면 한꺼번에 풀린다', (t) async {
      final h = t.ensureSemantics();
      final store = await pump(t);
      await t.tap(find.bySemanticsLabel('나캐릭 그란디스 심볼 2개 중 0개 함'));
      await t.pumpAndSettle();
      expect(find.text('나캐릭 · 2개 중 0개 했어요'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('오디움 심볼'));
      await t.pumpAndSettle();
      expect(find.text('나캐릭 · 2개 중 1개 했어요'), findsOneWidget);
      expect((done(store, 'a1'), done(store, 'b1')), (false, true));
      await t.tap(find.text('전부 끝냄'));
      await t.pumpAndSettle();
      expect((done(store, 'a1'), done(store, 'b1')), (true, true));
      await t.tap(find.bySemanticsLabel('나캐릭 그란디스 심볼 2개 중 2개 함'));
      await t.pumpAndSettle();
      expect((done(store, 'a1'), done(store, 'b1')), (false, false));
      h.dispose();
    });

    testWidgets('틈나면으로 바꾸면 접히고, 펼치면 다시 보인다', (t) async {
      final store = await pump(t);
      await t.tap(find.text('숙제 더하거나 빼기'));
      await t.pumpAndSettle();
      expect(find.text('가져올 숙제 정하기'), findsOneWidget);
      await t.tap(find.text('틈나면').last);
      await t.pumpAndSettle();
      expect(store.findMapleGame()!.choreTiers['c:w:무릉도장'], 1);
      await t.tap(find.byTooltip('뒤로'));
      await t.pumpAndSettle();
      expect(find.text('무릉도장'), findsNothing);
      await t.tap(find.text('틈나면 할 것 2칸'));
      await t.pumpAndSettle();
      expect(find.text('무릉도장'), findsOneWidget);
    });

    testWidgets('캐릭터가 많으면 칸은 그대로 두고 옆으로 민다', (t) async {
      final h = t.ensureSemantics();
      await pump(t, chars: 8);
      final cell = find.bySemanticsLabel('아캐릭 몬스터파크 안 함');
      expect(t.getCenter(cell).dx, greaterThan(390));
      final name = t.getTopLeft(find.text('몬스터파크')).dx;
      await t.drag(find.bySemanticsLabel('다캐릭 몬스터파크 안 함'), const Offset(-400, 0));
      await t.pumpAndSettle();
      expect(t.getCenter(cell).dx, lessThan(390));
      expect(t.getTopLeft(find.text('몬스터파크')).dx, name, reason: '이름은 제자리');
      h.dispose();
    });

    testWidgets('넓은 화면에서는 칸을 좁혀 여덟 명까지 한 번에 보인다', (t) async {
      final h = t.ensureSemantics();
      await pump(t, chars: 8, size: const Size(860, 1000));
      expect(t.getCenter(find.bySemanticsLabel('아캐릭 몬스터파크 안 함')).dx, lessThan(840));
      h.dispose();
    });

    testWidgets('PC: 왼쪽 표, 정리는 옆에 표를 두고 한다', (t) async {
      await pump(t, size: const Size(1280, 900));
      expect(find.text('썬데이 메이플'), findsNothing, reason: '키가 없으면 이벤트도 없다');
      await t.tap(find.text('숙제 더하거나 빼기'));
      await t.pumpAndSettle();
      expect(find.text('꼭 하는 것'), findsOneWidget);
      expect(find.text('매일'), findsOneWidget, reason: '오른쪽에 표');
      await t.tap(find.text('메이플로'));
      await t.pumpAndSettle();
      expect(find.text('꼭 하는 것'), findsNothing);
    });

    testWidgets('좁은 폰과 큰 글씨에서도 넘치지 않는다', (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(t, chars: 5, size: const Size(320, 700));
      expect(t.takeException(), isNull);
      await t.tap(find.byTooltip('가캐릭'));
      await t.scrollUntilVisible(find.text('숙제 더하거나 빼기'), 100, scrollable: find.byType(Scrollable).last);
      await t.tap(find.text('숙제 더하거나 빼기'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });

    testWidgets('캐릭터 없이도 손으로 쓸 수 있다', (t) async {
      final store = await pump(t, chars: 0);
      await t.tap(find.text('손으로 시작하기'));
      await t.pumpAndSettle();
      expect(find.text('아직 숙제가 없어요.'), findsOneWidget);
      store.mapleGame().chores.add(Chore(id: 'x', title: '우르스', period: d));
      store.commit();
      await t.pumpAndSettle();
      expect(find.text('우르스'), findsOneWidget);
      expect(find.text('1칸'), findsOneWidget);
    });
  });
}
