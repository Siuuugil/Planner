import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/maple/item_maker.dart';
import 'package:game_planner/maple/upgrade_log.dart';
import 'package:game_planner/maple/upgrade_luck.dart';
import 'package:game_planner/models/game.dart';
import 'package:game_planner/models/maple_character.dart';

import 'maple_fixture.dart';

const _eok = 100000000;

void main() {
  group('강화 기대값', () {
    double meso(int level, int from, int to, StarRule rule, {bool? low = false}) =>
        StarPlan(level, to, (_) => rule, low: low).mesoOf(from, to) / _eok;

    test('17 → 22성은 유저들이 계산한 값과 맞는다', () {
      expect(meso(160, 17, 22, StarRule.plain), closeTo(155.9, 0.2));
      expect(meso(160, 17, 22, StarRule.shining), closeTo(93.6, 0.2));
      expect(meso(200, 17, 22, StarRule.plain), closeTo(304.4, 0.3));
      expect(meso(160, 17, 22, StarRule.plain, low: true), closeTo(159.2, 0.3));
      // 터질 때마다 싼 쪽으로 복구하면 (계산기 사이트의 200제 값: 평소 291억, 샤타포스 153억)
      expect(meso(200, 17, 22, StarRule.plain, low: null), closeTo(290.5, 0.3));
      expect(meso(200, 17, 22, StarRule.shining, low: null), closeTo(152.7, 0.3));
      expect(StarPlan(200, 22, (_) => StarRule.plain).lows.indexWhere((x) => x), 16);
      expect(StarPlan(200, 22, (_) => StarRule.plain, spare: 5e9).back(17), 17);
      expect(StarPlan(160, 22, (_) => StarRule.plain, low: false).boomOf(17, 22), closeTo(2.52, 0.01));
    });

    test('등급 올리기: 보장까지 넣은 평균 횟수, 미라클 타임이면 싸진다', () {
      expect(triesToUp(0.014, 107), closeTo(55.63, 0.01));
      expect(triesToUp(0.009804, 152), closeTo(79.18, 0.05));
      expect(triesToUp(0.014, 107, 106), closeTo(1, 0.0001));
      expect(gradeMeso(200, '레어'), 0);
      expect(gradeMeso(200, '유니크') / _eok, closeTo(4.23, 0.02));
      expect(gradeMeso(200, '유니크', miracle: true) / _eok, closeTo(2.60, 0.02));
      expect(gradeMeso(200, '에픽', additional: true) / _eok, closeTo(3.58, 0.02));
    });
  });

  group('강화 손익', () {
    final month = DateTime(2026, 12);
    var n = 0;
    UpgradeLog star(int from, int to, {bool boom = false, String item = '팬츠'}) => UpgradeLog(
        id: 's${++n}', at: DateTime(2026, 12, 3, 0, n), char: '별빛숍', item: item, kind: UpgradeKind.star, from: from, to: to, boom: boom);
    UpgradeLog pot(String from, String to, {bool cube = false, bool miracle = false}) => UpgradeLog(
        id: 'p${++n}', at: DateTime(2026, 12, 4, 0, n), char: '별빛숍', item: '장갑', kind: UpgradeKind.potential, fromGrade: from, toGrade: to, cube: cube, miracle: miracle);
    UpgradeLuck luck(List<UpgradeLog> l, {int rebuy = 0}) => UpgradeLuck(l, month, levelOf: (_) => 200, rebuyOf: (_) => rebuy);

    test('한 번에 붙으면 이득, 오래 걸리면 손해. 같은 기록은 늘 같은 순위', () {
      final good = luck([star(17, 18), star(18, 19)]), bad = luck([for (var i = 0; i < 30; i++) star(17, 17), star(17, 18)]);
      expect(good.net, greaterThan(0));
      expect(bad.net, lessThan(0));
      expect(good.top.$1, lessThan(bad.top.$1!));
      expect(luck([star(17, 18), star(18, 19)]).top, good.top);
      expect(good.items.single.change, '17 → 19성');
    });

    test('터진 뒤 같은 별로 돌아오면 복구 메소를, 적으면 다시 산 값을 넣는다', () {
      final logs = [star(20, 12, boom: true), star(20, 21)];
      final a = luck(logs).items.single, b = luck(logs, rebuy: 5 * _eok).items.single;
      expect(a.recovered, starRecover(200, 20));
      expect(a.spent, starCost(200, 20) * 2 + a.recovered);
      expect(b.spent - a.spent, 5 * _eok);
      expect(b.expected, greaterThan(a.expected));
      expect(a.byStar, [(20, 2, 1)]);
    });

    test('터진 채로 두면 잃은 별을 되돌릴 값까지 손해다', () {
      final i = luck([star(22, 12, boom: true)]).items.single;
      expect(i.spent, starCost(200, 22));
      expect(i.lost, closeTo(starRecover(200, 22), 1));
      expect(i.net, closeTo(-(i.spent + i.lost), 1));
      expect(luck([star(22, 12, boom: true)]).net, closeTo(i.net, 1));
      // 12성부터 다시 올리는 중이어도 처음 별에 못 돌아왔으면 손해
      final again = luck([star(18, 12, boom: true), star(12, 13)]).items.single;
      expect(again.lost, greaterThan(0));
      expect(again.spares, 1);
      // 되돌린 뒤에는 쓴 메소로 옮겨 간다
      final back = luck([star(22, 12, boom: true), star(22, 22)]).items.single;
      expect(back.lost, closeTo(0, 1));
      expect((back.recovered, back.spares), (starRecover(200, 22), 4));
    });

    test('아스트라 보조무기는 복구할 때 메소를 더 낸다', () {
      final i = luck([star(21, 12, boom: true, item: '아스트라 매직 마커'), star(21, 22, item: '아스트라 매직 마커')]).items.single;
      expect(i.recovered, starRecover(200, 21) + 2000000000);
      expect(i.spares, 1);
    });

    test('레전드리에서 돌린 것과 큐브는 운에서 뺀다', () {
      final l = luck([pot('유니크', '레전드리'), pot('레전드리', '레전드리'), pot('유니크', '유니크', cube: true)]);
      expect(l.items.single.counted, 1);
      expect(l.items.single.net, greaterThan(0));
      expect(l.rollingMeso, resetCost(200, '레전드리'));
      expect(l.skipped.single.tries, 1);
    });

    test('기록이 없거나 레벨을 모르면 세지 않는다', () {
      expect(luck([]).top.$1, isNull);
      final l = UpgradeLuck([star(17, 18)], month, levelOf: (_) => 0);
      expect(l.items, isEmpty);
      expect(l.skipped, hasLength(1));
    });

    test('넥슨 기록에서 샤타포스와 미라클 타임을 읽고 저장했다 되살린다', () {
      final s = UpgradeLog.starforce({
        'id': 'a', 'date_create': '2026-12-16T21:03+09:00', 'character_name': '별빛숍', 'target_item': '팬츠', //
        'before_starforce_count': 18, 'after_starforce_count': 19, 'item_upgrade_result': '성공',
        'starforce_event_list': [
          {'cost_discount_rate': '30', 'destroy_decrease_rate': '30', 'recovery_cost_discount_rate': '20', 'starforce_event_range': ''},
        ],
      })!;
      final back = UpgradeLog.fromJson(s.toJson());
      expect(StarRule.of(back), StarRule.shining);
      UpgradeLog p(String flag) => UpgradeLog.fromJson(UpgradeLog.potential({
            'id': 'b', 'date_create': '2026-12-16T21:03+09:00', 'character_name': '별빛숍', 'target_item': '장갑', //
            'potential_type': '잠재능력 재설정', 'miracle_time_flag': flag,
          })!.toJson());
      expect(p('이벤트 적용되지 않음').miracle, isFalse);
      expect(p('이벤트 적용').miracle, isTrue);
    });
  });

  group('아이템 메이커', () {
    final c = MapleCharacter(id: 'c0', name: '별빛숍', ocid: 'o0', world: '스카니아', job: '비숍', level: 284);
    MySpec spec({Map<String, dynamic>? sets}) =>
        MySpec.of(c, {'item_equipment': wornItems}, {'final_stat': wornStat}, sets)!;
    MadeItem ring(String name) => MadeItem(id: 'x', charId: 'c0', slot: '반지1', name: name);

    test('옵션 글 읽기', () {
      final b = Bonus()..text('캐릭터 기준 9레벨 당 INT +2', 284);
      expect(b['INT'], 62);
      b.text('올스탯  +10, 공격력  +10, 마력  +10, 보스 몬스터 데미지  +10%, 몬스터 방어율 무시  +20%', 284);
      expect((b['INT'], b['마력'], b['보공'], b.pass), (72, 10, 10, 0.8));
      b.text('HP 회복 아이템 및 회복 스킬 효율 +30%', 284);
      expect(b.v.keys, isNot(contains('HP')));
    });

    test('별이 주는 능력치는 실제 장비와 같다', () {
      const base = {'INT': 7.0, 'LUK': 7.0, '마력': 5.0};
      expect(starOptions(200, '귀고리', 18, base, const {}), {'INT': 85.0, 'LUK': 85.0, '공격력': 39.0, '마력': 39.0});
      expect(starOptions(160, '모자', 22, const {'INT': 45.0}, const {})['INT'], 131);
      expect(starLimit(250, '엠블렘'), 0);
    });

    test('낀 장비 그대로면 전투력이 그대로다', () {
      final s = spec(), same = MadeItem.fromWorn('x', 'c0', wornItems[1]);
      same.star = 0;
      final r = s.swap([same]);
      expect(r.power, closeTo(1, 1e-9));
      expect(r.damage, closeTo(1, 1e-9));
      expect(r.sets, isEmpty);
    });

    test('세트가 빠지면 약해지고, 전투력에는 방무가 안 들어간다', () {
      final r = spec().swap([ring('아무 반지')]);
      expect(r.sets.single.name, '여명의 보스 세트');
      expect((r.sets.single.from, r.sets.single.to), (2, 1));
      expect(r.sets.single.text('마력'), '올스탯 −10 · 마력 −10 · 보공 −10%');
      expect(r.power, lessThan(1));
      final pass = ring('방무 반지')..lines[0] = '몬스터 방어율 무시 +40%';
      final p = spec().swap([pass]);
      expect(p.power, closeTo(r.power, 1e-9));
      expect(p.damage, greaterThan(r.damage));
    });

    test('칼로스 이지·노멀은 페이즈마다 방어율이 다르다', () {
      expect(bossDefense('노멀 감시자 칼로스'), [330, 380]);
      expect(bossDefense('카오스 감시자 칼로스'), [380]);
      final pass = ring('방무 반지')..lines[0] = '몬스터 방어율 무시 +40%';
      double at(List<int> d) => spec().swap([pass], defense: d).damage;
      expect(at([330, 380]), inExclusiveRange(at([330]), at([380])));
    });

    test('세트 개수는 넥슨이 준 값에 맞춘다. 제네시스 무기는 하나 더 세어 준다', () {
      final s = spec(sets: {
        'set_effect': [
          {'set_name': '여명의 보스 세트', 'total_set_count': 3},
        ],
      });
      expect(s.swap([ring('아무 반지')]).sets.single.from, 3);
      expect(countSets(['에테르넬 메이지햇', '제네시스 스태프'])['에테르넬 세트'], 2);
      expect(countSets(['앱솔랩스 메이지케이프', '앱솔랩스 메이지슈즈', '제네시스 스태프'])['앱솔랩스 세트'], 2);
    });

    test('여러 개를 한꺼번에 끼면 하나씩 더한 것과 다르게 다시 센다', () {
      final a = ring('아무 반지')..lines[0] = '마력 +12%';
      final b = MadeItem(id: 'y', charId: 'c0', slot: '귀고리', name: '아무 귀고리')..lines[0] = 'INT +12%';
      final both = spec().swap([a, b]);
      expect(both.sets.single.to, 0, reason: '여명 둘이 다 빠진다');
      expect(both.power, isNot(closeTo(spec().swap([a]).power + spec().swap([b]).power - 1, 1e-6)));
    });

    test('못 세는 직업과 빈 응답은 null', () {
      final xenon = MapleCharacter(id: 'c9', name: '가', ocid: 'o', world: '스카니아', job: '제논', level: 284);
      expect(MySpec.of(xenon, {'item_equipment': wornItems}, {'final_stat': wornStat}, null), isNull);
      expect(MySpec.of(c, null, null, null), isNull);
    });

    test('등록한 아이템은 게임 행에 그대로 저장된다', () {
      final i = MadeItem.fromWorn('x', 'c0', wornItems[0])..price = 4500000000;
      final g = Game(id: 'g', name: '메이플스토리')..wishes['x'] = i.toJson();
      final back = MadeItem.fromJson('x', Game.fromJson(g.toJson()).wishes['x']!);
      expect((back.name, back.star, back.price, back.grade), ('에스텔라 이어링', 17, 4500000000, '유니크'));
      expect(back.lines, ['INT +9%', 'INT +6%', '']);
      expect(back.base, i.base);
    });
  });
}
