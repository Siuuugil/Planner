import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/ai/app_voice.dart';
import 'package:game_planner/ai/voice.dart';
import 'package:game_planner/ai/wav.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/data/store_scope.dart';
import 'package:game_planner/screens/settings_screen.dart';
import 'package:game_planner/ui/kit.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const tts = MethodChannel('flutter_tts');
  const files = [('a.bin', 600), ('b.bin', 400)];
  late Directory dir;
  late SharedPreferences prefs;
  late List<String> phone; // 폰 기본 음성이 읽은 글

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    dir = Directory.systemTemp.createTempSync('voice');
    phone = [];
    messenger.setMockMethodCallHandler(AppVoice.channel, (c) async => c.method == 'voiceDir' ? dir.path : null);
    messenger.setMockMethodCallHandler(tts, (c) async {
      if (c.method == 'speak') phone.add('${c.arguments is Map ? (c.arguments as Map)['text'] : c.arguments}');
      return 1;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(AppVoice.channel, null);
    messenger.setMockMethodCallHandler(tts, null);
    dir.deleteSync(recursive: true);
  });

  test('시각은 "9시 30분"으로 읽는다', () {
    expect(spokenText('밤 9:30, 15:00에 회의, 12:05'), '밤 9시 30분, 15시에 회의, 12시 5분');
    expect(spokenText('1:02:03 비율 3:1'), '1:02:03 비율 3:1');
  });

  test('첫 묶음은 짧게, 나머지는 모아서, 빠지는 글 없이', () {
    final parts = speechParts('네. 내일은 치과 가는 날이에요. 오후 2시예요.\n끝나면 보고서를 마무리해요!');
    expect(parts, ['네. 내일은 치과 가는 날이에요.', '오후 2시예요. 끝나면 보고서를 마무리해요!']);
    expect(speechParts(' \n '), isEmpty);
  });

  test('wav: 머리글과 길이가 맞고 작은 소리는 2배까지 키운다', () {
    final d = ByteData.sublistView(wavOf(Float32List.fromList([0, 0.25, -0.25]), 44100));
    expect(d.lengthInBytes, 50);
    expect((d.getUint32(24, Endian.little), d.getUint32(40, Endian.little)), (44100, 6));
    expect(d.getInt16(46, Endian.little), closeTo(16384, 2));
  });

  test('받다가 끊기면 다 받은 파일은 두고 이어서 받는다, 지우면 폰 음성으로', () async {
    final asked = <String>[];
    var broken = true;
    final app = AppVoice(prefs, files: files, client: MockClient.streaming((req, _) async {
      final name = req.url.pathSegments.last;
      asked.add(name);
      return http.StreamedResponse(Stream.value(List.filled(name == 'a.bin' ? 600 : (broken ? 100 : 400), 1)), 200);
    }));
    await app.open();
    expect(app.ready, isFalse);
    await app.download();
    expect((app.ready, app.percent, app.status != null), (false, null, true));
    broken = false;
    await app.download();
    expect((app.ready, app.status), (true, null));
    expect(asked, ['a.bin', 'b.bin', 'b.bin']);

    final again = AppVoice(prefs, files: files);
    await again.open();
    expect(again.ready, isTrue);
    await again.remove();
    expect((again.ready, dir.listSync().length), (false, 0));
  });

  group('읽기', () {
    const text = '내일은 치과 가는 날이에요. 끝나면 보고서를 마무리해요.';
    late List<String> made;
    late List<int> played;

    VoiceService make(Future<Uint8List?> Function(String, int) engine) {
      made = [];
      played = [];
      final app = AppVoice(prefs, makeOverride: (t, sid) {
        made.add('$sid|$t');
        return engine(t, sid);
      })
        ..ready = true
        ..sid = 6;
      return VoiceService(prefs, app: app)..playBytes = (b, _) async => played.add(b.first);
    }

    test('묶음을 차례대로 읽고, 고른 목소리를 쓴다', () async {
      final v = make((t, _) async => Uint8List.fromList([t.startsWith('내일') ? 1 : 2]));
      await v.speak(text);
      expect(made, ['6|내일은 치과 가는 날이에요.', '6|끝나면 보고서를 마무리해요.']);
      expect(played, [1, 2]);
      expect(phone, isEmpty);
      expect(v.speaking, isFalse);
    });

    test('만들지 못하면 남은 글을 폰 음성이 읽는다', () async {
      final v = make((t, _) async => t.startsWith('내일') ? Uint8List.fromList([1]) : null);
      await v.speak(text);
      expect(played, [1]);
      expect(phone, ['끝나면 보고서를 마무리해요.']);
    });

    test('멈추면 다음 묶음도, 폰 음성도 이어지지 않는다', () async {
      final gate = Completer<Uint8List?>();
      final v = make((_, _) => gate.future);
      final reading = v.speak(text);
      await pumpEventQueue();
      expect(v.speaking, isTrue);
      await v.stopSpeaking();
      gate.complete(Uint8List.fromList([1]));
      await reading;
      expect([...played, ...phone], isEmpty);
      expect(v.speaking, isFalse);
    });
  });

  testWidgets('설정: 받기 전과 받은 뒤, 좁은 폰에서도 안 넘친다', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = AppVoice(prefs, makeOverride: (_, _) async => null);
    await tester.pumpWidget(StoreScope(
      store: AppStore(prefs),
      child: VoiceScope(
        voice: VoiceService(prefs, app: app),
        child: MaterialApp(theme: appTheme(), home: const SettingsScreen(group: 'appvoice')),
      ),
    ));
    expect(find.text('목소리 받기'), findsOneWidget);
    expect(find.textContaining('145MB'), findsOneWidget);
    app
      ..percent = 40
      ..notifyListeners();
    await tester.pump();
    expect(find.textContaining('받는 중 40%'), findsOneWidget);
    app
      ..percent = null
      ..ready = true
      ..notifyListeners();
    await tester.pump();
    await tester.tap(find.text('남자 2'));
    await tester.pump();
    expect(app.sid, 6);
    await tester.tap(find.text('들어 보기'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('만들지 못했어요'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
