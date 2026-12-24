import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/data/focus.dart';
import 'package:game_planner/main.dart';
import 'package:game_planner/models/repeat.dart';
import 'package:game_planner/models/task.dart';
import 'package:game_planner/notify/reminders.dart';
import 'package:game_planner/screens/stats_screen.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  var now = DateTime(2026, 12, 23, 23, 50);
  setUp(() => now = DateTime(2026, 12, 23, 23, 50));

  Future<(AppStore, Task)> open({bool fresh = true}) async {
    if (fresh) SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('ko_KR');
    final store = AppStore(await SharedPreferences.getInstance(), clock: () => now);
    if (fresh) store.upsertTask(Task(id: 'a', title: '보고서', category: TaskCategory.work));
    return (store, store.tasks.first);
  }

  test('집중: 멈춘 동안은 안 세고, 그만하면 채운 분만 적는다', () async {
    final (store, t) = await open();
    now = DateTime(2026, 12, 23, 10);
    store.startFocus(t, 25);
    now = now.add(const Duration(minutes: 10, seconds: 30));
    store.toggleFocus();
    now = now.add(const Duration(hours: 3));
    expect(store.settleFocus(), isNull);
    expect(store.focus!.remaining(now), const Duration(minutes: 14, seconds: 30));
    expect(planReminders(store, const NotifySettings(), now), isEmpty, reason: '멈췄으면 알림 없음');
    store.toggleFocus();
    expect(planReminders(store, const NotifySettings(), now).single.when, now.add(const Duration(minutes: 14, seconds: 30)));
    now = now.add(const Duration(minutes: 2));
    store.stopFocus();
    expect(store.focus, isNull);
    expect(t.focusLog, {'2026-12-23': 12});
  });

  test('집중: 앱을 껐다 켜도 이어지고, 그사이 끝났으면 끝난 날에 한 번만 적는다', () async {
    final (first, t0) = await open();
    first.startFocus(t0, 25); // 23:50 → 다음 날 00:15
    now = DateTime(2026, 12, 25, 9);
    final (store, t) = await open(fresh: false);
    expect(store.settleFocus()?.minutes, 25);
    expect(store.settleFocus(), isNull);
    expect(t.focusLog, {'2026-12-24': 25});
    expect(store.pending.containsKey('a'), isTrue, reason: '쌓인 시간은 동기화된다');
    expect(Task.fromJson(t.toJson()).focusLog, t.focusLog);
  });

  test('집중: 다른 할 일을 시작하면 재던 것은 적어 두고, 쉬는 시간·지워진 할 일은 안 적는다', () async {
    final (store, a) = await open();
    final b = Task(id: 'b', title: '운동', category: TaskCategory.etc);
    store.upsertTask(b);
    store.startFocus(a, 25);
    now = now.add(const Duration(minutes: 5));
    store.startFocus(b, 5, rest: true);
    expect(a.focusLog.values, [5]);
    now = now.add(const Duration(minutes: 5));
    expect(store.settleFocus()?.rest, isTrue);
    expect(b.focusLog, isEmpty);
    store.startFocus(b, 10);
    store.deleteTask(b);
    now = now.add(const Duration(minutes: 11));
    expect(store.settleFocus(), isNotNull);
    expect(store.focus, isNull);
  });

  test('집중: 깨진 기록은 없던 일로', () async {
    for (final raw in ['{', '3', '{"taskId":"a"}', '{"taskId":"a","minutes":25}']) {
      SharedPreferences.setMockInitialValues({'focus_v1': raw});
      expect(AppStore(await SharedPreferences.getInstance()).focus, isNull, reason: raw);
    }
  });

  test('꾸준함: 오늘 아직 없으면 어제까지로 세고, 하루 비면 끊긴다', () {
    final d = DateTime(2026, 3, 2);
    expect(streak({}, d), 0);
    expect(streak({'2026-03-01', '2026-02-28', '2026-02-27'}, d), 3);
    expect(streak({'2026-03-02', '2026-02-28'}, d), 1);
    expect([dayLevel(0, 0), dayLevel(1, 0), dayLevel(0, 5), dayLevel(1, 60), dayLevel(9, 0)], [0, 1, 1, 3, 4]);
    expect([minutesLabel(0), minutesLabel(60), minutesLabel(75)], ['0분', '1시간', '1시간 15분']);
    expect([clockLabel(const Duration(minutes: 25)), clockLabel(const Duration(milliseconds: 200))], ['25:00', '00:01']);
  });

  testWidgets('할 일 시트 → 집중 시작 → 홈 아래 줄 → 끝나면 기록', (tester) async {
    tester.view.physicalSize = const Size(400, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (store, t) = await open();
    await tester.pumpWidget(MyPlannerApp(store: store));
    await tester.tap(find.text('할 일').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('보고서').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('집중 시간 재기'));
    await tester.tap(find.text('집중 시간 재기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10분'));
    await tester.tap(find.text('시작'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(store.focus?.minutes, 10);
    expect(find.text('잠깐 멈춤'), findsOneWidget);
    expect(tester.takeException(), isNull);
    now = now.add(const Duration(minutes: 11));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(store.focus, isNull);
    expect(t.focusLog.values, [10]);
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('지금까지 10분'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('옆으로 밀기: 오른쪽은 끝냄, 왼쪽은 내일로, 반복은 왼쪽 없음', (tester) async {
    final (store, t) = await open();
    final today = DateUtils.dateOnly(DateTime.now());
    store.upsertTask(Task(id: 'r', title: '매일 운동', category: TaskCategory.etc, due: today, repeat: const Repeat(RepeatFreq.daily)));
    await tester.pumpWidget(MyPlannerApp(store: store));
    await tester.tap(find.text('할 일').last);
    await tester.pumpAndSettle();
    // 밀다가 휙 되돌려 놓으면 아무 일도 없다
    final g = await tester.startGesture(tester.getCenter(find.text('보고서').last));
    for (final (i, dx) in [60.0, 120.0, 120.0, -100.0, -120.0, -130.0].indexed) {
      await g.moveBy(Offset(dx, 0), timeStamp: Duration(milliseconds: 16 * (i + 1)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up(timeStamp: const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect((store.tasks.firstWhere((x) => x.id == 'a').done, t.due), (false, null));
    await tester.drag(find.text('보고서').last, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(t.due, DateTime(today.year, today.month, today.day + 1));
    await tester.tap(find.text('되돌리기'));
    await tester.pumpAndSettle();
    expect(store.tasks.firstWhere((x) => x.id == 'a').due, isNull);
    await tester.drag(find.text('매일 운동').last, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(store.tasks.firstWhere((x) => x.id == 'r').due, today);
    await tester.drag(find.text('보고서').last, const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(store.tasks.firstWhere((x) => x.id == 'a').done, isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('꾹 눌러 끌기: 날짜 없음·묶음에 놓기, 되돌리기 알림은 저절로 사라짐', (tester) async {
    tester.view.physicalSize = const Size(320, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (store, t) = await open();
    final today = DateUtils.dateOnly(DateTime.now());
    t.due = today;
    store
      ..upsertTask(Task(id: 'r', title: '매일 운동', category: TaskCategory.etc, due: today, repeat: const Repeat(RepeatFreq.daily)))
      ..upsertTask(Task(id: 'n', title: '언젠가', category: TaskCategory.etc));
    await tester.pumpWidget(MyPlannerApp(store: store));
    await tester.tap(find.text('할 일').last);
    await tester.pumpAndSettle();
    DateTime? due() => store.tasks.firstWhere((x) => x.id == 'a').due;
    Future<TestGesture> hold(String title) async {
      final g = await tester.startGesture(tester.getCenter(find.text(title).last));
      await tester.pump(const Duration(milliseconds: 400));
      await g.moveBy(const Offset(0, 20));
      await tester.pump();
      return g;
    }

    Future<void> drop(TestGesture g, Finder on) async {
      await g.moveTo(tester.getCenter(on));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
    }

    expect(find.text('일주일 뒤'), findsNothing);
    var g = await hold('보고서');
    expect(find.text('일주일 뒤'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await drop(g, find.byIcon(Icons.event_busy_rounded));
    expect((due(), find.text('일주일 뒤').evaluate().length), (null, 0));
    expect(find.text('되돌리기'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('되돌리기'), findsNothing);
    // 목록의 '오늘' 묶음에 바로 놓기 → 되돌리기
    g = await hold('보고서');
    await drop(g, find.text('매일 운동').last);
    expect(due(), today);
    await tester.tap(find.text('되돌리기'));
    await tester.pumpAndSettle();
    expect(due(), isNull);
    // 빈 곳에 놓으면 그대로
    g = await hold('보고서');
    await drop(g, find.text('전체'));
    expect(due(), isNull);
    // 반복 할 일은 끌리지 않는다
    g = await hold('매일 운동');
    expect(find.text('일주일 뒤'), findsNothing);
    await g.up();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('꾸준함 달력: 좁은 폰·넓은 화면에서 넘치지 않고 누르면 그날 이야기', (tester) async {
    final (store, t) = await open();
    t
      ..complete(true, today: DateTime.now())
      ..addFocus(DateTime.now(), 75);
    store.commit();
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final w in [320.0, 400.0, 1300.0]) {
      tester.view.physicalSize = Size(w, 900);
      await tester.pumpWidget(MyPlannerApp(key: ValueKey(w), store: store));
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.push(MaterialPageRoute<void>(builder: (_) => const StatsScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$w');
      expect(find.text('1일째 이어 가는 중'), findsOneWidget);
      expect(find.textContaining('할 일 1개 끝냄 · 1시간 15분 집중'), findsOneWidget);
    }
  });
}
