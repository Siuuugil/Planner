import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/ai/ai_service.dart';
import 'package:game_planner/ai/claude_cli.dart';
import 'package:game_planner/ai/context.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/ai/voice.dart';
import 'package:game_planner/screens/ai_screen.dart' show plainText;
import 'package:game_planner/models/ai_note.dart';
import 'package:game_planner/models/game.dart';
import 'package:game_planner/models/maple_character.dart';
import 'package:game_planner/models/schedule.dart';
import 'package:game_planner/models/task.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  group('CLI 출력 해석', () {
    test('structured_output 우선', () {
      expect(parseCliOutput('{"type":"result","is_error":false,"result":"x","structured_output":{"a":1}}'), {'a': 1});
    });
    test('result 글 속 JSON (코드블록 포함)', () {
      expect(parseCliOutput('{"is_error":false,"result":"여기요\\n```json\\n{\\"items\\":[]}\\n```"}'), {'items': []});
    });
    test('오류는 예외로', () {
      expect(() => parseCliOutput('{"is_error":true,"result":"Not logged in"}'),
          throwsA(isA<ClaudeCliException>().having((e) => e.message, 'message', contains('Not logged in'))));
      expect(() => parseCliOutput('command not found'), throwsA(isA<ClaudeCliException>()));
    });
  });

  test('빠른 입력 결과 해석: 게임은 항상 일정, 잘못된 시각은 무시', () {
    final items = parseQuickItems({
      'items': [
        {'kind': 'schedule', 'title': '팀회의', 'date': '2026-11-14', 'time': '15:00', 'category': 'work', 'game': false, 'memo': ''},
        {'kind': 'task', 'title': '보고서', 'date': '2026-11-19', 'time': null, 'category': 'work', 'game': false},
        {'kind': 'task', 'title': '하드 윌', 'date': '2026-11-15', 'time': '21:00', 'category': 'personal', 'game': true},
        {'kind': 'schedule', 'title': '헬스', 'date': '2026-11-14', 'time': '저녁', 'category': 'personal'},
        {'kind': 'task', 'title': '   '},
      ],
    });
    expect(items.map((i) => (i.title, i.isTask, i.time, i.game)), [
      ('팀회의', false, '15:00', false),
      ('보고서', true, null, false),
      ('하드 윌', false, '21:00', true),
      ('헬스', false, null, false),
    ]);
    expect(items[1].describe(), contains('11/19'));
  });

  test('빠른 입력 프롬프트에 오늘 날짜·게임 목록이 들어감', () {
    final p = quickAddPrompt('내일 회의', DateTime(2026, 11, 13, 9), ['메이플스토리']);
    expect(p, contains('2026-11-13'));
    expect(p, contains('메이플스토리'));
    expect(p, contains('내일 회의'));
  });

  test('계획 해석: 시간순 정렬, 잘못된 블록 제외, 오늘 날짜 id', () {
    final now = DateTime(2026, 11, 13, 10);
    final n = parsePlan({
      'summary': '보고서 먼저',
      'blocks': [
        {'start': '14:00', 'end': '15:00', 'title': '보고서', 'kind': 'work', 'note': ''},
        {'start': '9:30', 'end': '10:00', 'title': '메일', 'kind': 'work'},
        {'start': '저녁', 'end': '', 'title': '잘못됨'},
      ],
      'tips': ['물 마시기'],
    }, now);
    expect(n.id, 'plan:2026-11-13');
    expect(n.blocks.map((b) => b.title), ['메일', '보고서']);
    expect(n.bullets, ['물 마시기']);
  });

  test('AI 상황 요약: 회사 모드면 게임이 빠진다', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    final now = DateTime.now();
    store.games.add(Game(id: 'g', name: '메이플스토리', chores: [Chore(id: 'c', title: '몬스터 파크', period: ChorePeriod.daily)]));
    store.schedules.addAll([
      Schedule(id: 's1', title: '팀회의', start: DateTime(now.year, now.month, now.day, 15)),
      Schedule(id: 's2', title: '하드 윌', start: DateTime(now.year, now.month, now.day, 21), gameId: 'g'),
    ]);
    store.tasks.add(Task(id: 't', title: '보고서', category: TaskCategory.work, due: now.add(const Duration(days: 1))));

    final shown = plannerContext(store, now);
    expect(shown, allOf(contains('팀회의'), contains('보고서'), contains('하드 윌'), contains('몬스터 파크')));

    store.hideGames = true;
    final hidden = plannerContext(store, now);
    expect(hidden, allOf(contains('팀회의'), contains('보고서')));
    expect(hidden, isNot(anyOf(contains('하드 윌'), contains('몬스터 파크'), contains('메이플'))));
  });

  test('하루 평균 레벨 상승: 기록 부족·하락은 null', () {
    expect(levelPerDay([(date: '2026-11-01', progress: 270.0)]), isNull);
    expect(levelPerDay([(date: '2026-11-01', progress: 270.0), (date: '2026-11-11', progress: 271.0)]), closeTo(0.1, 1e-9));
    expect(levelPerDay([(date: '2026-11-01', progress: 271.0), (date: '2026-11-11', progress: 270.0)]), isNull);
  });

  test('메이플 숫자 요약: 레벨업 예상·결정석·목표 남은 주', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    final now = DateTime(2026, 11, 13, 12);
    store.characters.add(MapleCharacter(id: 'c', name: '단풍이', ocid: 'o', job: '아크메이지', world: '스카니아',
        level: 276, expRate: 50, history: [
          MapleSnapshot(date: '2026-11-03', level: 275, expRate: 50),
          MapleSnapshot(date: '2026-11-13', level: 276, expRate: 50),
        ]));
    store.games.add(Game(id: 'g', name: '메이플스토리', resetHour: 0, weeklyResetWeekday: DateTime.thursday,
        crystalWeeks: {'2026-10-29': 2000000000, '2026-11-05': 4000000000},
        goals: [Goal(id: 'm', title: '무기', current: 3000000000, target: 30000000000, autoMetric: 'crystal')]));
    final t = mapleContext(store, now);
    expect(t, contains('하루 평균 0.100레벨'));
    expect(t, contains('다음 레벨까지 약 5일'));
    expect(t, contains('평균 30억'));
    expect(t, contains('약 9주 남음')); // (300억-30억)/30억
  });

  test('리포트·코치 해석', () {
    final now = DateTime(2026, 11, 13, 12);
    final r = parseReport({'summary': '잘 보냈어요', 'highlights': ['보고서 제출'], 'nextWeek': ['운동 3회']}, now);
    expect(r.id, 'report:2026-11-13');
    expect(r.body, allOf(contains('잘 보냈어요'), contains('· 보고서 제출')));
    expect(r.bullets, ['운동 3회']);
    final c = parseCoach({'answer': '약 5일', 'points': ['몬파 매일']}, '레벨업 언제?', now);
    expect((c.type, c.title, c.body), ('coach', '레벨업 언제?', '약 5일'));
  });

  test('대화: 모르는 작업은 버리고, 각 작업이 실제로 적용됨', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    final ai = AiService(store, await SharedPreferences.getInstance());
    final now = DateTime(2026, 11, 13, 12);
    store.tasks.add(Task(id: 't', title: '보고서', category: TaskCategory.work));
    store.games.add(Game(id: 'g', name: '메이플스토리', resetHour: 0, chores: [Chore(id: 'c', title: '몬스터 파크', period: ChorePeriod.daily)]));
    store.commit();

    final n = parseChat({
      'reply': '넣어둘게요',
      'actions': [
        {'type': 'add_schedule', 'title': '치과', 'date': '2026-11-17', 'time': '14:00', 'game': false},
        {'type': 'add_task', 'title': '영수증 정리', 'due': null, 'category': 'personal'},
        {'type': 'complete_task', 'title': '보고서'},
        {'type': 'check_chore', 'chore': '몬스터 파크'},
        {'type': 'delete_everything'},
      ],
    }, '치과 넣어줘', now);
    expect(n.actions.length, 4);
    expect(describeAction(n.actions[0]), '일정 추가: 치과 · 2026-11-17 14:00');

    expect(n.actions.map(ai.applyAction).toList(), ['추가했어요', '추가했어요', '완료로 표시했어요', '체크했어요']);
    expect(store.schedules.single.start, DateTime(2026, 11, 17, 14));
    expect(store.tasks.map((t) => (t.title, t.done)), [('보고서', true), ('영수증 정리', false)]);
    final g = store.games.single;
    expect(g.isChoreDone(g.chores.single, DateTime.now()), isTrue);
    expect(ai.applyAction({'type': 'complete_task', 'title': '없는 일'}), contains('찾지 못했어요'));
  });

  group('폰·웹 → PC 대화 중계', () {
    test('대기 상태는 JSON으로 오가고, 답이 끝나면 사라진다', () {
      final n = AiNote(id: 'chat:1', type: 'chat', title: '안녕', body: '', createdAt: DateTime(2026, 11, 13), status: 'pending');
      final back = AiNote.fromJson(n.toJson());
      expect(back.status, 'pending');
      expect(back.waiting, isTrue);
      final done = AiNote(id: 'chat:1', type: 'chat', title: '안녕', body: '네', createdAt: DateTime(2026, 11, 13));
      expect(done.toJson().containsKey('status'), isFalse);
      expect(AiNote.fromJson(done.toJson()).waiting, isFalse);
    });

    test('폰이 보낸 요청에 PC가 답한다 (pending → 답)', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final phoneStore = AppStore(prefs);
      // 폰: CLI 없음 → 요청만 저장
      AiService(phoneStore, prefs, supportedOverride: false).requestChat('오늘 뭐 해?');
      final req = phoneStore.notes.single;
      expect(req.status, 'pending');

      // PC: 같은 요청이 동기화로 들어오면 답한다
      final pcStore = AppStore(prefs);
      final prompts = <String>[];
      AiService(pcStore, prefs, claimWait: Duration.zero, askOverride: (p) async {
        prompts.add(p);
        return {'reply': '보고서부터 해요', 'actions': []};
      });
      pcStore.saveNote(AiNote.fromJson(req.toJson()));
      await pumpEventQueue();

      final ans = pcStore.notes.single;
      expect(ans.id, req.id);
      expect(ans.status, isNull);
      expect(ans.body, '보고서부터 해요');
      expect(prompts.single, contains('오늘 뭐 해?'));
    });

    test('답하기를 끄거나 오래된 요청은 무시, 실패는 error', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = AppStore(prefs);
      final ai = AiService(store, prefs, claimWait: Duration.zero, askOverride: (_) async => throw ClaudeCliException('로그인 필요'));
      store.saveNote(AiNote(
          id: 'chat:old', type: 'chat', title: '옛날', body: '', status: 'pending',
          createdAt: DateTime.now().subtract(const Duration(hours: 1))));
      await pumpEventQueue();
      expect(store.notes.single.status, 'pending');

      ai.serveRemote = false;
      store.saveNote(AiNote(id: 'chat:new', type: 'chat', title: '지금', body: '', status: 'pending', createdAt: DateTime.now()));
      await pumpEventQueue();
      expect(store.notes.firstWhere((n) => n.id == 'chat:new').status, 'pending');

      ai.serveRemote = true;
      await pumpEventQueue();
      final n = store.notes.firstWhere((n) => n.id == 'chat:new');
      expect(n.status, 'error');
      expect(n.body, contains('로그인 필요'));
    });

    Future<(AppStore, AiService)> phone(Future<Map<String, dynamic>> Function(String, String) relay,
        {Duration relayWait = Duration.zero}) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = AppStore(prefs);
      return (store, AiService(store, prefs, supportedOverride: false, claimWait: Duration.zero, relayWait: relayWait, relay: relay));
    }

    test('PC가 안 받으면 폰이 서버로 묻는다', () async {
      final asked = <(String, String)>[];
      final (store, ai) = await phone((p, m) async {
        asked.add((p, m));
        return {'reply': '치과 가는 날이에요', 'actions': [], 'remember': ['화요일은 치과']};
      });
      ai.requestChat('내일 뭐 있어?');
      await pumpEventQueue();
      final chat = store.notes.firstWhere((n) => n.type == 'chat');
      expect((chat.status, chat.body), (null, '치과 가는 날이에요'));
      expect(asked.single.$1, contains('내일 뭐 있어?'));
      expect(asked.single.$2, 'sonnet');
      expect(ai.memories.single.title, '화요일은 치과');
    });

    test('기다리는 사이 PC가 잡으면 폰은 서버에 묻지 않는다', () async {
      var calls = 0;
      final (store, ai) = await phone((_, _) async {
        calls++;
        return {'reply': 'x', 'actions': []};
      }, relayWait: const Duration(milliseconds: 50));
      ai.requestChat('안녕');
      await pumpEventQueue();
      final req = store.notes.single;
      store.saveNote(AiNote(id: req.id, type: 'chat', title: req.title, body: '', createdAt: req.createdAt,
          status: 'working', by: 'pc', claimedAt: DateTime.now()));
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(calls, 0);
      expect(store.notes.single.by, 'pc');
    });

    test('서버를 못 쓰면 한 번만 묻고 다시 PC를 기다린다, 서버 오류는 보여 준다', () async {
      var calls = 0;
      final (store, ai) = await phone((_, _) async {
        calls++;
        throw const RelayUnavailable();
      });
      ai.requestChat('안녕');
      await pumpEventQueue();
      expect(calls, 1);
      expect((store.notes.single.status, store.notes.single.by), ('pending', null));
      expect(ai.willRelay(store.notes.single), isFalse);

      final (store2, ai2) = await phone((_, _) async => throw const ClaudeCliException('크레딧 부족'));
      ai2.requestChat('안녕');
      await pumpEventQueue();
      expect(store2.notes.single.status, 'error');
      expect(store2.notes.single.body, contains('서버에서 답하지 못했어요: 크레딧 부족'));
    });
  });

  test('읽어줄 때 이모지·기호는 빼고 읽는다', () {
    expect(spokenText('✨ **오늘** 할 일 → 보고서 · 헬스'), '오늘 할 일 보고서 헬스');
  });

  test('대화 말투: 비서·친구·연인에 따라 첫 줄이 바뀐다', () {
    final now = DateTime(2026, 11, 15);
    expect(chatPrompt('안녕', '', [], now, hideGames: false), contains('비서'));
    expect(chatPrompt('안녕', '', [], now, hideGames: false, persona: 'friend'), contains('반말'));
    final lover = chatPrompt('안녕', '', [], now, hideGames: true, persona: 'lover');
    expect(lover, contains('연인'));
    expect(lover, contains('노골적인 성적 묘사는 하지 마'));
    expect(lover, isNot(contains('메이플')));
  });

  group('업무 코치', () {
    test('상황: 게임 없이 업무·개인 할 일과 2주 일정, 마감 D-day', () async {
      SharedPreferences.setMockInitialValues({});
      final store = AppStore(await SharedPreferences.getInstance());
      final now = DateTime(2026, 11, 16, 10);
      store.games.add(Game(id: 'g', name: '메이플스토리'));
      store.schedules.addAll([
        Schedule(id: 's1', title: '주간회의', start: DateTime(2026, 11, 18, 14)),
        Schedule(id: 's2', title: '하드 윌', start: DateTime(2026, 11, 17, 21), gameId: 'g'),
      ]);
      store.tasks.addAll([
        Task(id: 't1', title: '분기 보고서', category: TaskCategory.work, due: DateTime(2026, 11, 19), memo: '매출 표 포함'),
        Task(id: 't2', title: '세금 신고', category: TaskCategory.etc, due: DateTime(2026, 11, 14)),
        Task(id: 't3', title: '끝난 일', category: TaskCategory.work, done: true),
      ]);
      final c = workContext(store, now);
      expect(c, allOf(contains('주간회의'), contains('분기 보고서'), contains('D-3'), contains('매출 표 포함'),
          contains('세금 신고'), contains('2일 지남')));
      expect(c, isNot(anyOf(contains('하드 윌'), contains('메이플'), contains('끝난 일'))));
    });

    test('답 해석: 완료·추가 제안만 받고, 일정은 항상 게임 아님', () {
      final n = parseWorkCoach({
        'answer': '보고서부터 하자',
        'points': ['자료 모으기', ' '],
        'actions': [
          {'type': 'add_task', 'title': '자료 모으기', 'due': '2026-11-17', 'category': 'work'},
          {'type': 'add_schedule', 'title': '집중 시간', 'date': '2026-11-17', 'time': '10:00', 'game': true},
          {'type': 'check_chore', 'chore': '하드 윌'},
        ],
      }, '오늘 뭐부터?', DateTime(2026, 11, 16));
      expect(n.type, 'work');
      expect(n.bullets, ['자료 모으기']);
      expect(n.actions.map((a) => a['type']), ['add_task', 'add_schedule']);
      expect(n.actions[1]['game'], isFalse);
    });

    test('질문하면 업무 상황으로 묻고 결과를 저장한다', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = AppStore(prefs);
      store.tasks.add(Task(id: 't', title: '분기 보고서', category: TaskCategory.work));
      String? prompt;
      final ai = AiService(store, prefs, askOverride: (p) async {
        prompt = p;
        return {'answer': '쪼개 볼게요', 'points': [], 'actions': []};
      });
      final note = await ai.workCoach('보고서 쪼개 줘');
      expect(prompt, allOf(contains('분기 보고서'), contains('보고서 쪼개 줘'), contains('게임 이야기는 하지 마')));
      expect(store.notes.single.id, note.id);
    });
  });

  test('답의 마크다운 굵게·제목 기호는 지우고 보여준다', () {
    expect(plainText('**1순위: 보험**\n## 다음\n내용'), '1순위: 보험\n다음\n내용');
  });

  group('PC 여러 대가 켜져 있을 때', () {
    // 같은 계정의 PC 두 대가 같은 동기화 상태를 본다고 가정 (한 store 를 같이 씀)
    Future<(AppStore, List<String>)> twoPcs({required bool aVoice, required bool bVoice}) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = AppStore(prefs);
      final asked = <String>[];
      for (final (name, voice) in [('A', aVoice), ('B', bVoice)]) {
        AiService(store, prefs,
            deviceIdOverride: name,
            claimWait: const Duration(milliseconds: 20),
            voiceReady: () async => voice,
            askOverride: (_) async {
              asked.add(name);
              return {'reply': '$name 가 답함', 'actions': []};
            });
      }
      return (store, asked);
    }

    AiNote request(String id, {String status = 'pending', String? by, DateTime? claimedAt}) => AiNote(
        id: id, type: 'chat', title: '질문', body: '', createdAt: DateTime.now(), status: status, by: by, claimedAt: claimedAt);

    test('내 목소리가 준비된 PC가 먼저 잡고, 다른 PC는 물러난다', () async {
      final (store, asked) = await twoPcs(aVoice: false, bVoice: true);
      store.saveNote(request('chat:1'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(asked, ['B']);
      final n = store.notes.single;
      expect((n.status, n.by, n.body), (null, 'B', 'B 가 답함'));
    });

    test('둘 다 같은 조건이어도 한 대만 답한다', () async {
      final (store, asked) = await twoPcs(aVoice: false, bVoice: false);
      store.saveNote(request('chat:2'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(asked.length, 1);
      expect(store.notes.single.status, isNull);
    });

    test('다른 PC가 잡고 3분 넘게 못 끝낸 요청은 이어받는다', () async {
      final (store, asked) = await twoPcs(aVoice: true, bVoice: false);
      store.saveNote(request('chat:3',
          status: 'working', by: 'C', claimedAt: DateTime.now().subtract(const Duration(minutes: 5))));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(asked, ['A']);
      // 방금 잡힌 요청은 건드리지 않는다
      store.saveNote(request('chat:4', status: 'working', by: 'C', claimedAt: DateTime.now()));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(asked, ['A']);
    });

    test('잡은 기기·시각은 JSON으로 오간다', () {
      final at = DateTime(2026, 11, 18, 9);
      final back = AiNote.fromJson(request('chat:5', status: 'working', by: 'A', claimedAt: at).toJson());
      expect((back.by, back.claimedAt), ('A', at));
    });
  });

  test('대화 기억: 새로 알게 된 건 저장하고 다음 대화·계획 프롬프트에 넣는다, 중복은 안 넣음', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);
    final prompts = <String>[];
    final ai = AiService(store, prefs, supportedOverride: false, askOverride: (p) async {
      prompts.add(p);
      return {'reply': '알겠어', 'actions': [], 'remember': ['월요일 오전엔 회의가 많음', '']};
    });
    await ai.chat('나 월요일 오전엔 회의 많아');
    await ai.chat('그렇다고');
    expect(ai.memories.map((m) => m.title), ['월요일 오전엔 회의가 많음']);
    expect(prompts.first, isNot(contains('[기억] (예전')));
    expect(prompts.last, contains('- 월요일 오전엔 회의가 많음'));
    ai.remember = false;
    await ai.chat('또');
    expect(prompts.last, isNot(contains('[기억] (예전')));
  });

  test('대화: remember가 문장 하나·이상한 값이어도, actions가 목록이 아니어도 답은 저장된다', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);
    var answer = <String, dynamic>{'reply': '좋아', 'remember': '아침형 인간', 'actions': '없음'};
    final ai = AiService(store, prefs, supportedOverride: false, askOverride: (_) async => answer);
    final n = await ai.chat('나 아침형이야');
    expect(n.body, '좋아');
    expect(n.actions, isEmpty);
    expect(store.notes.where((x) => x.type == 'chat').single.body, '좋아');
    expect(ai.memories.single.title, '아침형 인간');
    answer = {'reply': '응', 'remember': 42};
    await ai.chat('또');
    expect(store.notes.where((x) => x.type == 'chat').length, 2);
  });
}
