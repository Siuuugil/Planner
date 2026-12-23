import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/data/store_scope.dart';
import 'package:game_planner/data/sync_row.dart';
import 'package:game_planner/screens/ai_screen.dart';
import 'package:game_planner/ui/kit.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ko_KR'));

  testWidgets('비서 "마을" 칸: 주민 고르기·묻기·답 보기 (폰 폭에서 넘치지 않음)', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    final now = DateTime.now().toUtc();
    store.applyRemote([
      SyncRow(id: 'ask:directory:home', kind: 'ask', deleted: false, updatedAt: now, data: {
        'status': 'directory',
        'residents': [
          {'id': 'ari', 'name': '아리', 'role': '교황', 'village': 'home', 'leader': true},
          {'id': 'dodam', 'name': '도담', 'role': '사서', 'village': 'home'},
        ],
      }),
      SyncRow(id: 'q1', kind: 'ask', deleted: false, updatedAt: now, data: {
        'to': 'dodam', 'text': '이번 주 읽을 것?', 'source': 'planner', 'at': now.toIso8601String(),
        'status': 'answered', 'answer': '**성서고** 새 문서 세 개요',
      }),
    ]);

    await tester.pumpWidget(StoreScope(
      store: store,
      child: MaterialApp(theme: appTheme(), home: const AiScreen(initialTab: 4)),
    ));
    await tester.pump();
    expect(find.text('마을'), findsOneWidget);
    expect(find.text('교황 (마을 대리인)'), findsOneWidget);
    expect(find.text('도담 · 사서'), findsOneWidget);
    expect(find.text('성서고 새 문서 세 개요'), findsOneWidget);
    expect(find.text('답함'), findsOneWidget);

    await tester.tap(find.text('도담 · 사서'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '서고 점검 해 줘');
    await tester.tap(find.byTooltip('보내기'));
    await tester.pump();
    final sent = store.pending.values.single;
    expect((sent.kind, sent.data!['to'], sent.data!['toName'], sent.data!['text']), ('ask', 'dodam', '도담', '서고 점검 해 줘'));
    expect(find.text('올리는 중'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
