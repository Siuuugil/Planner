import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/main.dart';
import 'package:game_planner/models/game.dart';
import 'package:game_planner/models/maple_character.dart';
import 'package:game_planner/widgets/quest_board.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('숙제 초기화 시각', () {
    // 초기화: 매일 6시, 주간은 수요일 6시
    final game = Game(id: 'g', name: 'test');

    test('일일: 6시 이전이면 전날 6시가 기준', () {
      expect(
        game.periodStart(ChorePeriod.daily, DateTime(2026, 10, 27, 5, 59)),
        DateTime(2026, 10, 26, 6),
      );
      expect(
        game.periodStart(ChorePeriod.daily, DateTime(2026, 10, 27, 6)),
        DateTime(2026, 10, 27, 6),
      );
    });

    test('주간: 직전 수요일 6시가 기준', () {
      // 2026-10-27은 화요일 → 직전 수요일은 10/21
      expect(
        game.periodStart(ChorePeriod.weekly, DateTime(2026, 10, 27, 12)),
        DateTime(2026, 10, 21, 6),
      );
      // 수요일 5시는 아직 지난주
      expect(
        game.periodStart(ChorePeriod.weekly, DateTime(2026, 10, 28, 5)),
        DateTime(2026, 10, 21, 6),
      );
      expect(
        game.periodStart(ChorePeriod.weekly, DateTime(2026, 10, 28, 6)),
        DateTime(2026, 10, 28, 6),
      );
    });

    test('완료 후 초기화가 지나면 미완료', () {
      final chore = Chore(
        id: 'c',
        title: 'daily',
        period: ChorePeriod.daily,
        lastDone: DateTime(2026, 10, 27, 23),
      );
      expect(game.isChoreDone(chore, DateTime(2026, 10, 28, 5)), isTrue);
      expect(game.isChoreDone(chore, DateTime(2026, 10, 28, 6)), isFalse);
    });
  });

  test('목표 진행률', () {
    final goal = Goal(id: 'x', title: 'ilvl', start: 1640, current: 1660, target: 1680);
    expect(goal.progress, 0.5);
    expect(goal.achieved, isFalse);
  });

  testWidgets('앱 실행 후 탭 전환', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('ko_KR');
    final store = await AppStore.open();
    await tester.pumpWidget(MyPlannerApp(store: store));

    expect(find.text('캐릭터를 넣으면 여기에 나와요'), findsOneWidget, reason: '메이플 판');
    expect(find.textContaining('말하거나 적기'), findsOneWidget); // 아래 입력창
    await tester.tap(find.text('할 일').last);
    await tester.pumpAndSettle();
    expect(find.text('할 일이 없어요'), findsOneWidget);
    await tester.tap(find.text('메이플').last);
    await tester.pumpAndSettle();
    expect(find.text('캐릭터부터 고를게요'), findsOneWidget);
    await tester.tap(find.text('손으로 시작하기'));
    await tester.pumpAndSettle();
    expect(find.text('아직 숙제가 없어요.'), findsOneWidget);
    await tester.tap(find.text('보스'));
    await tester.pumpAndSettle();
    expect(find.text('보스 고르기'), findsOneWidget);
  });

  testWidgets('게임 숨기기: 메이플 탭과 게임 섹션이 사라짐', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('ko_KR');
    final store = await AppStore.open();
    store.games.add(Game(id: 'g', name: '메이플스토리', chores: [
      Chore(id: 'c', title: '몬스터 파크', period: ChorePeriod.daily),
    ]));
    store.commit();
    await tester.pumpWidget(MyPlannerApp(store: store));
    expect(find.byType(QuestBoard), findsOneWidget);
    expect(find.text('메이플'), findsWidgets);

    store.hideGames = true;
    await tester.pumpAndSettle();
    expect(find.byType(QuestBoard), findsNothing);
    expect(find.text('메이플'), findsNothing);
    expect(store.hideGames, isTrue);
  });

  testWidgets('📥 수집함: 넣으면 최근 수집에 보이고, 할 일로 옮길 수 있다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('ko_KR');
    final store = await AppStore.open();
    await tester.pumpWidget(MyPlannerApp(store: store));

    await tester.tap(find.byTooltip('내 메뉴'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('수집함'));
    await tester.pumpAndSettle();
    expect(find.text('아직 수집한 게 없어요.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('captureScreenField')), '회의록 정리 https://example.com');
    await tester.tap(find.text('넣기').last);
    await tester.pump();
    expect(find.text('회의록 정리 https://example.com'), findsOneWidget);
    expect(find.textContaining('올리는 중'), findsOneWidget);
    expect(store.pending.values.single.kind, 'inbox');

    store.markPushed(store.pending.values.toList());
    store.notifyListeners();
    await tester.pump();
    expect(find.textContaining('정리 전'), findsOneWidget);

    await tester.tap(find.text('할 일로'));
    await tester.pump();
    expect(store.tasks.single.title, '회의록 정리 https://example.com');
    expect(find.textContaining('처리됨'), findsWidgets);
    expect(find.text('할 일로'), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('메이플 캐릭터 칩: 눌러서 바꾸기, 끝에 캐릭터 추가', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('ko_KR');
    final store = await AppStore.open();
    store.characters
      ..add(MapleCharacter(id: 'a', name: '첫째캐', ocid: 'o1', level: 280, world: '스카니아'))
      ..add(MapleCharacter(id: 'b', name: '둘째캐', ocid: 'o2', level: 270, world: '에오스'));
    store.commit();
    await tester.pumpWidget(MyPlannerApp(store: store));
    await tester.tap(find.text('메이플').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('스펙'));
    await tester.pumpAndSettle();
    expect(find.text('첫째캐'), findsOneWidget);
    expect(find.text('둘째캐'), findsOneWidget);
    await tester.tap(find.text('둘째캐'));
    await tester.pumpAndSettle();
    expect(find.textContaining('둘째캐의'), findsWidgets);
    await tester.scrollUntilVisible(find.text('환산, 레벨, 심볼, 직접 적는 목표'), 200, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first);
    expect(tester.takeException(), isNull);
  });
}
