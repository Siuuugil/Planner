import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../maple/boss_cuts.dart';
import '../maple/item_maker.dart';
import '../maple/maple_service.dart';
import '../maple/meso_text.dart';
import '../maple/nexon_api.dart';
import '../maple/upgrade_luck.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../ui/maple_kit.dart';
import 'maple_spec.dart';

const _w5 = FontWeight.w500, _w6 = FontWeight.w600, _w7 = FontWeight.w700, _w8 = FontWeight.w800;

const _slots = [
  '무기', '보조무기', '엠블렘', '모자', '상의', '하의', '신발', '장갑', '망토', '어깨장식', '벨트', '얼굴장식', '눈장식', '귀고리', //
  '반지1', '반지2', '반지3', '반지4', '펜던트', '펜던트2', '포켓 아이템', '기계 심장', '뱃지',
];
const _grades = ['레어', '에픽', '유니크', '레전드리'];

// ── 저장 ──

String _goalId(String id) => 'wish-$id';

List<MadeItem> wishesOf(Game? g, String charId) => [
      for (final e in {...?g?.wishes}.entries)
        if (e.value['char'] == charId) MadeItem.fromJson(e.key, e.value),
    ];

/// 등록하거나 고친다. 가격은 메소 목표로 들어가고, 같은 자리에서는 하나만 골라진다
void saveWish(AppStore store, MadeItem item, DateTime now) {
  final g = store.mapleGame()..mapleRev = 1;
  if (item.on) _onlyOne(g, item);
  g.wishes[item.id] = item.toJson();
  final old = g.goals.where((x) => x.id == _goalId(item.id)).firstOrNull;
  if (old != null) {
    old
      ..title = _title(item)
      ..target = item.price.toDouble();
  } else {
    g.goals.add(Goal(
      id: _goalId(item.id),
      title: _title(item),
      target: item.price.toDouble(),
      autoMetric: 'crystal',
      autoSince: g.weekKey(now),
    ));
  }
  g.recomputeCrystals(now);
  store.commit();
}

void removeWish(AppStore store, String id, DateTime now) {
  final g = store.mapleGame()..mapleRev = 1;
  g.wishes.remove(id);
  g.goals.removeWhere((x) => x.id == _goalId(id));
  g.recomputeCrystals(now);
  store.commit();
}

void flipWish(AppStore store, MadeItem item) {
  final g = store.mapleGame()..mapleRev = 1;
  item.on = !item.on;
  if (item.on) _onlyOne(g, item);
  g.wishes[item.id] = item.toJson();
  store.commit();
}

void _onlyOne(Game g, MadeItem item) {
  for (final e in g.wishes.entries.toList()) {
    if (e.key != item.id && e.value['char'] == item.charId && e.value['slot'] == item.slot) {
      g.wishes[e.key] = {...e.value, 'on': false};
    }
  }
}

String _title(MadeItem i) => i.star > 0 ? '${i.name} ${i.star}성' : i.name;

// ── 스펙 칸에서 들어가는 줄 ──

class WishSection extends StatelessWidget {
  const WishSection(this.v, {super.key});

  final SpecView v;

  @override
  Widget build(BuildContext context) {
    final n = wishesOf(v.store.findMapleGame(), v.c.id).length;
    void open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LinkRow('아이템 메이커', onTap: () => open(MakerScreen(charId: v.c.id))),
        if (n > 0) LinkRow('살 아이템 $n개', onTap: () => open(WishScreen(charId: v.c.id))),
      ]),
    );
  }
}

// ── 두 화면이 같이 쓰는 것 ──

/// 화면을 열 때 장비·스탯·세트를 받고, 못 세는 까닭을 말해 준다
mixin _SpecLoader<T extends StatefulWidget> on State<T> {
  String get charId;
  bool _asked = false, busy = false;
  String? _error;

  Future<void> load(MapleService m, MapleCharacter c, {bool force = false}) async {
    setState(() {
      busy = true;
      _error = null;
    });
    try {
      await m.loadMaker(c, force: force);
    } on NexonApiException catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => busy = false);
  }

  ({MapleCharacter? c, MySpec? spec, int power, String? why}) look(BuildContext context) {
    final m = MapleScope.of(context);
    final c = StoreScope.of(context).characters.where((c) => c.id == charId).firstOrNull;
    if (c == null) return (c: null, spec: null, power: 0, why: '캐릭터를 찾지 못했어요.');
    if (!_asked && m != null && m.hasKey) {
      _asked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) load(m, c);
      });
    }
    final stat = m?.statCache[c.id];
    final spec = MySpec.of(c, m?.equipmentCache[c.id], stat, m?.setCache[c.id]);
    final now = spec?.stats['전투력']?.round() ?? 0;
    final why = spec != null
        ? null
        : c.job == '제논' || c.job == '데몬어벤져'
            ? '${c.job}는 스탯 계산이 달라서 아직 못 세요.'
            : m == null || !m.hasKey
                ? '설정에서 넥슨 키를 넣으면 지금 낀 장비와 비교해 줘요.'
                : _error ?? (busy || !_asked || stat == null ? '넥슨에서 지금 장비와 스탯을 받는 중이에요.' : '넥슨이 준 장비나 스탯이 비어 있어요.');
    return (c: c, spec: spec, power: now > 0 ? now : c.combatPower ?? 0, why: why);
  }
}

String _times(double v) => v.toStringAsFixed(2);
String _percent(double ratio, [int digits = 2]) {
  final t = ((ratio - 1).abs() * 100).toStringAsFixed(digits);
  return '${_worse(ratio) ? '−' : '+'}$t%';
}

/// 반올림하면 0인 차이는 손해로 보지 않는다
bool _worse(double ratio) => ratio < 0.9999;
String _n(num v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
String _signed(num v, [String unit = '']) => '${v < 0 ? '−' : '+'}${_n(v.abs())}$unit';

/// 약한 보스부터
List<BossCut> _ladder(MapleCharacter c) => ladderFor(c.world).reversed.toList()..sort((a, b) => a.low.compareTo(b.low));

/// 최종뎀을 어림할 보스: 아직 컷을 못 넘은 첫 보스
BossCut _aim(List<BossCut> ladder, int power) => ladder.where((b) => b.low > power).firstOrNull ?? ladder.last;

// ── 아이템 메이커 ──

class MakerScreen extends StatefulWidget {
  const MakerScreen({super.key, required this.charId, this.edit});

  final String charId;

  /// 고칠 아이템 (없으면 새로)
  final MadeItem? edit;

  @override
  State<MakerScreen> createState() => _MakerScreenState();
}

class _MakerScreenState extends State<MakerScreen> with _SpecLoader {
  @override
  String get charId => widget.charId;

  /// 다른 값으로 바꾸면 적는 칸을 새로 만든다
  int _rev = 0;
  late MadeItem _item = widget.edit ?? MadeItem(id: newId(), charId: charId, slot: '귀고리', name: '');
  bool _custom = false, _started = false, _saved = false;
  int? _mode;
  late final _price = TextEditingController(text: _item.price > 0 ? _eok(_item.price) : '');

  static String _eok(int meso) => _trim((meso / 100000000).toStringAsFixed(4));
  static String _trim(String t) => t.contains('.') ? t.replaceFirst(RegExp(r'\.?0+$'), '') : t;

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  void _edit(VoidCallback f, {bool fresh = false}) => setState(() {
        f();
        _saved = false;
        if (fresh) _rev++;
      });

  /// 그 자리에 낀 장비로 채운다. 빈 자리면 비운다
  void _fromWorn(MySpec spec, String slot) {
    final worn = spec.worn[slot], price = _item.price, on = _item.on;
    _item = (worn == null
        ? MadeItem(id: _item.id, charId: charId, slot: slot, name: '')
        : MadeItem.fromWorn(_item.id, charId, worn))
      ..price = price
      ..on = on;
    _custom = false;
  }

  void _save(BuildContext context) {
    final t = _price.text.replaceAll(',', '').trim();
    final n = double.tryParse(t), meso = n != null ? (n * 100000000).round() : parseMeso(t) ?? 0;
    if (_item.name.trim().isEmpty) return saySnack('장비 이름을 골라 주세요');
    if (meso <= 0) return saySnack('가격을 적어 주세요');
    final now = DateTime.now();
    _item
      ..price = meso
      ..date = MapleService.kstDate(now);
    saveWish(StoreScope.read(context), _item, now);
    setState(() => _saved = true);
    saySnack('살 아이템과 메소 목표에 넣었어요');
  }

  @override
  Widget build(BuildContext context) {
    final l = look(context), spec = l.spec, c = l.c;
    if (spec == null || c == null) {
      return MaplePage(title: '아이템 메이커', children: [
        MapleCard(padding: const EdgeInsets.all(16), children: [EmptyText(l.why ?? '')]),
        const NexonNote(),
      ]);
    }
    if (!_started) {
      _started = true;
      if (widget.edit == null) _fromWorn(spec, spec.worn.containsKey('귀고리') ? '귀고리' : spec.worn.keys.first);
    }
    final result = _result(context, c, spec, l.power), form = _form(context, spec);
    return MaplePage(title: '아이템 메이커', maxWidth: 1040, children: [
      LayoutBuilder(
        builder: (_, box) => box.maxWidth < 700
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...result, const SizedBox(height: 16), form])
            : Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 16, children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: result)),
                Expanded(child: form),
              ]),
      ),
      const NexonNote(),
    ]);
  }

  // ── 결과 ──

  List<Widget> _result(BuildContext context, MapleCharacter c, MySpec spec, int power) {
    final ladder = _ladder(c), aim = _aim(ladder, power), defense = bossDefense(aim.title);
    final r = spec.swap([_item], defense: defense), job = spec.job, old = spec.worn[_item.slot];
    final after = power * r.power;
    // 지금 넘은 마지막 보스부터, 끼면 처음으로 못 넘는 보스까지
    final from = math.max(0, ladder.lastIndexWhere((b) => b.low <= power));
    final to = ladder.indexWhere((b) => b.low > after);
    final shown = ladder.sublist(from, math.min(ladder.length, math.max(from + 3, to < 0 ? ladder.length : to + 1)));
    final small = mapleText(12.5, _w5, Ui.subtext), head = mapleText(14, _w7, Ui.text);
    final oldStar = int.tryParse('${old?['starforce'] ?? 0}') ?? 0;
    Widget card(List<Widget> children) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: MapleCard(padding: const EdgeInsets.all(16), children: [
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ]),
        );
    Widget diff(String name, double v, [String unit = '']) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: mapleText(12.5, _w6, Ui.subtext)),
            Text(_signed(v, unit), style: mapleText(15, _w7, Ui.text)),
          ]),
        );
    return [
      _Tooltip(_item, job),
      card([
        Text('이걸 끼면', style: head),
        KeepWords('최종뎀 약 ${_percent(r.damage)}',
            style: mapleText(28, _w8, _worse(r.damage) ? Ui.red : Ui.green, spacing: -0.8)),
        KeepWords(old == null ? '지금은 빈 자리예요' : '지금 낀 ${old['item_name']}${oldStar > 0 ? ' $oldStar성' : ''}과 비교',
            style: mapleText(13, _w5, Ui.subtext)),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
          diff(job.main, r.diff[job.main]),
          diff('${job.main} %', r.diff['${job.main}%'], '%'),
          diff(job.attack, r.diff[job.attack]),
        ]),
        const SizedBox(height: 10),
        KeepWords('${aim.title}(방어율 ${defense.join('·')}%)를 때릴 때로 어림했어요.', style: small),
      ]),
      card([
        Text('전투력', style: head),
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
          Text(powerText(power), style: mapleText(17, _w7, Ui.subtext)),
          Text('→', style: mapleText(15, _w7, Ui.subtext)),
          Text('약 ${powerText(after)}', style: mapleText(24, _w8, Ui.text, spacing: -0.6)),
        ]),
        const SizedBox(height: 10),
        _bossRow(Text('보스 (컷)', style: mapleText(12.5, _w6, Ui.subtext)), Text('지금', style: mapleText(12.5, _w6, Ui.subtext)),
            Text('끼면', style: mapleText(12.5, _w6, Ui.subtext))),
        for (final b in shown) ..._boss(b, power / b.low, after / b.low),
      ]),
      card([
        Text('세트 효과', style: head),
        const SizedBox(height: 6),
        if (r.sets.isEmpty) KeepWords('세트는 그대로예요.', style: mapleText(13, _w5, Ui.subtext)),
        for (final s in r.sets) ...[
          Text.rich(
            TextSpan(children: [
              TextSpan(text: KeepWords.join('${s.name} ')),
              TextSpan(text: '${s.from} → ${s.to}개', style: TextStyle(color: s.to < s.from ? Ui.red : Ui.green)),
            ]),
            style: mapleText(14, _w6, Ui.text),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KeepWords(s.text(job.attack), style: mapleText(13, _w5, Ui.subtext)),
          ),
        ],
        if (r.sets.isNotEmpty) KeepWords('최종뎀과 전투력에 이미 들어가 있어요.', style: small),
      ]),
      if (_item.level > 0 && (_item.star > 0 || _item.grade != null || _item.addGrade != null)) card(_forge(context)),
    ];
  }

  static Widget _bossRow(Widget name, Widget now, Widget after) => Row(spacing: 14, children: [
        Expanded(child: name),
        SizedBox(width: 48, child: Align(alignment: Alignment.centerRight, child: now)),
        SizedBox(width: 48, child: Align(alignment: Alignment.centerRight, child: after)),
      ]);

  static List<Widget> _boss(BossCut b, double now, double after) {
    final over = now < 1 && after >= 1;
    final color = over ? Ui.green : (after >= 1 ? Ui.text : Ui.subtext);
    final note = over
        ? '컷 ${powerText(b.low)}을 넘어요'
        : after >= 1
            ? '컷 ${powerText(b.low)}'
            : '컷 ${powerText(b.low)}까지 +${((1 / after - 1) * 100).ceil()}%';
    return [
      Container(height: 1, color: Ui.line, margin: const EdgeInsets.symmetric(vertical: 8)),
      _bossRow(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          KeepWords(b.title, style: mapleText(14, _w6, Ui.text)),
          KeepWords(note, style: mapleText(12.5, _w6, color)),
        ]),
        Text('${_times(now)}배', softWrap: false, style: mapleText(14, _w6, Ui.subtext)),
        Text('${_times(after)}배', softWrap: false, style: mapleText(14, _w8, color)),
      ),
    ];
  }

  List<Widget> _forge(BuildContext context) {
    final event = MapleScope.of(context)?.eventNow(DateTime.now());
    final mode = _mode ?? (event?.shine == true ? 1 : (event?.miracle == true ? 2 : 0));
    final plan = StarPlan(_item.level, _item.star, (_) => mode == 1 ? StarRule.shining : StarRule.plain);
    final star = plan.mesoOf(0, _item.star), booms = plan.boomOf(0, _item.star);
    double grade(String? g, bool additional) =>
        g == null ? 0 : gradeMeso(_item.level, g, additional: additional, miracle: mode == 2);
    final pot = grade(_item.grade, false), add = grade(_item.addGrade, true), sum = star + pot + add;
    final t = _price.text.replaceAll(',', '').trim(), n = double.tryParse(t);
    final price = n != null ? n * 100000000 : (parseMeso(t) ?? 0).toDouble();
    Widget line(String name, double v) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(spacing: 12, children: [
            Expanded(child: KeepWords(name, style: mapleText(14, _w5, Ui.subtext))),
            Text(eokText(v), style: mapleText(14, _w7, Ui.text)),
          ]),
        );
    return [
      Text('직접 만들면', style: mapleText(14, _w7, Ui.text)),
      const SizedBox(height: 8),
      SegTabs<int>(
          items: const [(0, '평소'), (1, '샤타포스'), (2, '미라클데이')],
          value: mode,
          height: 44,
          onChanged: (v) => setState(() => _mode = v)),
      const SizedBox(height: 10),
      Text('평균 ${eokText(sum)}', style: mapleText(24, _w8, Ui.text, spacing: -0.6)),
      if (price > 0)
        KeepWords('적은 가격 ${eokText(price)}보다 ${eokText(price - sum)} ${price < sum ? '비싸요' : '싸요'}',
            style: mapleText(13, _w6, Ui.subtext)),
      Container(height: 1, color: Ui.line, margin: const EdgeInsets.only(top: 8, bottom: 4)),
      if (_item.star > 0) line('스타포스 0 → ${_item.star}성', star),
      if (_item.grade != null) line('잠재 ${_item.grade}까지', pot),
      if (_item.addGrade != null) line('에디셔널 ${_item.addGrade}까지', add),
      const SizedBox(height: 10),
      KeepWords(
          '장비값, 주문서, 추옵, 원하는 옵션을 고르는 값은 빠져 있어요.${booms >= 0.05 ? ' 파괴는 평균 ${booms.toStringAsFixed(1)}번이에요.' : ''}',
          style: mapleText(12.5, _w5, Ui.subtext)),
    ];
  }

  // ── 적는 곳 ──

  Widget _form(BuildContext context, MySpec spec) {
    final job = spec.job, part = _item.part, weapon = part == '무기', stats = [job.main, ...job.subs];
    final bases = [
      for (final b in MapleScope.of(context)?.extra.bases.values ?? const <ItemBase>[])
        if (b.part == part && ((b.options[job.main] ?? 0) > 0 || statNames.every((s) => (b.options[s] ?? 0) == 0))) b,
    ]..sort((a, b) => b.level != a.level ? b.level.compareTo(a.level) : a.name.compareTo(b.name));
    final names = {if (_item.name.isNotEmpty && !_custom) _item.name, for (final b in bases) b.name}.toList();
    // 직접 적기를 고르거나 고를 것이 없으면 이름과 기본 옵션을 적는다
    final custom = _custom || names.isEmpty;
    final limit = starLimit(_item.level, part);
    const other = '목록에 없어요 (직접 적기)', none = '장비를 골라 주세요';

    Widget number(String label, double value, ValueChanged<double> set) => _NumberField(
          key: ValueKey('$_rev$label${_item.slot}'),
          label: label,
          value: value,
          onChanged: (v) => _edit(() => set(v)),
        );
    List<Widget> numbers(String of, Map<String, double> m, List<String> keys) => [
          for (final k in {...keys, ...m.keys.where((k) => k == job.attack || k == '보공' || k == '데미지' || k == '올스탯%')})
            number(k == '올스탯%' ? '올스탯 %' : (k == '보공' || k == '데미지' ? '$k %' : k), m[k] ?? 0,
                (v) => m[k] = v),
        ].map((w) => KeyedSubtree(key: ValueKey('$of${w.key}'), child: w)).toList();

    List<Widget> lines(String name, List<String> now, String? grade, ValueChanged<String?> setGrade, bool additional) => [
          _Pick(
            label: '$name 등급',
            value: grade ?? '없음',
            items: const ['없음', ..._grades],
            onChanged: (v) => _edit(() {
              setGrade(v == '없음' ? null : v);
              if (v == '없음') now.fillRange(0, 3, '');
            }),
          ),
          if (grade != null)
            _Grid(min: 130, [
              for (var k = 0; k < 3; k++)
                _Pick(
                  label: '$name ${k + 1}번째 줄',
                  value: now[k].isEmpty ? '없음' : now[k],
                  items: {
                    '없음',
                    if (now[k].isNotEmpty) now[k],
                    ...optionLines(job, part, _item.level, grade, additional: additional),
                  }.toList(),
                  onChanged: (v) => _edit(() => now[k] = v == '없음' ? '' : v),
                ),
            ]),
        ];

    Widget star(String label, String mark, int by) {
      final to = _item.star + by;
      return Semantics(
        label: label,
        button: true,
        child: Material(
          color: Ui.field,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: to < 0 || to > limit ? null : () => _edit(() => _item.star = to),
            child: SizedBox.square(
              dimension: 44,
              child: Center(child: ExcludeSemantics(child: Text(mark, style: mapleText(20, _w7, Ui.text)))),
            ),
          ),
        ),
      );
    }

    return MapleCard(padding: const EdgeInsets.fromLTRB(16, 2, 16, 16), children: [
      _part('어떤 장비', [
        _Pick(
          label: '장비 부위',
          value: _item.slot,
          items: {..._slots, _item.slot}.toList(),
          onChanged: (v) => _edit(() => _fromWorn(spec, v), fresh: true),
        ),
        if (names.isNotEmpty)
          _Pick(
            label: '장비 이름',
            value: custom ? other : (_item.name.isEmpty ? none : _item.name),
            items: [if (_item.name.isEmpty && !custom) none, ...names, other],
            onChanged: (v) => _edit(() {
              _custom = v == other;
              if (_custom) {
                _item
                  ..name = ''
                  ..icon = '';
              } else if (bases.where((b) => b.name == v).firstOrNull case final b?) {
                _item.setBase(b);
              }
            }, fresh: true),
          ),
        if (custom) ...[
          TextFormField(
            key: ValueKey('name$_rev'),
            initialValue: _item.name,
            decoration: const InputDecoration(hintText: '장비 이름'),
            style: mapleText(15, _w6, Ui.text),
            onChanged: (v) => _edit(() => _item.name = v.trim()),
          ),
          _Grid([
            number('착용 레벨', _item.level.toDouble(), (v) {
              _item.level = v.round();
              _item.star = math.min(_item.star, starLimit(_item.level, part));
            }),
            for (final k in [...stats, job.attack])
              number('기본 $k', _item.base[k] ?? 0, (v) => _item.base[k] = v),
          ]),
        ],
        WideButton('지금 낀 장비에서 가져오기',
            onTap: spec.worn.containsKey(_item.slot) ? () => _edit(() => _fromWorn(spec, _item.slot), fresh: true) : null),
      ]),
      if (limit > 0)
        _part('스타포스', [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            star('별 하나 빼기', '−', -1),
            Text('${_item.star}성', style: mapleText(20, _w8, Ui.text)),
            star('별 하나 더하기', '+', 1),
          ]),
        ]),
      _part('추옵', [
        _Grid(numbers('추옵', _item.flame, [...stats, '올스탯%', if (weapon) ...[job.attack, '보공', '데미지']])),
      ]),
      _part('작', [_Grid(numbers('작', _item.scroll, [job.attack, job.main]))]),
      _part('잠재', lines('잠재', _item.lines, _item.grade, (v) => _item.grade = v, false)),
      _part('에디셔널', lines('에디셔널', _item.addLines, _item.addGrade, (v) => _item.addGrade = v, true)),
      _part('가격 (억 메소)', [
        TextField(
          controller: _price,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(hintText: '예: 45'),
          style: mapleText(16, _w7, Ui.text),
          onChanged: (_) => _edit(() {}),
        ),
        WideButton(_saved ? '살 아이템에 넣었어요' : (widget.edit == null ? '살 아이템으로 등록' : '고친 대로 저장'),
            ink: true, onTap: () => _save(context)),
        if (_saved && widget.edit == null)
          LinkRow('살 아이템 보기',
              onTap: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => WishScreen(charId: charId)))),
        if (widget.edit != null)
          LinkRow('살 아이템에서 지우기', onTap: () {
            removeWish(StoreScope.read(context), _item.id, DateTime.now());
            Navigator.pop(context);
          }),
      ]),
    ]);
  }

  Widget _part(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
          Text(title, style: mapleText(14, _w7, Ui.text)),
          ...children,
        ]),
      );
}

/// 세 칸씩. [min]보다 좁아지면 두 칸씩
class _Grid extends StatelessWidget {
  const _Grid(this.children, {this.min = 0});

  final List<Widget> children;
  final double min;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, box) {
          final n = (box.maxWidth - 16) / 3 < min ? 2 : 3;
          return Wrap(spacing: 8, runSpacing: 8, children: [
            for (final w in children)
              SizedBox(key: w.key, width: ((box.maxWidth - 8 * (n - 1)) / n).floorToDouble(), child: w),
          ]);
        },
      );
}

class _NumberField extends StatelessWidget {
  const _NumberField({super.key, required this.label, required this.value, required this.onChanged});

  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 4, children: [
        ExcludeSemantics(child: Text(label, style: mapleText(12.5, _w6, Ui.subtext))),
        Semantics(
          label: label,
          child: TextFormField(
            initialValue: _n(value),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
            decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 11)),
            style: mapleText(15, _w7, Ui.text),
            onChanged: (v) => onChanged(double.tryParse(v) ?? 0),
          ),
        ),
      ]);
}

/// 고르는 칸
class _Pick extends StatelessWidget {
  const _Pick({required this.label, required this.value, required this.items, required this.onChanged});

  final String label, value;
  final List<String> items;
  final ValueChanged<String> onChanged;

  /// 좁은 칸에서도 숫자까지 보이게 줄여 적는다
  static String _short(String t) => t
      .replaceFirst('캐릭터 기준 9레벨 당', '9레벨당')
      .replaceFirst('보스 몬스터 데미지', '보공')
      .replaceFirst('몬스터 방어율 무시', '방무')
      .replaceFirst('크리티컬 데미지', '크뎀');

  @override
  Widget build(BuildContext context) => Semantics(
        label: label,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Ui.field, borderRadius: BorderRadius.circular(12)),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isExpanded: true,
              dropdownColor: Ui.card,
              style: mapleText(14, _w6, Ui.text).copyWith(fontFamily: 'Pretendard'),
              items: [
                for (final i in items)
                  DropdownMenuItem(value: i, child: Text(_short(i), maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => v == null ? null : onChanged(v),
            ),
          ),
        ),
      );
}

/// 게임 툴팁 같은 카드
class _Tooltip extends StatelessWidget {
  const _Tooltip(this.item, this.job);

  final MadeItem item;
  final JobStats job;

  @override
  Widget build(BuildContext context) {
    final limit = math.max(starLimit(item.level, item.part), item.star), star = item.starred;
    final tip = mapleText(13.5, _w6, Ui.questText), sub = mapleText(12.5, _w6, Ui.questSub);
    // 별은 15개, 그다음 15개
    final top = math.min(limit, 15), more = math.min(limit, math.max(22, item.star)) - top;
    String stars(int on, int all) => '★' * on.clamp(0, all) + '☆' * (all - on.clamp(0, all));
    Widget line() => Container(height: 1, color: Ui.questLine, margin: const EdgeInsets.symmetric(vertical: 12));
    Widget? stat(String k) {
      final parts = [
        for (final m in [item.base, item.flame, item.scroll, star]) m[k] ?? 0,
      ];
      final sum = parts.fold(0.0, (a, b) => a + b);
      if (sum == 0) return null;
      final unit = const ['올스탯%', '보공', '방무', '데미지'].contains(k) ? '%' : '';
      final name = switch (k) { '올스탯%' => '올스탯', '보공' => '보스 몬스터 데미지', '방무' => '몬스터 방어율 무시', _ => k };
      final from = parts.where((v) => v > 0);
      return Text.rich(
        TextSpan(children: [
          TextSpan(text: '$name +${_n(sum)}$unit'),
          if (from.length > 1)
            TextSpan(text: ' (${from.map(_n).join(' + ')})', style: TextStyle(color: Ui.questSub)),
        ]),
        style: tip,
      );
    }

    Widget potential(String title, String? grade, List<String> lines, Color color) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$title · ${grade ?? '없음'}', style: mapleText(13, _w7, color)),
            for (final l in lines)
              if (l.isNotEmpty) KeepWords(l, style: tip),
          ]),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(color: Ui.quest, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (limit > 0)
          Semantics(
            label: '스타포스 ${item.star}성',
            excludeSemantics: true,
            child: Column(children: [
              for (final t in [stars(item.star, top), if (more > 0) stars(item.star - 15, more)])
                FittedBox(
                    fit: BoxFit.scaleDown, child: Text(t, style: mapleText(14, _w5, Ui.questGold, height: 1.4, spacing: 1))),
            ]),
          ),
        if (item.icon.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 8), child: Center(child: ItemBox(item.icon))),
        const SizedBox(height: 6),
        KeepWords(item.name.isEmpty ? '장비를 골라 주세요' : item.name,
            textAlign: TextAlign.center, style: mapleText(18, _w8, Ui.questText)),
        KeepWords(
          [if (item.grade != null) '${item.grade} 아이템', item.part, if (item.level > 0) '${item.level}제'].join(' · '),
          textAlign: TextAlign.center,
          style: sub,
        ),
        line(),
        for (final k in [job.main, ...job.subs, job.attack, '올스탯%', '보공', '방무', '데미지']) ?stat(k),
        if (item.grade != null || item.addGrade != null) ...[
          line(),
          Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
            potential('잠재', item.grade, item.lines, Ui.questGold),
            potential('에디셔널', item.addGrade, item.addLines, const Color(0xFFB8A6FF)),
          ]),
        ],
      ]),
    );
  }
}

// ── 살 아이템 ──

class WishScreen extends StatefulWidget {
  const WishScreen({super.key, required this.charId});

  final String charId;

  @override
  State<WishScreen> createState() => _WishScreenState();
}

class _WishScreenState extends State<WishScreen> with _SpecLoader {
  @override
  String get charId => widget.charId;

  static String _short(String set) => set.replaceFirst(RegExp(r'(의 보스|의 장비)? 세트$'), '');

  static String _option(MadeItem i, JobStats? job) => [
        if (job != null && (i.flame[job.main] ?? 0) > 0) '${job.main} ${_n(i.flame[job.main]!)} 추옵',
        ?i.grade,
        ?i.addGrade,
      ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final l = look(context), store = StoreScope.of(context), g = store.findMapleGame(), spec = l.spec, c = l.c;
    final items = wishesOf(g, charId), on = items.where((i) => i.on).toList();
    final sum = on.fold(0, (a, i) => a + i.price);
    final ids = {for (final i in on) _goalId(i.id)};
    final saved = (g?.goals ?? const <Goal>[]).where((x) => ids.contains(x.id)).fold(0.0, (a, x) => a + x.current);
    final left = math.max(0.0, sum - saved);
    void open([MadeItem? edit]) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => MakerScreen(charId: charId, edit: edit)));

    Widget? together;
    var defense = const [380];
    if (spec != null && c != null && on.isNotEmpty) {
      final ladder = _ladder(c);
      defense = bossDefense(_aim(ladder, l.power).title);
      final r = spec.swap(on, defense: defense), after = l.power * r.power;
      final got = ladder.where((b) => b.low <= after).lastOrNull, next = ladder.where((b) => b.low > after).firstOrNull;
      final sub = mapleText(13, _w6, Ui.questSub);
      together = Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Ui.quest, borderRadius: BorderRadius.circular(24)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('고른 ${on.length}개를 다 끼면', style: mapleText(12.5, _w6, Ui.questSub)),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
            Text('${powerText(l.power)} →', style: mapleText(16, _w7, Ui.questSub)),
            Text('약 ${powerText(after)}', style: mapleText(24, _w8, Ui.questText, spacing: -0.6)),
            Text('최종뎀 ${_percent(r.damage, 1)}', style: mapleText(14, _w7, Ui.questGold)),
          ]),
          Container(height: 1, color: Ui.questLine, margin: const EdgeInsets.symmetric(vertical: 12)),
          KeepWords(got == null ? '아직 컷을 넘는 보스가 없어요' : '${got.title}까지 컷을 넘어요 (${_times(after / got.low)}배)',
              style: mapleText(14, _w7, Ui.questText)),
          if (next != null) KeepWords('다음은 ${next.title}, 지금은 ${_times(after / next.low)}배', style: sub),
          const SizedBox(height: 8),
          KeepWords(
              r.sets.isEmpty
                  ? '세트는 그대로예요'
                  : '세트: ${r.sets.map((s) => '${_short(s.name)} ${s.from} → ${s.to}개').join(', ')}',
              style: sub),
        ]),
      );
    }

    return MaplePage(title: '살 아이템', children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
        child: LeadText(
          [
            (
              items.isEmpty
                  ? '아직 살 아이템이 없어요'
                  : on.isEmpty
                      ? '살 것을 골라 주세요'
                      : left <= 0
                          ? '지금 다 살 수 있어요'
                          : '다 사려면 ${eokText(left)} 더 모아요',
              false
            ),
          ],
          sub: items.isEmpty ? '메이커에서 만들고 가격을 적으면 여기에 모여요.' : '고른 것 합쳐 ${eokText(sum)}, 모은 메소 ${eokText(saved)}',
        ),
      ),
      ?together,
      if (items.isNotEmpty) ...[
        if (spec == null) MapleCard(padding: const EdgeInsets.all(16), children: [EmptyText(l.why ?? '')]),
        const SizedBox(height: 20),
        const SectionHead('고르기', note: '하나씩 바꿨을 때'),
        MapleCard(padding: const EdgeInsets.fromLTRB(6, 2, 16, 2), children: [
          for (final i in items) _row(store, i, spec, defense, () => open(i)),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: KeepWords(
              '합친 값은 %를 더하지 않고 스탯과 세트를 합쳐 다시 계산해요. 가격은 내가 적은 값이에요. 같은 자리는 하나만 골라져요. 이름을 누르면 고칠 수 있어요.',
              style: mapleText(12.5, _w5, Ui.subtext)),
        ),
      ],
      const SizedBox(height: 16),
      WideButton('아이템 만들기', ink: true, onTap: open),
      const NexonNote(),
    ]);
  }

  Widget _row(AppStore store, MadeItem i, MySpec? spec, List<int> defense, VoidCallback onEdit) {
    final gain = spec?.swap([i], defense: defense).damage;
    return Row(children: [
      MapleCheck(on: i.on, label: '${_title(i)} 고르기', onTap: () => flipWish(store, i)),
      Expanded(
        child: InkWell(
          onTap: onEdit,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(spacing: 10, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  KeepWords(_title(i), style: mapleText(14, _w6, Ui.text)),
                  KeepWords(_option(i, spec?.job), style: mapleText(13, _w5, Ui.subtext)),
                ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(eokText(i.price), style: mapleText(14, _w7, Ui.maple)),
                if (gain != null)
                  Text('최종뎀 ${_percent(gain)}', style: mapleText(13, _w7, _worse(gain) ? Ui.red : Ui.green)),
              ]),
            ]),
          ),
        ),
      ),
    ]);
  }
}
