import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/data/home_widget_sync.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:game_planner/models/game.dart';
import 'package:game_planner/models/maple_character.dart';
import 'package:game_planner/models/repeat.dart';
import 'package:game_planner/models/schedule.dart';
import 'package:game_planner/models/task.dart';
import 'package:game_planner/notify/reminders.dart';
import 'package:game_planner/screens/stats_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('스펙업 체크: 22성 미만·잠재·에디셔널 (스타포스 안 되는 칸 제외)', () {
    final a = specUpAdvice(const [
      GearItem(slot: '무기', name: '아케인 무기', star: 22, grade: '유니크', addGrade: '레전드리'),
      GearItem(slot: '신발', name: '앱솔 신발', star: 17, grade: '유니크', addGrade: '에픽'),
      GearItem(slot: '엠블렘', name: '골드 엠블렘', grade: '레전드리', addGrade: '유니크'),
    ]);
    expect(a.length, 2);
    expect(a[0], contains('신발 17성'));
    expect(a[0], isNot(contains('엠블렘')));
    expect(a[1], contains('무기(유니크)'));
  });

  test('장비 요약·아이템 가격은 저장된다', () {
    final c = MapleCharacter(id: 'c', name: 'n', ocid: 'o', gear: const [GearItem(slot: '모자', name: '앱솔', star: 22)]);
    expect(MapleCharacter.fromJson(c.toJson()).gear.single.star, 22);
    final g = Game(id: 'g', name: 'm', itemPrices: {'미트라': 14000000000});
    expect(Game.fromJson(g.toJson()).itemPrices['미트라'], 14000000000);
  });

  test('파티 일정: 매주 반복, 따로 정한 알림 분 전', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    store.schedules.add(Schedule(
      id: 'party-x',
      title: '🛡️ 하드 루시드 파티',
      start: DateTime(2026, 11, 25, 21),
      repeat: const Repeat(RepeatFreq.weekly),
      extra: {'remind': 30},
    ));
    final r = planReminders(store, const NotifySettings(), DateTime(2026, 11, 23, 12), days: 14)
        .where((r) => r.body.contains('파티'))
        .toList();
    expect(r.map((x) => x.when), [DateTime(2026, 11, 25, 20, 30), DateTime(2026, 12, 2, 20, 30)]);
    expect(r.first.title, contains('30분 뒤'));
  });

  test('통계: 끝낸 날짜가 쌓이고(반복은 회차마다), 체크를 풀면 빠진다', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    final now = DateTime(2026, 11, 23, 12);
    final a = Task(id: 'a', title: '보고서', category: TaskCategory.work);
    final b = Task(id: 'b', title: '운동', category: TaskCategory.etc, due: DateTime(2026, 11, 23), repeat: const Repeat(RepeatFreq.daily));
    store.tasks.addAll([a, b]);
    a.complete(true, today: now);
    b.complete(true, today: now);
    b.complete(true, today: now);
    final c = Task(id: 'c', title: '취소', category: TaskCategory.work)
      ..complete(true, today: now)
      ..complete(false, today: now);
    store.tasks.add(c);
    expect(b.doneLog.length, 2);
    expect(c.doneLog, isEmpty);
    expect(Task.fromJson(a.toJson()).doneLog, ['2026-11-23']);
    final s = statsSummary(store, now);
    expect(s.tasksThisMonth, 3);
    expect(s.doneByDay.last, 3);
    expect(s.doneByDay.length, 30);
  });

  test('홈 위젯 글: 날짜·개수 제목 + 일정·마감 할 일', () async {
    await initializeDateFormatting('ko_KR');
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    final now = DateTime(2026, 11, 23, 9);
    store.schedules.add(Schedule(id: 's', title: '회의', start: DateTime(2026, 11, 23, 15)));
    store.tasks.add(Task(id: 't', title: '보고서', category: TaskCategory.work, due: DateTime(2026, 11, 23)));
    final (title, body) = widgetSummary(store, now);
    expect(title, '11/23 (월) · 일정 1 · 할 일 1');
    expect(body, '15:00  회의');
    expect(widgetItems(store, now), [
      {'i': 't|t', 't': '보고서'}
    ]);
  });

  test('홈 위젯 동그라미: 할 일·숙제를 끝내고, 다시 눌러도 풀리지 않음', () async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime(2026, 11, 23, 9);
    final store = AppStore(await SharedPreferences.getInstance(), clock: () => now);
    store.tasks.add(Task(id: 't', title: '보고서', category: TaskCategory.work, due: DateTime(2026, 11, 23)));
    store.games.add(Game(id: 'g', name: '메이플스토리', resetHour: 0, chores: [Chore(id: 'c', title: '몬스터 파크', period: ChorePeriod.daily)]));
    expect(widgetItems(store, now).map((e) => e['i']), ['t|t', 'c|g|c']);
    expect(applyWidgetCheck(store, 't|t', now), isTrue);
    expect(applyWidgetCheck(store, 'c|g|c', now), isTrue);
    expect(store.tasks.single.done, isTrue);
    expect(store.games.single.isChoreDone(store.games.single.chores.single, now), isTrue);
    expect(applyWidgetCheck(store, 'c|g|c', now), isFalse);
    expect(store.games.single.isChoreDone(store.games.single.chores.single, now), isTrue);
    expect(applyWidgetCheck(store, 'x|없음', now), isFalse);
    expect(widgetItems(store, now), isEmpty);
  });

  test('되돌리기: 바뀐 레코드만 원래대로 (삭제·완료·숙제 기록)', () async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime(2026, 11, 23, 9);
    final store = AppStore(await SharedPreferences.getInstance(), clock: () => now);
    store.tasks.addAll([
      Task(id: 'a', title: '첫째', category: TaskCategory.work),
      Task(id: 'b', title: '둘째', category: TaskCategory.work),
    ]);
    store.games.add(Game(id: 'g', name: '메이플스토리', resetHour: 0, chores: [Chore(id: 'c', title: '몬스터 파크', period: ChorePeriod.daily)]));
    store.commit();
    final undoDel = store.undoable(() => store.deleteTask(store.tasks.first));
    expect(store.tasks.map((t) => t.id), ['b']);
    store.tasks.single.title = '다른 기기에서 고침';
    undoDel();
    expect(store.tasks.map((t) => t.id), ['a', 'b']);
    expect(store.tasks[1].title, '다른 기기에서 고침');
    final undoDone = store.undoable(() => store.setTaskDone(store.tasks.first, true));
    expect(store.tasks.first.done, isTrue);
    undoDone();
    expect(store.tasks.first.done, isFalse);
    final g = store.games.single;
    final undoChore = store.undoable(() => store.toggleChore(g, g.chores.single));
    expect(g.isChoreDone(g.chores.single, now), isTrue);
    undoChore();
    expect(store.games.single.isChoreDone(store.games.single.chores.single, now), isFalse);
  });

  test('메이플 게임 자동 생성은 모든 기기에서 같은 id (중복 방지)', () async {
    SharedPreferences.setMockInitialValues({});
    final a = AppStore(await SharedPreferences.getInstance());
    SharedPreferences.setMockInitialValues({});
    final b = AppStore(await SharedPreferences.getInstance());
    expect(a.mapleGame().id, b.mapleGame().id);
    expect(a.mapleGame().id, AppStore.mapleGameId);
  });
}
