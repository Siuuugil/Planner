import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/data/app_store.dart';
import 'package:game_planner/main.dart';
import 'package:game_planner/maple/maple_extra.dart';
import 'package:game_planner/maple/maple_service.dart';
import 'package:game_planner/maple/spec_up.dart';
import 'package:game_planner/maple/upgrade_log.dart';
import 'package:game_planner/models/game.dart';
import 'package:game_planner/models/maple_character.dart';
import 'package:game_planner/models/repeat.dart';
import 'package:game_planner/models/schedule.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 메이플 화면 테스트에 쓰는 **지어낸** 자료 (시안의 예시 캐릭터). 날짜는 모두 테스트하는 날 기준이다.
String day(int ago) {
  final n = DateTime.now();
  return DateFormat('yyyy-MM-dd').format(DateTime(n.year, n.month, n.day - ago));
}

DateTime at(int days, [int h = 23, int m = 59]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + days, h, m);
}

const _gear = [
  ('모자', '에테르넬 메이지햇', '유니크', 18), //
  ('무기', '봉인된 제네시스 스태프', '레전드리', 22),
  ('엠블렘', '골드 메이플리프 엠블렘', '레전드리', 0),
  ('하의', '에테르넬 메이지팬츠', '유니크', 22),
];

/// 넥슨 장비창·스탯 응답 모양 (메이커용)
Map<String, dynamic> wornItem(String slot, String name, int level, int star, Map<String, Object> base,
        {Map<String, Object> total = const {}, List<String> potential = const [], String? grade}) =>
    {
      'item_equipment_slot': slot,
      'item_name': name,
      'item_icon': '',
      'starforce': '$star',
      'item_base_option': {...base, 'base_equipment_level': level},
      'item_total_option': total.isEmpty ? base : total,
      'potential_option_grade': grade,
      for (final (i, l) in potential.indexed) 'potential_option_${i + 1}': l,
    };

final wornItems = [
  wornItem('귀고리', '에스텔라 이어링', 160, 17, {'int': '7', 'luk': '7', 'magic_power': '2'},
      total: {'int': '73', 'luk': '73', 'magic_power': '23', 'attack_power': '21'}, potential: ['INT +9%', 'INT +6%'], grade: '유니크'),
  wornItem('반지1', '여명의 가디언 엔젤 링', 160, 17, {'int': '5', 'luk': '5', 'magic_power': '2'}),
  wornItem('펜던트', '도미네이터 펜던트', 140, 17, {'int': '20', 'luk': '20', 'magic_power': '3'}),
];
final wornStat = [
  for (final (k, v) in [
    ('INT', '60000'), ('LUK', '6000'), ('STR', '2000'), ('DEX', '2000'), ('마력', '7000'), ('공격력', '2000'), ('데미지', '80'), //
    ('보스 몬스터 데미지', '400'), ('크리티컬 데미지', '100'), ('방어율 무시', '94'), ('전투력', '182000000'),
  ])
    {'stat_name': k, 'stat_value': v},
];

/// 끝나는 날(오늘부터 며칠 뒤)로 묶이는 이벤트들
const eventRows = [('눈사람 만들기', 0), ('겨울 모험', 9), ('비밀금고', 9), ('출석 도장', 9), ('뷰티 익스프레스', 9), ('겨울 버닝', 9), ('길드 대회', 30)];

Map<String, dynamic> _row(String n, {bool done = false}) =>
    {'content_name': n, 'type': 'contents', 'registration_flag': 'true', 'now_count': done ? 1 : 0, 'max_count': 1};

const _daily = ['[일일 퀘스트] 세르니움 조사', '[일일 퀘스트] 아르크스 조사', '몬스터파크'];
const _weekly = ['무릉도장', '주간 드래곤 퇴치', '헤이븐 주간 임무'];

/// 넥슨 대신 답하는 가짜. [calls]에 부른 주소가 쌓인다
Future<(AppStore, MapleService)> mapleFixture({bool stale = false, List<String>? calls, bool newRow = true, bool worn = false}) async {
  SharedPreferences.setMockInitialValues({'nexon_api_key': 'test-key', 'auto_event_schedules': true});
  await initializeDateFormatting('ko_KR');
  final prefs = await SharedPreferences.getInstance();
  final store = AppStore(prefs);
  MapleSymbol sym(String r) => MapleSymbol(name: '어센틱심볼 : $r', level: 5);
  store.characters.addAll([
    MapleCharacter(id: 'c0', name: '별빛숍', ocid: 'o0', world: '챌린저스', job: '비숍', level: 284, combatPower: 182000000, symbols: [sym('세르니움'), sym('아르크스')])
      ..scores.add(MapleScore(date: day(4), score: 52000))
      ..gear.addAll([for (final (s, n, g, st) in _gear) GearItem(slot: s, name: n, star: st, grade: g, level: 250)]),
    MapleCharacter(id: 'c1', name: '단풍이', ocid: 'o1', world: '스카니아', job: '아크메이지(불,독)', level: 281, combatPower: 98760000),
  ]);
  for (final (i, p) in [151, 151, 158, 166, 182].indexed) {
    store.characters[0].putSnapshot(MapleSnapshot(date: day(28 - i * 7), level: 284, expRate: 0, combatPower: p * 1000000));
  }

  final g = store.mapleGame()..mapleRev = 1;
  void add(String who, ChorePeriod p, List<String> titles) =>
      g.chores.addAll([for (final t in titles) Chore(id: '$who-$t', title: t, period: p, charName: who)]);
  add('별빛숍', ChorePeriod.daily, ['세르니움 심볼', '아르크스 심볼', '몬스터파크']);
  add('단풍이', ChorePeriod.daily, ['몬스터파크']);
  add('별빛숍', ChorePeriod.weekly, ['무릉도장', '주간 드래곤 퇴치']);
  g.choreTiers.addAll({'b:gr': 0, 'c:d:몬스터파크': 0, 'c:w:무릉도장': 0, 'c:w:주간드래곤퇴치': 1, 'b:hv': 2, 'picked': 1});
  g.setBoss('별빛숍', '최초의 대적자', '노멀', 2, () => 'b0');
  g.setBoss('별빛숍', '감시자 칼로스', '노멀', 1, () => 'b1');
  g.setBoss('단풍이', '루시드', '하드', 1, () => 'b2');
  g.setBoss('별빛숍', '검은 마법사', '하드', 1, () => 'bm');
  store.schedules.add(Schedule(
      id: 'party-b0', title: '노멀 최초의 대적자 파티', start: at(0, 23, 50), gameId: g.id, repeat: const Repeat(RepeatFreq.weekly), extra: {'remind': 30}));
  g.walls['c0'] = '익스트림 스우';
  g.stars['0'] = EventStar(eventRows[0].$1, at(0));
  g.stars['1'] = EventStar(eventRows[1].$1, at(9));
  g.itemPrices['미트라의 분노'] = 2900000000;
  g.itemPriceDates['미트라의 분노'] = day(1);
  for (var k = 1; k <= 3; k++) {
    final when = at(-7 * k, 21);
    store.marks['k$k'] = DoneMark(
        id: 'k$k', gameId: g.id, choreId: 'gone', at: when, week: g.weekKey(when), who: '별빛숍', boss: '노멀 감시자 칼로스', power: 158000000);
  }
  store.commit();

  Map<String, dynamic> sched(int i) => {
        'date': (stale ? at(-2, 8, 10) : at(0, 0, 1)).toIso8601String(),
        'daily_contents': [for (final n in _daily) _row(n)],
        'weekly_contents': [for (final n in _weekly) _row(n), if (i == 0 && newRow) _row('처음 보는 주간 의뢰')],
      };
  await prefs.setString('nx_scheduler_last',
      jsonEncode({for (var i = 0; i < 2; i++) 'c$i': {'at': (stale ? at(-2, 8, 10) : DateTime.now()).toIso8601String(), 'data': sched(i)}}));
  await prefs.setString('nx_scheduler_history', jsonEncode({
    for (var i = 0; i < 2; i++)
      'c$i': {for (var k = 1; k <= 14; k++) day(k): <String, dynamic>{}},
  }));
  await prefs.setString('nx_events_cache', jsonEncode(_events()));

  // 표본 400명: 전투력이 높을수록 좋은 장비를 낀다
  final peers = [
    for (var i = 0; i < 400; i++)
      Peer(date: day(1 + i % 9), level: 280 + i % 10, power: 60000000 + i * 700000, hexa: 100 + i % 30, union: 8500, dojang: 70, gear: [
        PeerItem('무기', i > 150 || i % 9 == 0 ? '제네시스 스태프' : '봉인된 제네시스 스태프', 22, 4),
        PeerItem('엠블렘', i > 200 && i % 5 > 0 || i % 7 == 0 ? '미트라의 분노' : '골드 메이플리프 엠블렘', 0, 4),
        PeerItem('모자', '에테르넬 메이지햇', i > 220 && i % 6 > 0 || i % 11 == 0 ? 22 : 18, 4),
        const PeerItem('하의', '에테르넬 메이지팬츠', 22, 4),
      ]),
  ];
  await prefs.setString('nx_peers', jsonEncode({'비숍': peersToJson(peers), '아크메이지(불,독)': peersToJson(peers.take(87).toList())}));
  await prefs.setString('nx_peer_state', jsonEncode({'비숍': {'day': day(0), 'today': 60}}));

  // 강화 기록 (이번 달 초하루에 걸쳐도 되게 오늘 것으로)
  final now = DateTime.now();
  UpgradeLog star(int i, int from, int to, {bool boom = false}) => UpgradeLog(
      id: 's$i', at: DateTime(now.year, now.month, now.day, 0, i), char: '별빛숍', item: '에테르넬 메이지팬츠', kind: UpgradeKind.star, from: from, to: to, boom: boom);
  final logs = [for (var i = 0; i < 8; i++) star(i, 21, 21), star(8, 21, 22)];
  await prefs.setString('nx_upgrade_log',
      jsonEncode({'v': MapleExtra.logVersion, 'days': [for (var k = 2; k <= 30; k++) day(k)], 'logs': [for (final l in logs) l.toJson()]}));

  final maple = MapleService(store, prefs, proxy: () => (path, query, key) async {
        calls?.add(path);
        if (stale && calls == null) throw 'offline';
        if (path.contains('scheduler')) return (200, jsonEncode({...sched(query['ocid'] == 'o0' ? 0 : 1), 'date': null}));
        if (path.contains('starforce')) {
          return (200, jsonEncode({'starforce_history': query['date'] != day(0) ? [] : [
            for (final l in logs)
              {'id': l.id, 'date_create': '${l.at.toIso8601String().substring(0, 16)}+09:00', 'character_name': l.char, 'target_item': l.item, 'before_starforce_count': l.from, 'after_starforce_count': l.to, 'item_upgrade_result': '성공'},
          ]}));
        }
        if (worn && path.contains('item-equipment')) return (200, jsonEncode({'item_equipment': wornItems}));
        if (worn && path.endsWith('/stat')) return (200, jsonEncode({'final_stat': wornStat}));
        if (path.contains('event')) return (200, jsonEncode({'event_notice': _events()}));
        return (200, '{}');
      });
  maple.extra.gap = Duration.zero;
  return (store, maple);
}

List<Map<String, dynamic>> _events() => [
      for (final (i, (t, d)) in eventRows.indexed) {'notice_id': '$i', 'title': t, 'url': '', 'date_event_end': at(d).toIso8601String()},
    ];

/// 앱을 켜고 메이플 탭까지 연다
Future<(AppStore, MapleService)> openMaple(WidgetTester t,
    {Size size = const Size(390, 2600), bool stale = false, List<String>? calls, String? seg, bool worn = false, void Function(AppStore)? edit}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  final (store, maple) = (await t.runAsync(() => mapleFixture(stale: stale, calls: calls, worn: worn)))!;
  edit?.call(store);
  await t.pumpWidget(MapleScope(maple: maple, child: MyPlannerApp(store: store)));
  await t.pump(const Duration(milliseconds: 50));
  await t.tap(find.text('메이플').last);
  await settle(t);
  if (seg != null) await tapSeg(t, seg);
  return (store, maple);
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 250));
  }
}

/// 위 네 칸(숙제·보스·스펙·일정)과 칸 안의 묶음 단추
Future<void> tapSeg(WidgetTester t, String label) async {
  await t.tap(find.descendant(of: find.byWidgetPredicate((w) => w.runtimeType.toString().startsWith('SegTabs')), matching: find.text(label)).first);
  await settle(t);
}

Future<void> tapOn(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await settle(t);
}

/// 줄바꿈용 숨은 글자를 뺀 글로 찾는다 (여러 모양이 섞인 글도)
String _plain(Widget w) => (switch (w) { Text() => w.data ?? w.textSpan?.toPlainText(includePlaceholders: false) ?? '', _ => '' }).replaceAll('\u2060', '');
Finder tx(String text) => find.byWidgetPredicate((w) => w is Text && _plain(w) == text, description: "글 '$text'");
Finder has(String text) => find.byWidgetPredicate((w) => w is Text && _plain(w).contains(text), description: "글에 '$text'");

/// 앱 글꼴로 재야 넘치는 곳을 제대로 안다
Future<void> loadAppFont() async {
  final l = FontLoader('Pretendard');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    l.addFont(rootBundle.load('assets/fonts/Pretendard-$w.ttf'));
  }
  await l.load();
}
