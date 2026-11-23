import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/models/game.dart';
import 'package:game_planner/models/maple_character.dart';
import 'package:game_planner/models/repeat.dart';
import 'package:game_planner/models/schedule.dart';
import 'package:game_planner/notify/reminders.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('스펙업 체크: 22성 미만·잠재·에디셔널 (스타포스 안 되는 칸 제외)', () {
    final a = specUpAdvice(const [
      GearItem(slot: '무기', name: '아케인 무기', star: 22, grade: '유니크', addGrade: '레전드리'),
      GearItem(slot: '신발', name: '앱솔 신발', star: 17, grade: '유니크', addGrade: '에픽'),
      GearItem(slot: '엠블렘', name: '골드 엠블렘', grade: '레전드리', addGrade: '유니크'),
    ]);
    expect(a.length, 2);
    expect(a[0], contains('신발 17성'));
    expect(a[0], isNot(contains('엠블렘')));
    expect(a[1], contains('무기(유니크)'));
  });

  test('장비 요약·아이템 가격은 저장된다', () {
    final c = MapleCharacter(id: 'c', name: 'n', ocid: 'o', gear: const [GearItem(slot: '모자', name: '앱솔', star: 22)]);
    expect(MapleCharacter.fromJson(c.toJson()).gear.single.star, 22);
    final g = Game(id: 'g', name: 'm', itemPrices: {'미트라': 14000000000});
    expect(Game.fromJson(g.toJson()).itemPrices['미트라'], 14000000000);
  });

  test('파티 일정: 매주 반복, 따로 정한 알림 분 전', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore(await SharedPreferences.getInstance());
    store.schedules.add(Schedule(
      id: 'party-x',
      title: '🛡️ 하드 루시드 파티',
      start: DateTime(2026, 11, 25, 21),
      repeat: const Repeat(RepeatFreq.weekly),
      extra: {'remind': 30},
    ));
    final r = planReminders(store, const NotifySettings(), DateTime(2026, 11, 23, 12), days: 14)
        .where((r) => r.body.contains('파티'))
        .toList();
    expect(r.map((x) => x.when), [DateTime(2026, 11, 25, 20, 30), DateTime(2026, 12, 2, 20, 30)]);
    expect(r.first.title, contains('30분 뒤'));
  });
}
