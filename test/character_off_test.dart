import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/ai/context.dart';
import 'package:game_planner/data/maple_stats.dart';
import 'package:game_planner/data/sync_row.dart';
import 'package:game_planner/maple/chore_rows.dart';
import 'package:game_planner/models/game.dart';
import 'package:game_planner/notify/reminders.dart';
import 'package:game_planner/screens/maple_boss.dart';
import 'package:game_planner/screens/stats_screen.dart';
import 'package:game_planner/ui/maple_kit.dart';

import 'maple_fixture.dart';

void main() {
  setUpAll(loadAppFont);

  test('비활성화: 숙제·보스·통계·파티·알림·비서에서 빠지고, 기록과 메소 목표는 그대로, 다시 켜면 돌아온다', () async {
    final (store, _) = await mapleFixture();
    final g = store.mapleGame(), now = DateTime.now();
    g.goals.add(Goal(id: 'm', title: '아이템', target: 1e12, autoMetric: 'crystal', autoSince: '2000-01-01'));
    store.markDone(g, g.chores.where((c) => c.isBoss && !g.isMonthly(c)).toList());

    ({Object seen, int money}) look() => (
          seen: [
            for (final c in choreCells(g, store.activeCharacters)) (c.charName, c.name),
            BossWeekData(g, store.activeCharacters, now).total(),
            incomeTotals(store, g, now),
            incomeByBoss(store, g, now),
            statsSummary(store, now).crystalThisMonth,
            store.schedulesOn(now).length,
            g.weeklyCrystals(const {}),
          ],
          money: g.goals.last.current.round(),
        );
    final before = look();
    final chores = g.chores.length, marks = store.marks.length;
    expect(before.money, greaterThan(0));

    store.setCharacterOff('c0', true);
    expect({for (final c in choreCells(g, store.activeCharacters)) c.charName}, {'단풍이'});
    expect(BossWeekData(g, store.activeCharacters, now).rows.map((r) => r.$1.name), ['단풍이']);
    expect(incomeByChar(store, g, now).values.expand((m) => m.keys).toSet(), {'단풍이'});
    expect(incomeByBoss(store, g, now).map((b) => b.$1), ['하드 루시드']);
    expect(store.schedulesOn(now), isEmpty, reason: '파티 일정');
    for (final r in planReminders(store, const NotifySettings(), now)) {
      expect('${r.title} ${r.body}', isNot(contains('대적자')));
    }
    expect(plannerContext(store, now) + mapleContext(store, now), isNot(contains('별빛숍')));
    expect((g.chores.length, store.marks.length, g.goals.last.current.round()), (chores, marks, before.money), reason: '지우지 않는다');

    // 비활성화를 모르는 옛 버전이 저장한 행이 와도 꺼진 채로
    final old = store.characterById('c0')!.toJson()..remove('off');
    store.applyRemote([SyncRow(id: 'c0', kind: 'maple', data: old, deleted: false, updatedAt: now.toUtc().add(const Duration(minutes: 1)))]);
    expect(store.characterById('c0')!.isOff, isTrue);

    store.setCharacterOff('c0', false);
    expect(look().seen.toString(), before.seen.toString());

    // 모두 꺼도 숙제가 새지 않는다
    store.setCharacterOff('c0', true);
    store.setCharacterOff('c1', true);
    expect(choreCells(g, store.activeCharacters), isEmpty);
  });

  testWidgets('화면: 스위치로 끄면 칩에 표시되고 숙제·보스에서 사라지며, 우클릭으로 다시 켠다', (t) async {
    final (store, _) = await openMaple(t, size: const Size(390, 4200), seg: '스펙');
    await tapOn(t, find.byType(MapleSwitch).last);
    expect(store.characters.first.isOff, isTrue);
    expect(find.text('비활성화'), findsOneWidget);
    expect(has('별빛숍의 다음 벽'), findsOneWidget, reason: '보던 캐릭터에 머문다');
    await tapSeg(t, '보스');
    expect(find.text('칼로스'), findsNothing);
    expect(find.text('루시드'), findsOneWidget);
    await tapSeg(t, '숙제');
    expect(find.text('별'), findsNothing, reason: '숙제 표의 별빛숍 열');
    await tapSeg(t, '스펙');
    await t.tap(find.text('별빛숍').first, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await settle(t);
    await t.tap(find.text('다시 켜기'));
    await settle(t);
    expect(store.characters.first.isOff, isFalse);
    expect(t.takeException(), isNull);
  });
}
