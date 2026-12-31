import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/maple/maple_service.dart';
import 'package:game_planner/models/maple_character.dart';
import 'package:game_planner/screens/crystal_screen.dart';
import 'package:game_planner/ui/maple_kit.dart';
import 'package:game_planner/widgets/quest_board.dart';

import 'maple_fixture.dart';

/// 메이플 화면의 단추·창·접기·이동을 하나씩 눌러 본다 (시안과 같은 순서)
Finder label(String start) => find.bySemanticsLabel(RegExp('^${RegExp.escape(start)}'));
Finder sw(String name) => find.byWidgetPredicate((w) => w is MapleSwitch && w.label == name);
bool done(AppStore s, String id) {
  final g = s.mapleGame();
  return g.isChoreDone(g.chores.firstWhere((c) => c.id == id), DateTime.now());
}

void main() {
  setUpAll(loadAppFont);
  group('숙제', () {
    testWidgets('한 칸짜리는 누르면 바로 체크, 되돌리기로 풀린다', (t) async {
      final (s, _) = await openMaple(t);
      await tapOn(t, label('별빛숍 몬스터파크').first);
      expect(done(s, '별빛숍-몬스터파크'), isTrue);
      expect(tx('별빛숍 몬스터파크'), findsOneWidget, reason: '아래 알림');
      await tapOn(t, tx('되돌리기'));
      expect(done(s, '별빛숍-몬스터파크'), isFalse);
      await tapOn(t, label('별빛숍 몬스터파크').first);
      await tapOn(t, label('별빛숍 몬스터파크').first);
      expect(done(s, '별빛숍-몬스터파크'), isFalse, reason: '다시 누르면 풀림');
    });

    testWidgets('묶음은 창이 열리고, 하나씩 또는 전부 끝낸다', (t) async {
      final (s, _) = await openMaple(t);
      await tapOn(t, label('별빛숍 그란디스 심볼'));
      expect(tx('별빛숍 · 2개 중 0개 했어요'), findsOneWidget);
      await tapOn(t, find.descendant(of: find.byType(BottomSheet), matching: find.byType(MapleCheck)).first);
      expect(tx('별빛숍 · 2개 중 1개 했어요'), findsOneWidget);
      await tapOn(t, tx('전부 끝냄'));
      expect(tx('전부 끝냄'), findsNothing, reason: '창이 닫힘');
      expect(done(s, '별빛숍-세르니움 심볼') && done(s, '별빛숍-아르크스 심볼'), isTrue);
      await tapOn(t, tx('되돌리기'));
      expect([done(s, '별빛숍-세르니움 심볼'), done(s, '별빛숍-아르크스 심볼')].where((x) => x).length, 1);
    });

    testWidgets('틈나면 접기, 새로 들어온 것 고르기, 다시 정하기', (t) async {
      final (s, _) = await openMaple(t);
      expect(tx('유니온 드래곤'), findsNothing);
      await tapOn(t, has('틈나면 할 것'));
      expect(tx('유니온 드래곤'), findsOneWidget);
      await tapOn(t, tx('틈나면 할 것 접기'));
      expect(tx('유니온 드래곤'), findsNothing);

      expect(tx('처음 보는 주간 의뢰'), findsOneWidget);
      final card = find.ancestor(of: tx('처음 보는 주간 의뢰'), matching: find.byType(Column)).first;
      await tapOn(t, find.descendant(of: card, matching: tx('꼭')).first);
      expect(s.mapleGame().choreTiers['c:w:처음보는주간의뢰'], 0);
      expect(label('별빛숍 처음 보는 주간 의뢰'), findsOneWidget, reason: '표에 들어감');
      await tapOn(t, tx('되돌리기'));
      expect(label('별빛숍 처음 보는 주간 의뢰'), findsNothing);

      await tapOn(t, has('다시 정하기'));
      expect(tx('가져올 숙제 정하기'), findsOneWidget);
      expect(tx('꼭 하는 것'), findsOneWidget);
      await tapOn(t, find.byTooltip('뒤로').last);
      expect(tx('가져올 숙제 정하기'), findsNothing);
    });

    testWidgets('오늘 끝나는 이벤트: 챙기는 것만, 체크하고 일정으로 간다', (t) async {
      await openMaple(t);
      expect(tx('오늘 끝나는 이벤트'), findsOneWidget);
      expect(tx('눈사람 만들기'), findsOneWidget);
      await tapOn(t, tx('일정에서 보기'));
      expect(has('끝나는 날로'), findsOneWidget);
    });

    testWidgets('오래된 자료면 알리고, 다시 받기로 새 자료가 된다', (t) async {
      final calls = <String>[];
      await openMaple(t, stale: true, calls: calls);
      // 화면을 켜면 스스로 다시 받는다
      expect(calls.where((c) => c.contains('scheduler')), isNotEmpty);
      expect(tx('다시 받기'), findsNothing);
    });

    testWidgets('넥슨이 답을 안 하면 받은 때와 다시 받기가 남는다', (t) async {
      await openMaple(t, stale: true);
      expect(tx('다시 받기'), findsOneWidget);
      expect(tx('이틀 전 자료'), findsOneWidget);
    });
  });

  group('보스', () {
    testWidgets('이번 주: 누르면 잡음, 금액이 바뀌고 되돌려진다. 월간도 따로', (t) async {
      final (s, _) = await openMaple(t, seg: '보스');
      expect(tx('3마리'), findsNothing);
      expect(has('3마리'), findsOneWidget);
      await tapOn(t, label('노멀 감시자 칼로스'));
      expect(done(s, 'b1'), isTrue);
      expect(has('2마리'), findsWidgets);
      final m = s.marks.values.firstWhere((m) => m.choreId == 'b1');
      expect((m.boss, m.power), ('노멀 감시자 칼로스', 182000000), reason: '그때 전투력이 같이 남는다');
      await tapOn(t, tx('되돌리기'));
      expect(done(s, 'b1'), isFalse);
      expect(label('노멀 최초의 대적자 안 잡음, 파티 23:50'), findsOneWidget);
      await tapOn(t, find.byWidgetPredicate((w) => w is MapleCheck && w.label == '하드 검은 마법사 완료'));
      expect(done(s, 'bm'), isTrue);
    });

    testWidgets('어디까지 잡나: 캐릭터를 바꾸고, 근거를 보고, 다음 벽으로 정한다', (t) async {
      final (s, _) = await openMaple(t, seg: '보스');
      await tapSeg(t, '어디까지 잡나');
      expect(tx('지금 별빛숍'), findsOneWidget);
      expect(tx('컷 1.5억 · 3번 잡음'), findsOneWidget);
      await tapOn(t, tx('단풍이'));
      expect(tx('지금 단풍이'), findsOneWidget);
      expect(tx('힐데'), findsNothing, reason: '시즌 보스는 챌린저스에서만');
      await tapOn(t, tx('별빛숍'));
      expect(tx('힐데'), findsWidgets);
      await tapOn(t, tx('찬란한 흉성'));
      for (final x in ['유저 글의 전투력 컷', '유저 글의 환산 컷', '내 연무장 딜로 계산', '내가 잡은 기록']) {
        expect(tx(x), findsOneWidget);
      }
      expect(tx('기록 없음'), findsOneWidget, reason: '연무장 기록이 없으면 지어내지 않는다');
      await tapOn(t, tx('이 보스를 다음 벽으로'));
      expect(s.mapleGame().walls['c0'], '노멀 찬란한 흉성');
      expect(tx('별빛숍의 다음 벽'), findsOneWidget, reason: '스펙 칸으로 넘어감');
      expect(tx('노멀 찬란한 흉성'), findsOneWidget);
    });

    testWidgets('창은 바깥을 누르거나 Esc로 닫힌다. 이미 넘은 보스는 벽 단추가 없다', (t) async {
      await openMaple(t, seg: '보스');
      await tapSeg(t, '어디까지 잡나');
      await tapOn(t, tx('벨로나'));
      expect(tx('내가 잡은 기록'), findsOneWidget);
      expect(tx('이 보스를 다음 벽으로'), findsNothing);
      await t.tapAt(const Offset(20, 20));
      await settle(t);
      expect(tx('내가 잡은 기록'), findsNothing);
      await tapOn(t, tx('벨로나'));
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(t);
      expect(tx('내가 잡은 기록'), findsNothing);
    });
  });

  group('스펙', () {
    testWidgets('다음 벽을 넷 가운데 바꾼다. 환산 벽은 적은 값과 날짜로', (t) async {
      final (s, _) = await openMaple(t, seg: '스펙');
      expect(tx('익스트림 스우'), findsWidgets);
      expect(tx('2.4억까지 +32%'), findsOneWidget);
      await tapOn(t, tx('환산 9만'));
      expect(s.mapleGame().walls['c0'], 's:90000');
      expect(tx('별빛숍의 목표'), findsOneWidget);
      expect(tx('5만 2,000'), findsOneWidget);
      await tapOn(t, tx('노멀 흉성'));
      expect(tx('2.7억까지 +49%'), findsOneWidget);
    });

    testWidgets('뭘 올릴까: 담으면 합계와 예상이 바뀌고 메소 목표에 들어간다', (t) async {
      final (s, _) = await openMaple(t, seg: '스펙');
      expect(tx('제네시스 스태프'), findsOneWidget);
      expect(tx('메소 안 들어요'), findsOneWidget, reason: '해방은 메소가 안 든다');
      expect(tx('담은 0개'), findsOneWidget);
      final mitra = find.ancestor(of: tx('미트라의 분노'), matching: find.byType(Column)).at(1);
      await tapOn(t, find.descendant(of: mitra, matching: tx('담기')));
      expect(tx('담은 1개'), findsOneWidget);
      expect(tx('29억'), findsOneWidget);
      expect(has('담은 것까지 하면'), findsOneWidget);
      final goal = s.mapleGame().goals.single;
      expect((goal.title, goal.target, goal.autoMetric), ('미트라의 분노', 2900000000.0, 'crystal'));
      await tapOn(t, tx('담음'));
      expect(s.mapleGame().goals, isEmpty);
      expect(has('담은 것까지 하면'), findsNothing);
    });

    testWidgets('시세 적기: 숫자가 아니면 안 적고, 적으면 오늘 날짜가 남는다', (t) async {
      final (s, _) = await openMaple(t, seg: '스펙');
      await tapOn(t, tx('시세 적기'));
      expect(tx('핑크빈지지에서 보기'), findsOneWidget);
      await tapOn(t, tx('이 가격으로 적기'));
      expect(has('억 단위 숫자로'), findsOneWidget);
      await t.enterText(find.byType(TextField).last, '12.5');
      await tapOn(t, tx('이 가격으로 적기'));
      expect(tx('핑크빈지지에서 보기'), findsNothing);
      expect(tx('오늘 날짜로 적었어요'), findsOneWidget);
      expect(s.mapleGame().itemPrices['에테르넬 메이지햇 22성'], 1250000000);
      expect(s.mapleGame().itemPriceDates['에테르넬 메이지햇 22성'], MapleService.kstDate(DateTime.now()));
      expect(has('오늘 적음'), findsOneWidget);
    });

    testWidgets('시세: 사이트에서 복사해 돌아오면 물어보고 채운다', (t) async {
      String? url;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async => c.method == 'Clipboard.getData' ? {'text': '29억 5,000만'} : null);
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (c) async {
        url = (c.arguments as Map?)?['url'] as String?;
        return true;
      });
      addTearDown(() {
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, null);
      });
      final (s, _) = await openMaple(t, seg: '스펙');
      await tapOn(t, tx('시세 적기'));
      await tapOn(t, tx('핑크빈지지에서 보기'));
      expect(url, startsWith('https://pinkbean.gg/'));
      for (final x in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(x);
      }
      await settle(t);
      expect(has('29.5억 맞아요?'), findsOneWidget);
      expect(s.mapleGame().itemPrices.containsKey('에테르넬 메이지햇 22성'), isFalse, reason: '물어보기만 하고 아직 안 적는다');
      await tapOn(t, tx('이 가격으로 적기'));
      expect(s.mapleGame().itemPrices['에테르넬 메이지햇 22성'], 2950000000);
    });

    testWidgets('분포와 장비창, 표본이 모자란 캐릭터의 빈 화면', (t) async {
      await openMaple(t, seg: '스펙', size: const Size(390, 3600));
      expect(tx('비슷한 비숍 400명'), findsOneWidget);
      expect(tx('나'), findsWidgets);
      expect(tx('목표 구간'), findsOneWidget);
      expect(tx('점이 찍힌 칸에 제안이 있어요'), findsOneWidget);
      expect(label('모자 에테르넬 메이지햇 18성'), findsOneWidget);
      await tapOn(t, tx('단풍이'));
      expect(has('지금 87명'), findsOneWidget);
      expect(tx('비슷한 비숍 400명'), findsNothing);
      expect(tx('장비 불러오기'), findsOneWidget);
    });

    testWidgets('왜 올랐나 → 강화 장부 → 통계', (t) async {
      await openMaple(t, seg: '스펙', size: const Size(390, 3600));
      expect(tx('하의 21성 → 22성'), findsOneWidget);
      expect(has('스타포스 9번'), findsOneWidget);
      await tapOn(t, tx('강화 기록 전부 보기'));
      expect(tx('강화 장부'), findsOneWidget);
      expect(has('9번'), findsWidgets);
      expect(has('메소는 앱이 어림한 값'), findsOneWidget);
      expect(has('상위 '), findsOneWidget);
      expect(tx('번 메소와 쓴 메소'), findsOneWidget);
      await tapOn(t, tx('주간 수익, 보스별 통계 보기'));
      expect(find.byType(CrystalScreen), findsNothing);
      expect(tx('강화 장부'), findsNothing, reason: '통계 화면이 위에 열림');
    });

    for (final size in const [Size(384, 5200), Size(1280, 3600)]) {
      testWidgets('강화 장부에서 장비를 누르면 별마다 몇 번인지 보인다 ${size.width.round()}', (t) async {
        await openMaple(t, size: size);
        await tapOn(t, find.byTooltip('강화 장부와 통계'));
        await tapOn(t, tx('에테르넬 메이지팬츠').first);
        expect(tx('별마다 몇 번'), findsOneWidget);
        expect(tx('21 → 22성'), findsWidgets);
        expect(has('번째로 싸게 간 정도'), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('아이템 메이커: 별을 올리고 등록하면 살 아이템과 메소 목표에 들어간다 ${size.width.round()}', (t) async {
        final (store, _) = await openMaple(t, seg: '스펙', worn: true, size: size);
        await tapOn(t, tx('아이템 메이커'));
        expect(tx('최종뎀 약 +0.00%'), findsOneWidget, reason: '낀 것 그대로면 달라지는 것이 없다');
        for (var k = 0; k < 3; k++) {
          await tapOn(t, find.bySemanticsLabel('별 하나 더하기').first);
        }
        expect(tx('20성'), findsOneWidget);
        expect(tx('최종뎀 약 +0.00%'), findsNothing);
        await tapOn(t, tx('샤타포스'));
        expect(has('파괴는 평균'), findsOneWidget);
        await t.enterText(find.widgetWithText(TextField, '예: 45'), '45');
        await settle(t);
        expect(has('적은 가격 45억보다'), findsOneWidget);
        await tapOn(t, tx('살 아이템으로 등록'));
        final g = store.mapleGame();
        expect(g.wishes.values.single['name'], '에스텔라 이어링');
        expect(g.goals.singleWhere((x) => x.id.startsWith('wish-')).target, 4500000000);
        await tapOn(t, tx('살 아이템 보기'));
        expect(tx('고른 1개를 다 끼면'), findsOneWidget);
        expect(has('까지 컷을 넘어요'), findsOneWidget);
        await tapOn(t, find.bySemanticsLabel('에스텔라 이어링 20성 고르기').first);
        expect(tx('살 것을 골라 주세요'), findsOneWidget);
        await tapOn(t, tx('에스텔라 이어링 20성'));
        await tapOn(t, tx('살 아이템에서 지우기'));
        expect(tx('아직 살 아이템이 없어요'), findsOneWidget);
        expect(g.goals.any((x) => x.id.startsWith('wish-')), isFalse);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('위 단추로 어느 칸에서든 강화 장부가 열리고 뒤로 돌아온다', (t) async {
      await openMaple(t);
      await tapOn(t, find.byTooltip('강화 장부와 통계'));
      expect(tx('강화 장부'), findsOneWidget);
      await tapOn(t, find.byTooltip('뒤로').last);
      expect(has('오늘 밤'), findsWidgets);
    });
  });

  group('일정', () {
    testWidgets('챙기기, 그 밖에 펼치기, 캘린더 스위치', (t) async {
      final (s, m) = await openMaple(t, seg: '일정');
      expect(tx('이벤트 7개, 끝나는 날로'), findsOneWidget);
      expect(tx('챙기는 것 2개'), findsOneWidget);
      expect(tx('뷰티 익스프레스'), findsNothing, reason: '사는 것은 접어 둔다');
      await tapOn(t, tx('그 밖에 3개'));
      expect(tx('뷰티 익스프레스'), findsOneWidget);
      expect(tx('겨울 버닝'), findsOneWidget);
      await tapOn(t, tx('접기'));
      expect(tx('뷰티 익스프레스'), findsNothing);
      final row = find.ancestor(of: tx('길드 대회'), matching: find.byType(Row)).first;
      await tapOn(t, find.descendant(of: row, matching: tx('챙기기')));
      expect(s.mapleGame().stars['6']?.title, '길드 대회');
      expect(tx('챙기는 것 3개'), findsOneWidget);
      await tapOn(t, find.descendant(of: row, matching: tx('챙기는 중')));
      expect(s.mapleGame().stars.containsKey('6'), isFalse);

      expect((m.calendarParty, m.calendarEnds, m.autoEventSchedules), (true, true, true));
      for (final x in ['파티 시간', '챙기는 이벤트가 끝나는 날', '썬데이 메이플']) {
        await tapOn(t, sw(x));
      }
      expect((m.calendarParty, m.calendarEnds, m.autoEventSchedules), (false, false, false));
      expect(m.calendarMode, CalendarMaple.mine);
      await tapOn(t, sw('나머지 이벤트'));
      expect(m.calendarMode, CalendarMaple.all);
    });

    testWidgets('파티 시간: 목록과 추가', (t) async {
      await openMaple(t, seg: '일정');
      expect(has('23:50 · 별빛숍 · 2인 파티'), findsOneWidget);
      await tapOn(t, tx('+ 추가'));
      expect(tx('어느 보스 파티예요?'), findsOneWidget);
      expect(tx('노멀 감시자 칼로스'), findsOneWidget);
      expect(find.descendant(of: find.byType(BottomSheet), matching: tx('노멀 최초의 대적자')), findsNothing, reason: '이미 정한 보스는 뺀다');
      await tapOn(t, tx('노멀 감시자 칼로스'));
      expect(tx('어느 보스 파티예요?'), findsNothing);
      expect(find.byType(Dialog), findsOneWidget, reason: '지금 있는 요일·시간 창');
    });
  });

  group('이어지는 화면', () {
    testWidgets('오늘: 메이플 판을 누르면 메이플로, 캘린더에서 보기', (t) async {
      await openMaple(t);
      await tapOn(t, tx('오늘').last);
      expect(find.byType(QuestBoard), findsOneWidget);
      expect(has('보스 3마리'), findsOneWidget);
      expect(tx('노멀 대적자 파티'), findsWidgets);
      await tapOn(t, find.byType(QuestBoard));
      expect(label('별빛숍 몬스터파크'), findsOneWidget);
      await tapOn(t, tx('오늘').last);
      await tapOn(t, tx('캘린더에서 보기'));
      expect(tx('챙기는 것만'), findsOneWidget);
    });

    testWidgets('캘린더: 챙기는 것만 · 전부 · 숨김', (t) async {
      await openMaple(t, size: const Size(390, 1600));
      await tapOn(t, tx('캘린더').last);
      expect(tx('노멀 대적자 파티'), findsOneWidget);
      expect(tx('메이플 이벤트 1개가 끝나요'), findsOneWidget);
      await tapSeg(t, '메이플 숨김');
      expect(tx('노멀 대적자 파티'), findsNothing);
      expect(tx('메이플 이벤트 1개가 끝나요'), findsNothing);
      await tapSeg(t, '메이플 전부');
      expect(tx('노멀 대적자 파티'), findsOneWidget);
    });

    testWidgets('PC: 두 칸으로 나란히, 정하기와 장부는 왼쪽에 펼쳐진다', (t) async {
      await openMaple(t, size: const Size(1280, 1600));
      expect(tx('별빛숍의 다음 벽'), findsOneWidget, reason: '숙제 옆에 다음 벽');
      expect(tx('파티 시간'), findsOneWidget);
      await tapSeg(t, '보스');
      expect(tx('지금 별빛숍'), findsOneWidget, reason: '이번 주와 어디까지 잡나를 같이');
      expect(tx('어디까지 잡나'), findsNothing);
      await tapOn(t, find.byTooltip('강화 장부와 통계'));
      expect(tx('메이플로'), findsOneWidget);
      expect(tx('왜 올랐나'), findsOneWidget);
      await tapOn(t, tx('메이플로'));
      await tapSeg(t, '숙제');
      await tapOn(t, has('다시 정하기'));
      expect(tx('꼭 하는 것'), findsOneWidget);
      expect(label('별빛숍 몬스터파크'), findsWidgets, reason: '오른쪽에 표가 같이 보인다');
      await tapOn(t, tx('메이플로'));
      expect(tx('꼭 하는 것'), findsNothing);
    });

    testWidgets('캐릭터가 없으면 세 장의 안내, 손으로도 시작한다', (t) async {
      await openMaple(t, edit: (s) {
        s.characters.clear();
        s.games.clear();
        s.commit();
      });
      for (final x in ['캐릭터부터 고를게요', '숙제는 앱이 먼저 골라요', '잡고 싶은 보스 하나만', '캐릭터 고르기']) {
        expect(tx(x), findsOneWidget);
      }
      await tapOn(t, tx('손으로 시작하기'));
      expect(tx('캐릭터부터 고를게요'), findsNothing);
    });
  });

  testWidgets('좁은 폰, 큰 글자, 넓은 화면, 캐릭터 여덟 명에서 넘치지 않는다', (t) async {
    for (final (size, scale) in [(const Size(320, 700), 1.0), (const Size(360, 800), 1.3), (const Size(320, 700), 1.6), (const Size(700, 1000), 1.0), (const Size(1000, 900), 1.0), (const Size(1600, 1000), 1.0)]) {
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await openMaple(t, size: size, edit: (s) {
        for (var i = 2; i < 8; i++) {
          s.characters.add(MapleCharacter(id: 'c$i', name: '이름이긴캐릭터$i', ocid: '', world: '스카니아', job: '비숍', level: 270, combatPower: 50000000));
        }
        s.commit();
      });
      for (final x in ['숙제', '보스', '스펙', '일정']) {
        await tapSeg(t, x);
        expect(t.takeException(), isNull, reason: '$size $scale $x');
        await t.drag(find.byType(Scrollable).first, const Offset(0, -1500), warnIfMissed: false);
        await settle(t);
        expect(t.takeException(), isNull, reason: '$size $scale $x 아래');
      }
      await t.pumpWidget(const SizedBox());
    }
  });
}
