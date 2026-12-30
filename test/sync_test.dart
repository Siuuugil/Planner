import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/data/sync_row.dart';
import 'package:game_planner/models/game.dart';
import 'package:game_planner/models/schedule.dart';
import 'package:game_planner/models/task.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late DateTime now;
  late SharedPreferences prefs;

  Future<AppStore> open() async =>
      AppStore(prefs, clock: () => now);

  setUp(() async {
    now = DateTime.utc(2026, 10, 28, 12);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  Schedule sched(String id, String title) =>
      Schedule(id: id, title: title, start: DateTime(2026, 10, 28, 20));

  test('로컬 변경은 대기열에 쌓이고, 다시 열어도 유지된다', () async {
    final store = await open();
    store.upsertSchedule(sched('a', '레이드'));
    expect(store.pending.keys, ['a']);

    final reopened = await open();
    expect(reopened.schedules.single.title, '레이드');
    expect(reopened.pending.keys, ['a']);
  });

  test('바뀌지 않은 commit은 대기열에 넣지 않는다', () async {
    final store = await open();
    store.upsertSchedule(sched('a', '레이드'));
    store.markPushed(store.pending.values.toList());
    store.commit();
    expect(store.pending, isEmpty);
  });

  test('삭제는 tombstone으로 올라간다', () async {
    final store = await open();
    store.upsertSchedule(sched('a', '레이드'));
    store.markPushed(store.pending.values.toList());
    store.deleteSchedule(store.schedules.single);
    expect(store.pending['a']!.deleted, isTrue);
    expect(store.pending['a']!.kind, 'schedule');
  });

  test('서버가 더 최신이면 반영, 오래됐으면 무시', () async {
    final store = await open();
    store.upsertSchedule(sched('a', '로컬'));

    store.applyRemote([
      SyncRow(
        id: 'a',
        kind: 'schedule',
        data: sched('a', '옛날').toJson(),
        deleted: false,
        updatedAt: now.subtract(const Duration(minutes: 1)),
      ),
    ]);
    expect(store.schedules.single.title, '로컬');
    expect(store.pending, contains('a'));

    store.applyRemote([
      SyncRow(
        id: 'a',
        kind: 'schedule',
        data: sched('a', 'PC에서 수정').toJson(),
        deleted: false,
        updatedAt: now.add(const Duration(minutes: 1)),
      ),
    ]);
    expect(store.schedules.single.title, 'PC에서 수정');
    expect(store.pending, isEmpty);
  });

  test('서버에서 받은 데이터는 키 순서가 달라도 다시 올리지 않는다', () async {
    final store = await open();
    final game = Game(id: 'g', name: '로아', chores: [
      Chore(id: 'c', title: '카던', period: ChorePeriod.daily),
    ]);
    // jsonb처럼 키 순서가 뒤섞인 데이터
    final shuffled = Map.fromEntries(game.toJson().entries.toList().reversed);
    store.applyRemote([
      SyncRow(id: 'g', kind: 'game', data: shuffled, deleted: false, updatedAt: now),
    ]);
    store.commit();
    expect(store.games.single.name, '로아');
    expect(store.pending, isEmpty);
  });

  test('서버 삭제 반영', () async {
    final store = await open();
    store.upsertGame(Game(id: 'g', name: '메이플'));
    store.markPushed(store.pending.values.toList());
    store.applyRemote([
      SyncRow(
        id: 'g',
        kind: 'game',
        data: null,
        deleted: true,
        updatedAt: now.add(const Duration(seconds: 1)),
      ),
    ]);
    expect(store.games, isEmpty);
    store.commit();
    expect(store.pending, isEmpty);
  });

  test('할 일도 동기화되고, 모르는 종류는 무시한다', () async {
    final store = await open();
    store.upsertTask(Task(id: 't', title: '보고서', category: TaskCategory.work));
    expect(store.pending['t']!.kind, 'task');

    store.applyRemote([
      SyncRow(
        id: 't',
        kind: 'task',
        data: Task(id: 't', title: '보고서 제출', category: TaskCategory.work, done: true).toJson(),
        deleted: false,
        updatedAt: now.add(const Duration(minutes: 1)),
      ),
      SyncRow(id: 'x', kind: 'future_kind', data: {'a': 1}, deleted: false, updatedAt: now),
    ]);
    expect(store.tasks.single.title, '보고서 제출');
    expect(store.tasks.single.done, isTrue);
    expect(store.schedules, isEmpty);
    expect(store.games, isEmpty);
  });

  test('동기화 도입 전 데이터는 처음 열 때 전부 올릴 대상이 된다', () async {
    SharedPreferences.setMockInitialValues({
      'app_data_v1': '{"schedules":[{"id":"old","title":"기존","start":"2026-10-01T10:00:00.000"}],"games":[]}',
    });
    prefs = await SharedPreferences.getInstance();
    final store = await open();
    expect(store.pending.keys, ['old']);
  });

  test('두 기기에서 서로 다른 숙제를 체크해도 둘 다 남는다 (완료 기록 분리)', () async {
    // 기기 A
    SharedPreferences.setMockInitialValues({});
    final a = AppStore(await SharedPreferences.getInstance(), clock: () => now);
    a.games.add(Game(id: 'g', name: '메이플', resetHour: 0, chores: [
      Chore(id: 'c1', title: '몬파', period: ChorePeriod.daily),
      Chore(id: 'c2', title: '우르스', period: ChorePeriod.daily),
    ]));
    a.commit();
    final gameRow = a.pending['g']!;

    // 기기 B: 같은 게임을 받은 상태
    SharedPreferences.setMockInitialValues({});
    final b = AppStore(await SharedPreferences.getInstance(), clock: () => now);
    b.applyRemote([gameRow]);
    a.markPushed(a.pending.values.toList());

    // A는 c1, B는 c2를 체크
    a.toggleChore(a.games.single, a.games.single.chores[0]);
    b.toggleChore(b.games.single, b.games.single.chores[1]);
    // 게임 레코드는 바뀌지 않고 완료 기록만 올라간다
    expect(a.pending.keys, ['done:c1']);
    expect(b.pending.keys, ['done:c2']);

    // 서로 받기
    a.applyRemote(b.pending.values);
    b.applyRemote(a.pending.values);
    for (final s in [a, b]) {
      final g = s.games.single;
      expect(g.chores.every((c) => g.isChoreDone(c, now)), isTrue);
    }
  });

  test('예전 데이터의 완료 상태(lastDone)는 완료 기록으로 옮겨진다', () async {
    SharedPreferences.setMockInitialValues({
      'app_data_v1': '{"schedules":[],"games":[{"id":"g","name":"메이플","resetHour":0,'
          '"chores":[{"id":"c","title":"몬파","period":"daily","lastDone":"${now.toLocal().toIso8601String()}"}]}]}',
    });
    final s = AppStore(await SharedPreferences.getInstance(), clock: () => now);
    expect(s.marks.keys, ['done:c']);
    expect(s.games.single.isChoreDone(s.games.single.chores.single, now), isTrue);
    expect(s.pending.keys, containsAll(['g', 'done:c']));
  });

  test('📥 수집은 inbox 행으로 대기열에 들어가고, 올린 뒤엔 사라진다', () async {
    final store = await open();
    var pushes = 0;
    store.onLocalChange = () => pushes++;

    expect(store.addCapture('   '), isNull);
    final row = store.addCapture('  나중에 읽기 https://example.com  ')!;
    expect(pushes, 1);
    expect(row.kind, 'inbox');
    expect(row.deleted, isFalse);
    expect(row.data, {'text': '나중에 읽기 https://example.com', 'source': 'planner', 'at': now.toIso8601String()});
    expect(row.toJson()['updated_at'], now.toIso8601String());
    expect(store.pending[row.id], same(row));
    final c = store.recentCaptures.single;
    expect((c.id, c.text, c.done), (row.id, '나중에 읽기 https://example.com', false));
    expect(store.isCaptureUploading(c), isTrue);

    // 앱을 다시 열어도 아직 못 올린 수집은 남아 있다
    final reopened = await open();
    expect(reopened.pending[row.id]!.data!['text'], '나중에 읽기 https://example.com');

    // 다른 변경(commit)이 수집을 삭제로 바꾸지 않는다
    reopened.upsertSchedule(sched('a', '레이드'));
    expect(reopened.pending[row.id]!.deleted, isFalse);
    expect(reopened.schedules, hasLength(1));

    reopened.markPushed(reopened.pending.values.toList());
    expect(reopened.pending, isEmpty);
    expect(reopened.recentCaptures.single.text, '나중에 읽기 https://example.com');
    expect(reopened.isCaptureUploading(reopened.recentCaptures.single), isFalse);

    // 서버에서 같은 행이 되돌아와도(실시간 echo) 그대로
    reopened.applyRemote([row]);
    expect(reopened.recentCaptures.single.done, isFalse);

    // PC 마을이 처리하면 처리됨으로 바뀌고, 그래도 다시 올리지 않는다
    reopened.applyRemote([
      SyncRow(id: row.id, kind: 'inbox', data: row.data, deleted: true, updatedAt: now.add(const Duration(seconds: 1))),
    ]);
    expect(reopened.recentCaptures.single.done, isTrue);
    expect(reopened.pending, isEmpty);
    reopened.commit();
    expect(reopened.pending, isEmpty);
    expect((await open()).recentCaptures.single.done, isTrue);
  });

  test('📥 수집을 앱에서 정리: 할 일로 옮기거나 버리고, 처리 표시를 올린다', () async {
    final store = await open();
    SyncRow inbox(String id, String text) => SyncRow(
          id: id,
          kind: 'inbox',
          data: {'text': text, 'source': 'planner', 'at': now.toIso8601String(), 'announced': true},
          deleted: false,
          updatedAt: now.subtract(const Duration(days: 1)),
        );
    store.applyRemote([inbox('a', '글 읽기\nhttps://example.com'), inbox('b', '지난 생각')]);
    var pushes = 0;
    store.onLocalChange = () => pushes++;

    expect(store.resolveCapture('a', toTask: true), isTrue);
    expect((store.tasks.single.title, store.tasks.single.memo), ('글 읽기', '글 읽기\nhttps://example.com'));
    expect(store.pending['a']!.deleted, isTrue);
    expect(store.pending['a']!.data!['text'], '글 읽기\nhttps://example.com');
    expect(store.pending[store.tasks.single.id]!.kind, 'task');
    expect(pushes, 1);

    expect(store.resolveCapture('b', toTask: false), isTrue);
    expect(store.pending['b']!.deleted, isTrue);
    expect(store.tasks, hasLength(1));
    expect(pushes, 2);

    // 두 번 눌러도 할 일이 또 생기지 않는다
    expect(store.resolveCapture('a', toTask: true), isFalse);
    expect(store.resolveCapture('없음', toTask: true), isFalse);
    expect(store.tasks, hasLength(1));
    expect((await open()).recentCaptures.every((c) => c.done), isTrue);
  });

  test('🏘 마을에 묻기: ask 행으로 올리고, 마을이 채운 답·주민 목록을 받는다 (앱은 고치거나 지우지 않음)', () async {
    final store = await open();
    expect(store.addAsk('  '), isNull);
    final a = store.addAsk('  배포 전에 확인할 것?  ', to: 'outi', toName: '아웃이')!;
    final row = store.pending[a.id]!;
    expect(row.kind, 'ask');
    expect(row.data, {'to': 'outi', 'toName': '아웃이', 'text': '배포 전에 확인할 것?', 'source': 'planner', 'at': now.toIso8601String()});
    // 다른 변경이 묻기를 삭제로 바꾸지 않는다
    store.upsertSchedule(sched('a', '레이드'));
    expect(store.pending[a.id]!.deleted, isFalse);
    store.markPushed(store.pending.values.toList());
    expect(store.pending, isEmpty);

    store.applyRemote([
      SyncRow(id: a.id, kind: 'ask', data: {...row.data!, 'status': 'answered', 'answer': '테스트 먼저요', 'answeredAt': now.toIso8601String()}, deleted: false, updatedAt: now.add(const Duration(minutes: 1))),
      SyncRow(id: 'ask:directory:home', kind: 'ask', data: {'status': 'directory', 'residents': [
        {'id': 'ari', 'name': '아리', 'role': '교황', 'village': 'home', 'leader': true},
        {'id': 'dodam', 'name': '도담', 'role': '사서', 'village': 'home'},
      ]}, deleted: false, updatedAt: now),
    ]);
    final got = store.recentAsks.single;
    expect((got.answered, got.answer, got.toName), (true, '테스트 먼저요', '아웃이'));
    expect(store.villageResidents.map((r) => r.name), ['아리', '도담']);
    expect(store.recentAsks.any((x) => x.id.startsWith('ask:directory')), isFalse);
    store.commit();
    expect(store.pending, isEmpty); // 받은 답을 다시 올리지 않는다
    final reopened = await open();
    expect(reopened.recentAsks.single.answer, '테스트 먼저요');
    expect(reopened.villageResidents, hasLength(2));
  });

  test('다른 기기·앱의 수집도 목록에 보이고, 최근 50개만 남는다', () async {
    final store = await open();
    SyncRow inbox(int i, {bool deleted = false}) => SyncRow(
          id: 'c$i',
          kind: 'inbox',
          data: {'text': '수집 $i', 'source': 'test', 'at': now.add(Duration(minutes: i)).toIso8601String()},
          deleted: deleted,
          updatedAt: now.add(Duration(minutes: i)),
        );
    store.applyRemote([for (var i = 0; i < 60; i++) inbox(i, deleted: i.isEven)]);
    final list = store.recentCaptures;
    expect(list, hasLength(AppStore.maxCaptures));
    expect(list.first.text, '수집 59');
    expect(list.last.text, '수집 10');
    expect(list.first.source, 'test');
    expect(list.firstWhere((c) => c.id == 'c58').done, isTrue);
    expect(store.pending, isEmpty);

    // 가장 오래된 것보다 오래된 행은 다시 와도 넣지 않는다
    store.applyRemote([inbox(3)]);
    expect(store.captures.containsKey('c3'), isFalse);

    // 내용 없이 처리 표시만 온 모르는 행은 무시
    store.applyRemote([
      SyncRow(id: 'z', kind: 'inbox', data: null, deleted: true, updatedAt: now.add(const Duration(hours: 2))),
    ]);
    expect(store.captures.containsKey('z'), isFalse);

    store.clearAll();
    expect(store.captures, isEmpty);
  });

  test('event 행과 내용 없는 inbox 행은 받아도 앱 데이터를 건드리지 않는다', () async {
    final store = await open();
    store.upsertSchedule(sched('a', '레이드'));
    store.markPushed(store.pending.values.toList());
    store.applyRemote([
      SyncRow(id: 'x', kind: 'inbox', data: null, deleted: true, updatedAt: now.add(const Duration(minutes: 1))),
      SyncRow(
          id: 'y',
          kind: 'event',
          data: {'title': '알림'},
          deleted: false,
          updatedAt: now.add(const Duration(minutes: 1))),
    ]);
    expect(store.schedules.single.title, '레이드');
    expect(store.tasks, isEmpty);
    expect(store.captures, isEmpty);
    expect(store.pending, isEmpty);
    store.commit();
    expect(store.pending, isEmpty);
  });

  test('서버에서 받은 할 일의 모르는 필드·단계는 앱에서 고쳐 올려도 그대로 남는다', () async {
    final store = await open();
    store.applyRemote([
      SyncRow(
        id: 't',
        kind: 'task',
        data: {
          'id': 't', 'title': '분기 보고서', 'category': 'work', 'memo': '', 'due': null, 'done': false,
          'steps': [{'title': '자료', 'done': false}],
          'source': 'todo-app', // 할 일 앱이 넣은 필드
        },
        deleted: false,
        updatedAt: now.subtract(const Duration(minutes: 1)),
      ),
    ]);
    final t = store.tasks.single;
    t.steps.single.done = true;
    store.commit();
    final up = store.pending['t']!.data!;
    expect(up['source'], 'todo-app');
    expect((up['steps'] as List).single, {'title': '자료', 'done': true});
  });

  test('event 행은 올리기만 하고, 서버에서 온 event 는 무시한다', () async {
    final store = await open();
    final row = store.addEvent('☀️ 오늘 브리핑', '보고서 먼저')!;
    expect(store.pending[row.id]!.kind, 'event');
    expect(store.pending[row.id]!.data!['source'], 'planner');
    store.commit();
    expect(store.pending.values.where((r) => r.deleted), isEmpty); // 삭제로 오해하지 않음
    store.applyRemote([
      SyncRow(id: 'e2', kind: 'event', data: {'title': '마을 알림', 'body': ''}, deleted: false, updatedAt: now),
    ]);
    expect(store.schedules, isEmpty);
    expect(store.tasks, isEmpty);
    expect(store.pending.containsKey('e2'), isFalse);
  });

  group('백업', () {
    test('내보낸 것을 합치기로 되돌리면 백업 항목만 덮어쓰고 나머지는 둔다', () async {
      final store = await open();
      store.upsertSchedule(sched('a', '레이드'));
      store.upsertTask(Task(id: 't', title: '보고서', category: TaskCategory.work, steps: [TaskStep('자료')]));
      final backup = store.exportData();
      expect(backup['app'], 'myplanner');

      store.schedules.single.title = '바뀐 제목';
      store.upsertSchedule(sched('b', '새 일정'));
      final (n, removed) = store.importData(backup);
      expect((n, removed), (2, 0));
      expect(store.schedules.map((s) => s.title).toSet(), {'레이드', '새 일정'});
      expect(store.tasks.single.steps.single.title, '자료');
      expect(store.pending, contains('a')); // 되돌린 내용도 동기화로 올라감
    });

    test('그대로 되돌리기는 백업에 없는 항목을 지우고 삭제로 올린다', () async {
      final store = await open();
      store.upsertSchedule(sched('a', '레이드'));
      store.pending.clear();
      final backup = store.exportData();
      store.upsertSchedule(sched('b', '나중에 만든 일정'));
      store.pending.clear();
      final (_, removed) = store.importData(backup, replace: true);
      expect(removed, 1);
      expect(store.schedules.map((s) => s.id), ['a']);
      expect(store.pending['b']!.deleted, isTrue);
    });

    test('마이플래너 백업이 아니면 거절', () async {
      final store = await open();
      expect(() => store.importData({'hello': 1}), throwsFormatException);
    });
  });
}
