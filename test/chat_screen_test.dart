import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/ai/ai_service.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/data/store_scope.dart';
import 'package:game_planner/models/ai_note.dart';
import 'package:game_planner/screens/ai_screen.dart';
import 'package:game_planner/screens/chat_screen.dart';
import 'package:game_planner/ui/kit.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  testWidgets('대화 화면: 기다리는 요청·답·오류 표시, 보내면 PC가 답한다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);
    final ai = AiService(store, prefs, askOverride: (_) async => {'reply': '좋아요, 보고서부터!', 'actions': []});
    ai.serveRemote = false; // 미리 넣은 요청은 그대로 두고 화면만 확인
    final now = DateTime.now();
    store.saveNote(AiNote(id: 'chat:a', type: 'chat', title: '폰 질문', body: '', createdAt: now, status: 'working'));
    store.saveNote(AiNote(id: 'chat:b', type: 'chat', title: '실패한 질문', body: '로그인 필요', createdAt: now, status: 'error'));

    await tester.pumpWidget(StoreScope(
      store: store,
      child: AiScope(ai: ai, child: MaterialApp(theme: appTheme(), home: const ChatScreen())),
    ));
    expect(find.textContaining('PC가 답하는 중…'), findsOneWidget);
    expect(find.textContaining('답을 못 받았어요'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '오늘 뭐 해?');
    await tester.tap(find.byTooltip('보내기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('좋아요, 보고서부터!'), findsOneWidget);
  });

  testWidgets('비서 화면: 답하는 중 표시는 하나만, 기억한 것은 답 아래에서 고치고 지운다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);
    final reply = Completer<Map<String, dynamic>>();
    final ai = AiService(store, prefs, askOverride: (_) => reply.future);
    await tester.pumpWidget(StoreScope(
      store: store,
      child: AiScope(ai: ai, child: MaterialApp(theme: appTheme(), home: const AiScreen())),
    ));
    await tester.enterText(find.byType(TextField), '8시 출근이야. 기억해 둬');
    await tester.tap(find.byTooltip('보내기'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('답하는 중'), findsOneWidget);

    // 다른 칸에 다녀와도 질문과 표시가 그대로
    await tester.tap(find.text('리포트'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('대화'));
    await tester.pump();
    expect(find.text('8시 출근이야. 기억해 둬'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    reply.complete({'reply': '알겠어요', 'actions': [], 'remember': ['8시 출근']});
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('기억 1개'), findsOneWidget);

    final saved = AiNote.fromJson(store.notes.firstWhere((n) => n.type == 'chat').toJson());
    expect(saved.remembered, [ai.memories.single.id]);

    await tester.tap(find.textContaining('기억했어요: 8시 출근', findRichText: true));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '9시 출근');
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(ai.memories.single.title, '9시 출근');
    expect(find.textContaining('기억했어요: 9시 출근', findRichText: true), findsOneWidget);

    await tester.tap(find.text('기억 1개'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('지우기'));
    await tester.pumpAndSettle();
    expect(ai.memories, isEmpty);
    expect(find.textContaining('기억했어요', findRichText: true), findsNothing);
  });

  testWidgets('기억 고쳐 쓰기: 바꾸면 되돌릴 수 있고, 고정한 기억은 먼저 물어본다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);
    var to = '9시 출근';
    final prompts = <String>[];
    final ai = AiService(store, prefs, askOverride: (p) async {
      prompts.add(p);
      return {'reply': '네', 'revise': [{'from': '- 8시 출근', 'to': to}], 'remember': [to]};
    });
    ai.addMemory('8시 출근');
    await tester.pumpWidget(StoreScope(
      store: store,
      child: AiScope(ai: ai, child: MaterialApp(theme: appTheme(), home: const ChatScreen())),
    ));
    await ai.chat('이제 9시 출근이야');
    await tester.pumpAndSettle();
    expect(prompts.single, contains('- 8시 출근'));
    expect(ai.memories.map((m) => m.title), ['9시 출근']); // 옛것과 둘 다 남지 않는다
    expect(find.text('기억을 바꿨어요: 8시 출근 → 9시 출근'), findsOneWidget);
    await tester.tap(find.text('되돌리기'));
    await tester.pumpAndSettle();
    expect(ai.memories.single.title, '8시 출근');
    expect(find.text('기억을 되돌렸어요: 8시 출근'), findsOneWidget);

    ai.pinMemory(ai.memories.single, true);
    to = '10시 출근';
    await ai.chat('이제 10시 출근이야');
    await tester.pumpAndSettle();
    expect(ai.memories.single.title, '8시 출근');
    expect(find.textContaining('바꿀까요? 8시 출근 → 10시 출근'), findsOneWidget);
    await tester.tap(find.text('바꾸기'));
    await tester.pumpAndSettle();
    expect((ai.memories.single.title, ai.memories.single.pinned), ('10시 출근', true));
    expect(find.text('기억을 바꿨어요: 8시 출근 → 10시 출근'), findsOneWidget);
  });

  test('고정한 기억은 한도를 넘겨도 남고, 고정은 10개까지', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);
    var n = 0;
    final ai = AiService(store, prefs, askOverride: (_) async => {
          'reply': '네',
          'remember': [for (var i = 0; i < 30; i++) '사실 ${n++}'],
        });
    ai.addMemory('8시 출근');
    ai.pinMemory(ai.memories.single, true);
    await ai.chat('a');
    await ai.chat('b');
    expect(ai.memories.first.title, '8시 출근');
    expect(ai.memories.length, AiService.maxMemories + 1);
    for (final m in ai.memories) {
      ai.pinMemory(m, true);
    }
    expect(ai.memories.where((m) => m.pinned).length, AiService.maxPinned);
    expect(AiNote.fromJson(ai.memories.first.toJson()).pinned, true);
  });

  testWidgets('15분이 지난 요청은 계속 도는 대신 다시 물어보라고 한다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);
    final ai = AiService(store, prefs, supportedOverride: false);
    store.saveNote(AiNote(
        id: 'chat:old', type: 'chat', title: '옛 질문', body: '', status: 'pending',
        createdAt: DateTime.now().subtract(const Duration(hours: 1))));
    await tester.pumpWidget(StoreScope(
      store: store,
      child: AiScope(ai: ai, child: MaterialApp(theme: appTheme(), home: const ChatScreen())),
    ));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('다시 물어봐 주세요'), findsOneWidget);
  });

  group('대화 지우기', () {
    late AppStore store;
    late AiService ai;
    final removed = <String>[];
    setUp(() async {
      removed.clear();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      store = AppStore(prefs);
      ai = AiService(store, prefs, supportedOverride: false, voiceRemover: (p) async => removed.addAll(p));
    });

    AiNote chat(String id, {String q = '질문', String a = '답', String? audio, String? status}) =>
        AiNote(id: id, type: 'chat', title: q, body: a, createdAt: DateTime(2026, 11, 18), audio: audio, status: status,
            actions: [{'type': 'add_task', 'title': 'x'}]);

    test('AI 답만 지우면 질문은 남고 제안·음성 파일도 지운다', () {
      store.saveNote(chat('c1', audio: 'u/c1.mp3'));
      ai.deleteChatPart(store.notes.single, question: false);
      final n = store.notes.single;
      expect((n.title, n.body, n.audio), ('질문', '', null));
      expect(n.actions, isEmpty);
      expect(removed, ['u/c1.mp3']);
    });

    test('내 말만 지우면 답은 남고, 둘 다 지우면 통째로 사라진다', () {
      store.saveNote(chat('c2'));
      ai.deleteChatPart(store.notes.single, question: true);
      expect((store.notes.single.title, store.notes.single.body), ('', '답'));
      ai.deleteChatPart(store.notes.single, question: false);
      expect(store.notes, isEmpty);
    });

    test('답을 기다리는 질문을 지우면 요청째 취소', () {
      store.saveNote(chat('c3', a: '', status: 'pending'));
      ai.deleteChatPart(store.notes.single, question: true);
      expect(store.notes, isEmpty);
    });

    testWidgets('말풍선 우클릭 → 삭제', (tester) async {
      store.saveNote(AiNote(id: 'c4', type: 'chat', title: '안녕', body: '반가워요', createdAt: DateTime.now()));
      await tester.pumpWidget(StoreScope(
        store: store,
        child: AiScope(ai: ai, child: MaterialApp(theme: appTheme(), home: const ChatScreen())),
      ));
      await tester.tap(find.text('반가워요'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI 답 삭제'));
      await tester.pumpAndSettle();
      expect(find.text('반가워요'), findsNothing);
      expect(find.text('안녕'), findsOneWidget);
      expect(store.notes.single.body, '');
    });
  });
}
