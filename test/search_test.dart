import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/data/overdue.dart';
import 'package:game_planner/data/search.dart';
import 'package:game_planner/main.dart';
import 'package:game_planner/models/ai_note.dart';
import 'package:game_planner/models/repeat.dart';
import 'package:game_planner/models/schedule.dart';
import 'package:game_planner/models/task.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

Task task(String title, {DateTime? due, bool done = false, Repeat? repeat, String memo = '', List<TaskStep>? steps}) =>
    Task(id: newId(), title: title, category: TaskCategory.work, due: due, done: done, repeat: repeat, memo: memo, steps: steps);

Future<AppStore> openStore([Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  await initializeDateFormatting('ko_KR');
  return AppStore.open();
}

void main() {
  final now = DateTime(2026, 12, 23, 10); // 수요일

  group('찾기', () {
    test('제목·메모·단계, 띄어 쓴 말은 모두, 초성도', () async {
      final store = await openStore();
      store.tasks.addAll([
        task('회의록 정리', memo: '팀장님께 메일'),
        task('여행 준비', steps: [TaskStep('여권 사진')]),
      ]);
      String? first(String q) => searchAll(store, q, now: now)[HitKind.task]?.first.title;
      expect(first('회의록 메일'), '회의록 정리');
      expect(first('여권'), '여행 준비');
      expect(first('ㅎㅇㄹ'), '회의록 정리');
      expect(first('회의록 여권'), isNull);
      expect(searchAll(store, '   ', now: now), isEmpty);
    });

    test('제목에서 찾은 것 → 안 끝난 것 → 가까운 날 순서', () async {
      final store = await openStore();
      store.tasks.addAll([
        task('장보기', memo: '보고서 용지'),
        task('보고서 끝', done: true, due: now),
        task('보고서 먼 것', due: DateTime(2027, 3, 1)),
        task('보고서 가까운 것', due: DateTime(2026, 12, 24)),
      ]);
      expect(searchAll(store, '보고서', now: now)[HitKind.task]!.map((h) => h.title),
          ['보고서 가까운 것', '보고서 먼 것', '보고서 끝', '장보기']);
      expect(searchAll(store, '보고서', now: now)[HitKind.task]!.last.snippet, contains('보고서'));
    });

    test('반복 일정은 다가오는 회차로, 뺀 날은 넘어간다', () async {
      final store = await openStore();
      store.schedules.add(Schedule(
          id: 's', title: '주간 회의', start: DateTime(2026, 11, 4, 15), repeat: const Repeat(RepeatFreq.weekly), skipDates: {'2026-12-23'}));
      expect(searchAll(store, '주간', now: now)[HitKind.schedule]!.single.at, DateTime(2026, 12, 30, 15));
    });

    test('기억·자동 실행 표시는 안 나오고, 회사 모드면 게임 일정·메이플 코치도', () async {
      final store = await openStore({'hide_games': true});
      AiNote note(String type) => AiNote(id: type, type: type, title: '보스 $type', body: '', createdAt: now);
      store.notes.addAll([note('chat'), note('memory'), note('auto'), note('coach')]);
      store.schedules.add(Schedule(id: 'g', title: '보스 파티', start: now, gameId: 'maple-game'));
      final r = searchAll(store, '보스', now: now);
      expect(r.keys, [HitKind.note]);
      expect(r[HitKind.note]!.single.title, '보스 chat');
    });

    test('찾은 말 표시', () {
      expect(markParts('회의록 정리', ['ㅎㅇㄹ']), [('회의록', true), (' 정리', false)]);
      expect(markParts('API 키', ['api']), [('API', true), (' 키', false)]);
      expect(markParts('', ['x']), isEmpty);
    });
  });

  group('밀린 할 일', () {
    test('어제까지인 안 끝난 것만, 오래된 것부터', () {
      final l = overdueTasks([
        task('오늘', due: DateTime(2026, 12, 23)),
        task('어제', due: DateTime(2026, 12, 22, 23)),
        task('끝냄', due: DateTime(2026, 12, 1), done: true),
        task('날짜 없음'),
        task('옛날', due: DateTime(2026, 12, 1)),
      ], now);
      expect(l.map((t) => t.title), ['옛날', '어제']);
    });

    test('옮길 날: 겹치는 날은 한 번만', () {
      expect(moveChoices(now).map((c) => (c.$1, c.$2.day)), [('오늘', 23), ('내일', 24), ('토요일', 26), ('다음 월요일', 28)]);
      expect(moveChoices(DateTime(2026, 12, 25)).map((c) => c.$1), ['오늘', '내일', '다음 월요일']); // 금: 내일 = 토
      expect(moveChoices(DateTime(2026, 12, 26)).map((c) => c.$2.day), [26, 27, 2, 28]); // 토: 토요일은 다음 주
      expect(moveChoices(DateTime(2026, 12, 27)).map((c) => c.$1), ['오늘', '내일', '토요일']); // 일: 내일 = 월
    });

    test('반복은 요일을 지키며 건너뛰고, 끝낸 기록은 안 남긴다', () {
      final t = task('주간보고', due: DateTime(2026, 12, 4), repeat: const Repeat(RepeatFreq.weekly), steps: [TaskStep('a', done: true)]);
      skipMissed(t, now);
      expect(t.due, DateTime(2026, 12, 25)); // 금요일 그대로
      expect(t.done || t.steps.single.done, isFalse);
      expect(t.doneLog, isEmpty);
      final end = task('끝난 반복', due: DateTime(2026, 12, 4), repeat: Repeat(RepeatFreq.weekly, until: DateTime(2026, 12, 11)));
      skipMissed(end, now);
      expect(end.done, isTrue);
    });
  });

  testWidgets('정리 화면: 오늘로 옮기면 사라지고 되돌리면 다시 나온다', (tester) async {
    final store = await openStore();
    final old = DateUtils.dateOnly(DateTime.now()).subtract(const Duration(days: 3));
    store.tasks.addAll([task('세금 내기', due: old), task('책 반납', due: old)]);
    store.commit();
    await tester.pumpWidget(MyPlannerApp(store: store));
    await tester.tap(find.text('밀린 할 일 2개').first);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('내일').first);
    await tester.pumpAndSettle();
    expect(find.text('밀린 할 일 1개'), findsOneWidget);
    await tester.tap(find.text('되돌리기'));
    await tester.pumpAndSettle();
    expect(store.tasks.map((t) => t.due), [old, old]);
    await tester.tap(find.text('모두 오늘로'));
    await tester.pumpAndSettle();
    expect(find.text('밀린 할 일이 없어요'), findsOneWidget);
    expect(store.tasks.every((t) => DateUtils.isSameDay(t.due, DateTime.now())), isTrue);
  });

  testWidgets('Ctrl+K로 열어 찾고, 누르면 그 할 일이 열린다', (tester) async {
    final store = await openStore();
    store.tasks.add(task('회의록 정리', memo: '팀장님께 메일'));
    store.commit();
    await tester.pumpWidget(MyPlannerApp(store: store));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('searchField')), 'ㅎㅇㄹ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('회의록 정리'));
    await tester.pumpAndSettle();
    expect(find.text('저장'), findsOneWidget);
    expect(find.text('팀장님께 메일'), findsOneWidget);
  });
}
