import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/data/capture.dart' show captureMessenger;
import 'package:game_planner/data/store_scope.dart';
import 'package:game_planner/models/maple_character.dart';
import 'package:game_planner/screens/score_section.dart';
import 'package:game_planner/ui/kit.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('복사한 글은 점수 하나일 때만 읽는다', () {
    expect(MapleScore.parse(' 46,293\n'), 46293);
    expect(MapleScore.parse('46293'), 46293);
    for (final t in [null, '', '환산 46,293', '46,293 37,749', '010-1234-5678', '12345678', '4,62', '099', '46.293']) {
      expect(MapleScore.parse(t), isNull, reason: '$t');
    }
  });

  test('같은 날은 합치고, 저장했다 읽어도 그대로, 가까운 쪽을 고른다', () {
    final c = MapleCharacter(id: 'a', name: '첫째캐', ocid: 'o')
      ..putScore('2026-12-30', score: 46293)
      ..putScore('2026-12-23', score: 44910, hexa: 36520)
      ..putScore('2026-12-30', hexa: 37749);
    final r = MapleCharacter.fromJson(c.toJson());
    expect([for (final s in r.scores) (s.date, s.score, s.hexa)],
        [('2026-12-23', 44910, 36520), ('2026-12-30', 46293, 37749)]);
    expect(r.looksHexa(46850), isFalse);
    expect(r.looksHexa(38120), isTrue);
    expect(MapleCharacter(id: 'b', name: 'b', ocid: 'b').toJson().containsKey('scores'), isFalse);
  });

  testWidgets('사이트에 갔다 온 뒤에만 클립보드를 보고, 복사한 점수를 적는다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('ko_KR');
    final store = AppStore(await SharedPreferences.getInstance());
    store.characters.add(MapleCharacter(id: 'a', name: '첫째캐', ocid: 'o', combatPower: 89632310));
    store.commit();
    var clip = '46,293', reads = 0;
    final urls = <String>[];
    final m = tester.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.getData') return null;
      reads++;
      return {'text': clip};
    });
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    m.setMockMethodCallHandler(launcher, (call) async {
      urls.add('${(call.arguments as Map)['url']}');
      return true;
    });
    addTearDown(() {
      m.setMockMethodCallHandler(SystemChannels.platform, null);
      m.setMockMethodCallHandler(launcher, null);
    });
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(
        theme: appTheme(),
        scaffoldMessengerKey: captureMessenger,
        home: Scaffold(
          body: Builder(builder: (context) => ListView(children: [ScoreSection(StoreScope.of(context).characterById('a')!)])),
        ),
      ),
    ));
    Future<void> leaveAndReturn() async {
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pumpAndSettle();
    }

    expect(find.text('아직 적은 환산이 없어요'), findsOneWidget);
    await leaveAndReturn();
    expect(reads, 0, reason: '사이트를 연 게 아니면 클립보드를 읽지 않는다');

    await tester.tap(find.text('환산주스탯에서 보기'));
    await tester.pumpAndSettle();
    expect(Uri.parse(urls.single).queryParameters, {'name': '첫째캐'});
    await leaveAndReturn();
    expect(find.text('방금 복사한 점수예요'), findsOneWidget);
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(store.characterById('a')!.scores.single.score, 46293);
    expect(find.text('46,293'), findsOneWidget);
    expect(store.pending['a']!.data!['scores'], isNotEmpty, reason: '다른 기기로도 간다');

    // 같은 숫자가 클립보드에 남아 있으면 다시 묻지 않고 적기만 권한다
    await tester.tap(find.text('환산주스탯에서 보기'));
    await tester.pumpAndSettle();
    await leaveAndReturn();
    expect(find.text('방금 복사한 점수예요'), findsNothing);
    expect(find.text('본 점수를 적어 둘까요?'), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, '적기'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '37749');
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장'));
    await tester.pumpAndSettle();
    expect(store.characterById('a')!.scores.single.hexa, 37749);
    expect(store.characterById('a')!.scores.single.score, 46293);
    expect(tester.takeException(), isNull);
  });
}
