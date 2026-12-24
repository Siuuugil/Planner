import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/phone_update.dart';
import 'package:game_planner/ui/kit.dart';
import 'package:game_planner/widgets/update_bar.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final apk = List.filled(1000, 7);
  late Directory dir;
  late List<MethodCall> calls;
  late int downloads, build, status;
  late bool allowed;
  late String answer;
  late String? digest;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('upd');
    calls = [];
    downloads = 0;
    build = 90;
    status = 200;
    allowed = true;
    answer = 'opened';
    digest = 'sha256:${'a' * 64}';
    messenger.setMockMethodCallHandler(PhoneUpdate.channel, (c) async {
      calls.add(c);
      return switch (c.method) { 'dir' => dir.path, 'canInstall' => allowed, 'install' => answer, _ => true };
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(PhoneUpdate.channel, null);
    dir.deleteSync(recursive: true);
  });

  PhoneUpdate make({int current = 80}) => PhoneUpdate(
        build: current,
        client: MockClient.streaming((req, _) async {
          if (req.url.host == 'api.github.com') {
            return http.StreamedResponse(
                Stream.value(utf8.encode(jsonEncode({
                  'body': '(#$build)',
                  'assets': [
                    {'name': 'MyPlanner.apk', 'browser_download_url': 'https://github.com/x.apk', 'size': 1000, 'digest': digest},
                  ],
                }))),
                200);
          }
          downloads++;
          return http.StreamedResponse(Stream.fromIterable([apk.sublist(0, 400), apk.sublist(400)]), status);
        }),
      );
  List<String> installs() => [for (final c in calls) if (c.method == 'install') '${c.arguments['name']}|${c.arguments['sha256']}'];
  List<String> files() => [for (final f in dir.listSync()) f.uri.pathSegments.last];

  test('받아서 설치 화면까지, 다시 누르면 또 받지 않는다', () async {
    File('${dir.path}/MyPlanner-70.apk').writeAsStringSync('옛것');
    final u = make();
    final seen = <int>{};
    u.addListener(() => seen.add(u.percent));
    await u.check();
    expect((u.hasUpdate, u.stage), (true, UpdateStage.idle));
    await u.install();
    expect(u.stage, UpdateStage.ready);
    expect(seen, containsAll([40, 100]));
    expect(files(), ['MyPlanner-90.apk']);
    expect(installs(), ['MyPlanner-90.apk|${'a' * 64}']);
    await u.install();
    expect((downloads, installs().length), (1, 2));
  });

  test('허용이 꺼져 있으면 기다렸다가, 켜고 돌아오면 이어서 설치', () async {
    allowed = false;
    final u = make();
    await u.install();
    expect((u.stage, installs().length), (UpdateStage.permission, 0));
    await u.resumed();
    expect(u.stage, UpdateStage.permission);
    allowed = true;
    await u.resumed();
    expect((u.stage, downloads, installs().length), (UpdateStage.ready, 1, 1));
  });

  test('파일이 다르거나 끊기거나 검사값이 없으면 설치하지 않는다', () async {
    answer = 'bad';
    var u = make();
    await u.install();
    expect((u.stage, files().length), (UpdateStage.failed, 0));

    status = 404;
    u = make();
    await u.install();
    expect((u.stage, files().length), (UpdateStage.failed, 0));

    digest = null;
    calls.clear();
    u = make();
    await u.install();
    expect((u.stage, installs().length), (UpdateStage.failed, 0));
  });

  test('최신이면 아무것도 안 하고, 나중에를 누르면 더 새 것이 나올 때까지 숨긴다', () async {
    final same = make(current: 90);
    await same.install();
    expect((same.hasUpdate, same.stage, downloads), (false, UpdateStage.idle, 0));
    final u = make();
    await u.check();
    u.later();
    expect(u.showBar, isFalse);
    build = 91;
    await u.check();
    expect(u.showBar, isTrue);
  });

  testWidgets('아래 줄: 단계마다 안 넘치고 단추가 맞다', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final u = make();
    await u.check();
    await tester.pumpWidget(MaterialApp(theme: appTheme(), home: Scaffold(body: UpdateBar(update: u))));
    for (final (s, label) in [
      (UpdateStage.idle, '업데이트'),
      (UpdateStage.permission, '허용하러 가기'),
      (UpdateStage.ready, '설치'),
      (UpdateStage.failed, '다시'),
    ]) {
      u.stage = s;
      u.notifyListeners();
      await tester.pump();
      expect(find.widgetWithText(FilledButton, label), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$s');
    }
    u
      ..stage = UpdateStage.downloading
      ..percent = 43
      ..notifyListeners();
    await tester.pump();
    expect(find.text('받는 중 43%'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    u
      ..stage = UpdateStage.idle
      ..later();
    await tester.pump();
    expect(find.text('새 버전이 나왔어요'), findsNothing);
  });
}
