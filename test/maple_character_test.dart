import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/data/maple_stats.dart';
import 'package:game_planner/data/store_scope.dart';
import 'package:game_planner/data/sync_row.dart';
import 'package:game_planner/main.dart';
import 'package:game_planner/maple/maple_service.dart';
import 'package:game_planner/maple/scheduler.dart';
import 'package:game_planner/models/game.dart';
import 'package:game_planner/models/maple_character.dart';
import 'package:game_planner/screens/boss_picker_screen.dart';
import 'package:game_planner/screens/maple_stats_screen.dart';
import 'package:game_planner/ui/kit.dart';
import 'package:game_planner/ui/maple_kit.dart';
import 'package:game_planner/widgets/maple_widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppStore> _open({DateTime? now}) async {
  SharedPreferences.setMockInitialValues({});
  await initializeDateFormatting('ko_KR');
  return AppStore(await SharedPreferences.getInstance(), clock: now == null ? null : () => now);
}

MapleCharacter _char(String id, String name, {String world = '스카니아'}) =>
    MapleCharacter(id: id, name: name, ocid: 'o$id', level: 280, world: world);

void _fill(AppStore store) {
  store.characters.addAll([_char('a', '첫째캐'), _char('b', '둘째캐'), _char('c', '셋째캐')]);
  final g = store.mapleGame()
    ..chores.addAll([
      Chore(id: 'd1', title: '몬스터파크', period: ChorePeriod.daily, charName: '첫째캐'),
      Chore(id: 'd2', title: '무릉도장', period: ChorePeriod.weekly, charName: '둘째캐'),
      Chore(id: 'd3', title: '길드 출석', period: ChorePeriod.daily),
    ]);
  g.setBoss('첫째캐', '루시드', '하드', 1, newId);
  g.setBoss('둘째캐', '윌', '하드', 1, newId);
  store.commit();
}

void main() {
  test('캐릭터 순서: 저장·동기화되고 되돌릴 수 있고, 새 캐릭터는 맨 뒤', () async {
    final store = await _open();
    _fill(store);
    List<String> ids() => [for (final c in store.characters) c.id];
    final undo = store.undoable(() => store.moveCharacter(2, 0));
    expect(ids(), ['c', 'a', 'b']);
    expect(store.pending['c']!.data!['order'], 0);
    // 다시 켜도 그대로
    expect([for (final c in AppStore(await SharedPreferences.getInstance()).characters) c.id], ['c', 'a', 'b']);
    store.upsertCharacter(_char('0', '새캐'));
    expect(ids().last, '0');
    // 다른 기기에서 순서가 오면 그대로 따른다
    final remote = store.characterById('c')!.toJson()..['order'] = 9;
    store.applyRemote([
      SyncRow(id: 'c', kind: 'maple', data: remote, deleted: false, updatedAt: DateTime.now().toUtc().add(const Duration(minutes: 1))),
    ]);
    expect(ids(), ['a', 'b', 'c', '0']);
    undo();
    expect(ids().take(3), ['a', 'b', 'c']);
  });

  test('캐릭터 삭제: 그 캐릭터 숙제·보스만 지우고, 같은 이름이 남아 있으면 둔다', () async {
    final store = await _open();
    _fill(store);
    store.upsertCharacter(_char('a2', '첫째캐', world: '챌린저스3'));
    store.deleteCharacter(store.characterById('a2')!);
    expect(store.mapleGame().bossPlanOf('첫째캐').keys, ['루시드']);
    final undo = store.undoable(() => store.deleteCharacter(store.characterById('a')!));
    expect(store.mapleGame().chores.where((c) => c.charName == '첫째캐'), isEmpty);
    expect(store.mapleGame().chores.length, 3);
    undo();
    expect(store.characters.first.id, 'a');
    expect(store.mapleGame().chores.length, 5);
  });

  test('닉네임이 바뀌면 숙제·보스가 따라간다', () async {
    final store = await _open();
    _fill(store);
    store.upsertCharacter(_char('a', '새이름'));
    expect(store.mapleGame().bossPlanOf('새이름').keys, ['루시드']);
    expect(store.mapleGame().bossPlanOf('첫째캐'), isEmpty);
  });

  test('공통 숙제 나누기: 첫 캐릭터가 오늘 체크를 이어받는다', () async {
    final store = await _open();
    _fill(store);
    final g = store.mapleGame();
    final c = g.chores.firstWhere((c) => c.id == 'd3');
    store.toggleChore(g, c);
    g.splitChore(c, ['첫째캐', '둘째캐'], newId);
    store.commit();
    final split = g.chores.where((c) => c.title == '길드 출석').toList();
    expect([for (final x in split) (x.charName, g.isChoreDone(x, DateTime.now()))], [('첫째캐', true), ('둘째캐', false)]);
  });

  group('게임 스케줄러', () {
    final now = DateTime(2026, 12, 25, 12); // 금요일, 주 시작은 12/24
    Map<String, dynamic> json({String date = '2026-12-25T00:00+09:00'}) => {
          'date': date,
          'daily_contents': [
            {'content_name': '몬스터 파크', 'type': 'contents', 'registration_flag': 'true', 'now_count': 14, 'max_count': 14, 'quest_state': null},
            {'content_name': '[일일 퀘스트] 세르니움 조사', 'type': 'quest', 'registration_flag': 'true', 'now_count': 0, 'max_count': 100, 'quest_state': '1'},
          ],
          'weekly_contents': [
            {'content_name': '무릉도장', 'type': 'contents', 'registration_flag': 'false', 'now_count': 60, 'max_count': 0, 'quest_state': null},
          ],
          'boss_contents': [
            {'content_name': '루시드', 'difficulty': 'hard', 'cycle': 'bossWeekly', 'registration_flag': 'true', 'complete_flag': 'true'},
            {'content_name': '세렌', 'difficulty': 'normal', 'cycle': 'bossWeekly', 'registration_flag': 'true', 'complete_flag': 'false'},
            {'content_name': '세렌', 'difficulty': 'hard', 'cycle': 'bossWeekly', 'registration_flag': 'false', 'complete_flag': 'true'},
            {'content_name': '힐라', 'difficulty': 'hard', 'cycle': 'bossWeekly', 'registration_flag': 'true', 'complete_flag': 'true'},
          ],
          'weekly_boss_clear_count': 3,
          'weekly_boss_clear_limit_count': 0,
        };

    test('끝낸 것만 그 캐릭터 숙제·보스에 체크한다', () async {
      final store = await _open(now: now);
      _fill(store);
      final g = store.mapleGame();
      final s = SchedulerState.fromNexon(json());
      expect(s.bossLimit, 12);
      expect([for (final c in s.doneChores(g, '첫째캐', now)) c.title], ['몬스터파크', '하드 루시드']);
      expect([for (final c in s.doneChores(g, '둘째캐', now)) c.title], ['무릉도장']);
      expect(store.markDone(g, s.doneChores(g, '첫째캐', now)), 2);
      expect(store.markDone(g, s.doneChores(g, '첫째캐', now)), 0);
      expect(g.weekIncome[g.weekKey(now)], g.priceOf('하드 루시드'));
    });

    test('난이도가 다르거나 지난 주기 자료면 체크하지 않는다', () async {
      final store = await _open(now: now);
      _fill(store);
      final g = store.mapleGame()..setBoss('첫째캐', '루시드', '노멀', 1, newId);
      expect([for (final c in SchedulerState.fromNexon(json()).doneChores(g, '첫째캐', now)) c.title], ['몬스터파크']);
      g.setBoss('첫째캐', '루시드', '하드', 1, newId);
      expect(SchedulerState.fromNexon(json(date: '2026-12-23T00:00+09:00')).doneChores(g, '첫째캐', now), isEmpty);
      // 어제 자료: 일일은 빼고 주간 보스만
      expect([for (final c in SchedulerState.fromNexon(json(date: '2026-12-24T00:00+09:00')).doneChores(g, '첫째캐', now)) c.title],
          ['하드 루시드']);
    });

    test('등록한 숙제·보스 가져오기: 겹치지 않고, 보스는 잡은 난이도로', () async {
      final store = await _open(now: now);
      _fill(store);
      final g = store.mapleGame();
      final s = SchedulerState.fromNexon(json());
      expect(s.importInto(g, '첫째캐', newId), 2);
      expect(s.importInto(g, '첫째캐', newId), 0);
      expect(g.chores.where((c) => c.charName == '첫째캐').map((c) => c.title),
          ['몬스터파크', '하드 루시드', '세르니움 조사', '하드 선택받은 세렌']);
    });
  });

  test('캐릭터별 수익: 합계가 앱 기록과 같고, 보스를 목록에서 빼도 누가 벌었는지 남는다', () async {
    var now = DateTime(2026, 12, 16, 12);
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance(), clock: () => now);
    _fill(store);
    final g = store.mapleGame();
    for (final c in g.chores.where((c) => c.isBoss)) {
      store.toggleChore(g, c);
    }
    now = DateTime(2026, 12, 25, 12);
    store.commit();
    store.toggleChore(g, g.bossPlanOf('첫째캐')['루시드']!.$3);
    g.clearBosses('둘째캐');
    g.crystalWeeks['2026-12-03'] = 777;
    store.commit();
    final by = incomeByChar(store, g, now);
    final lucid = g.priceOf('하드 루시드'), will = g.priceOf('하드 윌');
    expect(by['2026-12-10'], {'첫째캐': lucid, '둘째캐': will});
    expect(by['2026-12-24'], {'첫째캐': lucid});
    expect(by['2026-12-03'], {unknownEarner: 777});
    for (final e in g.weekIncome.entries) {
      expect(by[e.key]?.values.fold<int>(0, (a, b) => a + b) ?? 0, e.value);
    }
    final s = MapleIncome(store, g, now, who: '둘째캐');
    expect((s.month(), s.weekAverage, s.total), (will, will, will));
    expect(MapleIncome(store, g, now).month(), lucid * 2 + will + 777);
    expect(incomeByBoss(store, g, now), [('하드 루시드', lucid * 2, 2)]);
    expect(DoneMark.fromJson(jsonDecode(jsonEncode(store.marks.values.first.toJson())) as Map<String, dynamic>).who, isNotNull);
  });

  testWidgets('칩: 고르기, 우클릭 메뉴로 삭제, 꾹 눌러 자리 옮기기', (tester) async {
    final store = await _open();
    _fill(store);
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 1600);
    final maple = MapleService(store, await SharedPreferences.getInstance());
    await tester.pumpWidget(MapleScope(maple: maple, child: MyPlannerApp(store: store)));
    await tester.tap(find.text('메이플').last);
    await tester.pumpAndSettle();
    expect(find.text('몬스터파크'), findsOneWidget);
    expect(find.text('무릉도장'), findsOneWidget, reason: '숙제는 모든 캐릭터를 한 표에');
    expect(find.text('길드 출석'), findsOneWidget, reason: '공통');
    await tester.tap(find.text('보스'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^하드 윌')), findsOneWidget, reason: '보스도 모든 캐릭터를 한 화면에');
    expect(find.bySemanticsLabel(RegExp('^하드 루시드')), findsOneWidget);
    await tester.tap(find.text('스펙'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('둘째캐'));
    await tester.pumpAndSettle();

    // 꾹 눌러 둘째캐를 맨 앞으로 (마우스)
    final from = tester.getCenter(find.text('둘째캐').first);
    final drag = await tester.startGesture(from, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 600));
    await drag.moveBy(const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 300));
    await drag.moveBy(const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 300));
    await drag.up();
    await tester.pumpAndSettle();
    expect([for (final c in store.characters) c.id], ['b', 'a', 'c']);
    expect(find.textContaining('둘째캐의'), findsWidgets, reason: '순서를 바꿔도 고른 캐릭터는 그대로');

    await tester.tap(find.text('둘째캐').first, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    await tester.tap(find.text('캐릭터 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '삭제'));
    await tester.pumpAndSettle();
    expect([for (final c in store.characters) c.id], ['a', 'c']);
    expect(find.text('둘째캐'), findsNothing);
  });

  testWidgets('캐릭터 표시: 내 캐릭터 그림, 없거나 못 받으면 이름 글자', (tester) async {
    MapleCharacter c(String image) => MapleCharacter(id: 'a', name: '단풍이', ocid: 'o', image: image);
    Future<void> show(String image) =>
        tester.pumpWidget(MaterialApp(home: Center(child: CharMark(charCols([c(image)]).single))));

    await show('');
    expect(find.byType(NexonImage), findsNothing);
    expect(find.text('단'), findsOneWidget);

    await show('https://open.api.nexon.com/x.png');
    expect(tester.widget<NexonImage>(find.byType(NexonImage)).url, 'https://open.api.nexon.com/x.png');
    await tester.pumpAndSettle(); // 시험에서는 그림을 못 받는다
    expect(find.text('단'), findsOneWidget);
  });

  testWidgets('보스 선택: 등록한 캐릭터만 나오고, 거기서 지울 수 있고, 없는 캐릭터의 보스를 정리한다', (tester) async {
    final store = await _open();
    _fill(store);
    final g = store.mapleGame()..setBoss('옛날캐', '윌', '하드', 1, newId);
    store.commit();
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 1600);
    await tester.pumpWidget(StoreScope(
        store: store,
        child: MaterialApp(theme: appTheme(), home: BossPickerScreen(gameId: g.id, charName: '둘째캐'))));
    await tester.pumpAndSettle();
    expect(find.text('지금 없는 캐릭터의 보스 1개'), findsOneWidget);
    expect(find.text('옛날캐'), findsOneWidget, reason: '정리 카드에만');
    await tester.tap(find.widgetWithText(TextButton, '지우기'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '지우기'));
    await tester.pumpAndSettle();
    expect(find.text('옛날캐'), findsNothing);
    expect(store.lostBosses(g), isEmpty);

    await tester.tap(find.byTooltip('둘째캐 삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '삭제'));
    await tester.pumpAndSettle();
    expect([for (final c in store.characters) c.id], ['a', 'c']);
    expect(find.text('둘째캐'), findsNothing);
    expect(find.byTooltip('첫째캐 삭제'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('보스 선택: 캐릭터가 많으면 마우스로 끌거나 휠로 옆의 캐릭터에 간다', (tester) async {
    final store = await _open();
    _fill(store);
    final g = store.mapleGame();
    for (var i = 0; i < 8; i++) {
      store.upsertCharacter(MapleCharacter(id: 'n$i', name: '이름이긴캐릭터$i', ocid: 'o$i', image: ''));
    }
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpWidget(StoreScope(
        store: store,
        child: MaterialApp(theme: appTheme(), home: BossPickerScreen(gameId: g.id, charName: '첫째캐'))));
    await tester.pumpAndSettle();
    final row = find.byWidgetPredicate((w) => w is ListView && w.scrollDirection == Axis.horizontal);
    final pos = tester.widget<ListView>(row).controller!.position;
    expect(pos.maxScrollExtent, greaterThan(300));
    await tester.drag(row, const Offset(-200, 0), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    final dragged = pos.pixels;
    expect(dragged, greaterThan(100));
    final mouse = TestPointer(7, PointerDeviceKind.mouse)..hover(tester.getCenter(row));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
    await tester.pump();
    expect(pos.pixels, greaterThan(dragged));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 9000)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('이름이긴캐릭터7'));
    await tester.pumpAndSettle();
    expect(find.textContaining('이름이긴캐릭터7 ·'), findsOneWidget);
  });

  testWidgets('메이플 통계: 좁은 폰·넓은 화면에서 넘치지 않는다', (tester) async {
    final store = await _open();
    _fill(store);
    final g = store.mapleGame();
    for (final c in g.chores.where((c) => c.isBoss).toList()) {
      store.toggleChore(g, c);
    }
    final today = DateTime.now();
    for (final c in store.characters) {
      for (var i = 10; i >= 0; i--) {
        c.putSnapshot(MapleSnapshot(
            date: MapleIncome.key(DateTime(today.year, today.month, today.day - i)), level: 280, expRate: 50.0 - i, combatPower: 100000000 - i * 100000));
      }
    }
    store.commit();
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final w in [320.0, 1300.0]) {
      tester.view.physicalSize = Size(w, 2400);
      await tester.pumpWidget(StoreScope(
          key: ValueKey(w), store: store, child: MaterialApp(theme: appTheme(), home: const MapleStatsScreen())));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$w');
      expect(find.text('이번 주 보스 진행'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '첫째캐'));
      await tester.pumpAndSettle();
      expect(find.text('첫째캐 성장'), findsOneWidget);
      await tester.tap(find.text('전투력'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$w');
    }
  });
}
