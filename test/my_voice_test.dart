import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/ai/voice.dart';
import 'package:game_planner/data/store_scope.dart';
import 'package:game_planner/screens/settings_screen.dart';
import 'package:game_planner/ui/kit.dart';
import 'package:game_planner/ai/ai_service.dart';
import 'package:game_planner/ai/my_voice.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/models/ai_note.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  test('AI가 고른 감정을 읽고, 모르는 감정은 보통으로', () {
    final now = DateTime(2026, 11, 14);
    expect(parseChat({'reply': '잘했어요!', 'emotion': 'happy'}, 'q', now).emotion, 'happy');
    expect(parseChat({'reply': '음', 'emotion': 'angry'}, 'q', now).emotion, 'neutral');
    expect(parseChat({'reply': '음'}, 'q', now).emotion, 'neutral');
  });

  test('감정·음성 경로는 JSON으로 오간다', () {
    final n = AiNote(id: 'chat:1', type: 'chat', title: 'q', body: 'a', createdAt: DateTime(2026, 11, 14))
        .withVoice(emotion: 'calm', audio: 'u/chat_1.mp3');
    final back = AiNote.fromJson(n.toJson());
    expect((back.emotion, back.audio), ('calm', 'u/chat_1.mp3'));
  });

  group('PC가 답에 내 목소리 붙이기', () {
    Future<(AppStore, AiService, List<String>)> setup(
        Future<String?> Function(String, String, String) maker) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = AppStore(prefs);
      final removed = <String>[];
      final ai = AiService(store, prefs,
          claimWait: Duration.zero,
          askOverride: (_) async => {'reply': '보스 다 잡았네요!', 'emotion': 'excited', 'actions': []},
          voiceMaker: maker,
          voiceRemover: (p) async => removed.addAll(p));
      return (store, ai, removed);
    }

    test('폰 요청에 답하면 감정에 맞는 음성 파일이 같이 저장된다', () async {
      final calls = <String>[];
      final (store, _, _) = await setup((id, text, emotion) async {
        calls.add('$id|$text|$emotion');
        return 'u/$id.mp3';
      });
      store.saveNote(AiNote(id: 'chat:9', type: 'chat', title: '이번 주 어때?', body: '', createdAt: DateTime.now(), status: 'pending'));
      await pumpEventQueue();
      final n = store.notes.single;
      expect(n.status, isNull);
      expect(n.audio, 'u/chat:9.mp3');
      expect(n.emotion, 'excited');
      expect(calls, ['chat:9|보스 다 잡았네요!|excited']);
    });

    test('글 답이 먼저 보이고(voice), 음성이 다 되면 붙는다', () async {
      final gate = Completer<String?>();
      final (store, ai, _) = await setup((id, _, _) => gate.future);
      final note = await ai.chat('안녕');
      expect(store.notes.single.voicing, isTrue);
      expect(store.notes.single.body, '보스 다 잡았네요!');
      gate.complete('u/${note.id}.mp3');
      await pumpEventQueue();
      expect(store.notes.single.status, isNull);
      expect(store.notes.single.audio, 'u/${note.id}.mp3');
    });

    test('음성 만들기가 실패해도 글 답은 온다, 지우면 파일도 지운다', () async {
      final (store, ai, removed) = await setup((_, _, _) async => throw MyVoiceException('서버 꺼짐'));
      final note = await ai.chat('안녕');
      expect(note.body, '보스 다 잡았네요!');
      expect(note.audio, isNull);

      store.saveNote(note.withVoice(audio: 'u/a.mp3'));
      ai.deleteChats(store.notes.where((n) => n.type == 'chat').toList());
      await pumpEventQueue();
      expect(store.notes, isEmpty);
      expect(removed, ['u/a.mp3']);
    });
  });

  test('음성 서버 클라이언트: 연결 확인 · mp3 받기 · 오류 메시지', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    late Map<String, dynamic> sent;
    final mv = MyVoice(prefs, client: MockClient((req) async {
      if (req.url.path == '/health') {
        return http.Response(jsonEncode({'engine': 'gptsovits', 'emotions': ['happy', 'neutral'], 'format': 'mp3'}), 200);
      }
      sent = jsonDecode(req.body) as Map<String, dynamic>;
      if (sent['text'] == '') return http.Response.bytes(utf8.encode(jsonEncode({'error': 'text 가 비어 있어요'})), 400);
      return http.Response.bytes(Uint8List.fromList([1, 2, 3]), 200, headers: {'content-type': 'audio/mpeg'});
    }));
    expect(mv.url, MyVoice.defaultUrl);
    mv.url = 'http://127.0.0.1:9900/';
    expect(mv.url, 'http://127.0.0.1:9900');
    expect(await mv.health(), contains('gptsovits'));
    final clip = await mv.speak('안녕', 'happy');
    expect((clip.ext, clip.bytes.length, sent['emotion']), ('mp3', 3, 'happy'));
    expect(() => mv.speak('', 'neutral'),
        throwsA(isA<MyVoiceException>().having((e) => e.message, 'message', contains('비어'))));
  });

  test('VoiceStudio 엔진: ElevenLabs 호환 API로 목소리 목록·읽기, 키는 xi-api-key로', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final reqs = <http.Request>[];
    final mv = MyVoice(prefs, client: MockClient((req) async {
      reqs.add(req);
      if (req.url.path == '/elevenlabs/v1/voices') {
        return http.Response.bytes(
            utf8.encode(jsonEncode({
              'voices': [
                {'voice_id': 'default', 'name': '기본'},
                {'voice_id': 'v1', 'name': '내 목소리'},
              ]
            })),
            200);
      }
      return http.Response.bytes(Uint8List.fromList([9, 9]), 200, headers: {'content-type': 'audio/mpeg'});
    }));
    mv
      ..engine = 'voicestudio'
      ..vsApiKey = 'k123'
      ..vsVoice = 'v1';
    expect(await mv.health(), contains('지금: 내 목소리'));
    final clip = await mv.speak('안녕', 'happy');
    final last = reqs.last;
    expect(last.url.toString(), 'http://127.0.0.1:3900/elevenlabs/v1/text-to-speech/v1?output_format=mp3_44100_128');
    expect(last.headers['xi-api-key'], 'k123');
    expect(jsonDecode(last.body), {'text': '안녕', 'language_code': 'ko'});
    expect((clip.ext, clip.bytes.length), ('mp3', 2));
  });

  testWidgets('설정: 직접 쓴 문장을 고른 감정으로 음성 서버에 그대로 보낸다', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows; // '내 목소리'는 PC 화면에만 나옴
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AppStore(prefs);
    final ai = AiService(store, prefs, askOverride: (_) async => {});
    final sent = <Map<String, dynamic>>[];
    final mv = MyVoice(prefs, client: MockClient((req) async {
      sent.add(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response.bytes(Uint8List.fromList([1, 2, 3]), 200, headers: {'content-type': 'audio/mpeg'});
    }));
    final voice = VoiceService(prefs);
    await tester.pumpWidget(StoreScope(
      store: store,
      child: AiScope(
        ai: ai,
        child: VoiceScope(voice: voice, myVoice: mv, child: MaterialApp(theme: appTheme(), home: const SettingsScreen(group: 'voice'))),
      ),
    ));
    await tester.scrollUntilVisible(find.text('읽어보기'), 300, scrollable: find.byType(Scrollable).first);
    await tester.enterText(find.widgetWithText(TextField, '예: 오늘 하루도 고생 많았어. 얼른 씻고 자자.'), '자기야 오늘 고생했어');
    await tester.ensureVisible(find.text('읽어보기'));
    await tester.pump();
    await tester.tap(find.text('읽어보기'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(sent.single['text'], '자기야 오늘 고생했어');
    expect(sent.single['emotion'], 'neutral');
    debugDefaultTargetPlatformOverride = null;
  });
}
