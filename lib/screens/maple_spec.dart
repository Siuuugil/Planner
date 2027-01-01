import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:url_launcher/url_launcher.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../maple/boss_cuts.dart';
import '../maple/maple_extra.dart';
import '../maple/maple_service.dart';
import '../maple/meso_text.dart';
import '../maple/season.dart';
import '../maple/spec_up.dart';
import '../maple/upgrade_log.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../ui/line_icon.dart';
import '../ui/maple_kit.dart';
import '../widgets/maple_widgets.dart';
import 'character_screen.dart';
import 'maple_boss.dart';
import 'score_section.dart';

/// 메이플 스펙 칸 (시안 2026-12-30): [WallCard] 다음 벽 · [UpSection] 뭘 올릴까 · [PeerSection] 비슷한 사람들 ·
/// [GearSection] 장비 · [GrowSection] 왜 올랐나. 강화 장부는 `maple_book.dart`.

const _w5 = FontWeight.w500, _w6 = FontWeight.w600, _w7 = FontWeight.w700, _w8 = FontWeight.w800;

/// 잠재 등급 테두리
Color gradeColor(int rank) => switch (rank) {
      1 => const Color(0xFF3FA9F5),
      2 => const Color(0xFF9C5FD6),
      3 => const Color(0xFFE0A11A),
      4 => const Color(0xFF6BBF3B),
      _ => Ui.line,
    };

/// 장비 그림 칸 (48 또는 40)
class ItemBox extends StatelessWidget {
  const ItemBox(this.icon, {super.key, this.grade = 0, this.star = 0, this.size = 48});

  final String icon;
  final int grade, star;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Ui.soft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: gradeColor(grade), width: 2),
            ),
            child: icon.isEmpty
                ? Text('?', style: mapleText(15, _w7, Ui.subtext))
                : NexonImage(icon, size: size == 48 ? 34 : 28),
          ),
          if (star > 0)
            Positioned(
              left: -10,
              right: -10,
              bottom: -7,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(5)),
                  child: Text('★$star', style: mapleText(10.5, _w8, Ui.maple)),
                ),
              ),
            ),
        ]),
      );
}

/// 화면에서 쓰는 한 캐릭터의 비교 결과
class SpecView {
  SpecView(this.c, this.store, this.maple) {
    final m = maple;
    final g = store.findMapleGame();
    wall = currentWall(power: power, score: score?.score, chosen: g?.walls[c.id]);
    range = targetRange(power, wall?.cut?.low);
    peers = m?.extra.peersOf(c) ?? const [];
    if (ready) {
      target = [for (final p in peers) if (p.power >= range.$1 && p.power <= range.$2) p];
      ups = suggestUps(c.gear, peers, target);
    }
    picked = [for (final u in ups) if (g?.picks.containsKey(u.key(c.id)) ?? false) u]
      ..sort((a, b) => g!.picks[a.key(c.id)]!.compareTo(g.picks[b.key(c.id)]!));
  }

  final MapleCharacter c;
  final AppStore store;
  final MapleService? maple;

  int get power => c.combatPower ?? 0;
  MapleScore? get score => c.scores.where((s) => s.score != null).lastOrNull;
  bool get ready => peers.length >= peersNeeded && power > 0;

  late final Wall? wall;
  late final (int, int) range;
  late final List<Peer> peers;
  List<Peer> target = const [];
  List<SpecUp> ups = const [];

  /// 담은 순서대로
  late final List<SpecUp> picked;
}

/// 시세를 적는 이름: 별이 있으면 '루즈 컨트롤 머신 마크 18성'
String priceName(SpecUp u) => u.star > 0 ? '${u.name} ${u.star}성' : u.name;

/// 담은 것이 만드는 메소 목표의 id
String _goalId(String charId, SpecUp u) => 'up-${u.key(charId)}';

/// 담기·빼기. 시세가 있으면 메소 목표에도 순서대로 들어간다
void togglePick(AppStore store, MapleCharacter c, SpecUp u, DateTime now) {
  final g = store.mapleGame()..mapleRev = 1;
  final k = u.key(c.id);
  if (g.picks.remove(k) != null) {
    g.goals.removeWhere((x) => x.id == _goalId(c.id, u));
  } else {
    g.picks[k] = g.picks.values.fold(0, math.max) + 1;
    _putGoal(g, c, u, now);
  }
  g.recomputeCrystals(now);
  store.commit();
}

void _putGoal(Game g, MapleCharacter c, SpecUp u, DateTime now) {
  final price = g.itemPrices[priceName(u)] ?? 0;
  if (u.kind == UpKind.free || price <= 0 || !g.picks.containsKey(u.key(c.id))) return;
  final old = g.goals.where((x) => x.id == _goalId(c.id, u)).firstOrNull;
  if (old != null) {
    old.target = price.toDouble();
    return;
  }
  g.goals.add(Goal(
    id: _goalId(c.id, u),
    title: priceName(u),
    target: price.toDouble(),
    autoMetric: 'crystal',
    autoSince: g.weekKey(now),
  ));
}

void savePrice(AppStore store, MapleCharacter c, SpecUp u, int meso, DateTime now) {
  final g = store.mapleGame()..mapleRev = 1;
  g.itemPrices[priceName(u)] = meso;
  g.itemPriceDates[priceName(u)] = MapleService.kstDate(now);
  _putGoal(g, c, u, now);
  g.recomputeCrystals(now);
  store.commit();
}

// ── 다음 벽 ──

class WallCard extends StatelessWidget {
  const WallCard(this.v, {super.key});

  final SpecView v;

  @override
  Widget build(BuildContext context) {
    final c = v.c, w = v.wall, now = DateTime.now();
    final small = mapleText(12.5, _w6, Ui.questSub);
    if (w == null) return const SizedBox.shrink();
    final options = wallOptions(power: v.power, score: v.score?.score, chosen: v.store.findMapleGame()?.walls[c.id]);
    final steps = Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.only(top: 14),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: Ui.questLine))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
        for (final o in options)
          Expanded(
            child: Semantics(
              button: true,
              selected: o.key == w.key,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setWall(v.store, c, o),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.only(top: 6),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: o.key == w.key ? Ui.questGold : Ui.questLine, width: 3)),
                  ),
                  child: KeepWords(o.cut == null ? o.label : '${o.cut!.difficulty} ${o.cut!.short}',
                      style: mapleText(12, _w6, o.key == w.key ? Ui.questText : Ui.questSub, height: 1.3)),
                ),
              ),
            ),
          ),
      ]),
    );
    final h3 = mapleText(21, _w8, Ui.questText, height: 1.2, spacing: -0.5);
    Widget ends(String a, String b) => Wrap(alignment: WrapAlignment.spaceBetween, spacing: 10, children: [
          Text(a, style: mapleText(13, _w7, Ui.questText)),
          Text(b, style: mapleText(13, _w6, Ui.questSub)),
        ]);
    final List<Widget> body;
    if (w.score case final target?) {
      final s = v.score;
      body = [
        Text('${c.name}의 목표', style: small),
        const SizedBox(height: 1),
        Text(w.label, style: h3),
        _WallBar(now: (s?.score ?? 0) / target),
        ends(s == null ? '아직 안 적음' : scoreText(s.score!), s == null ? '' : '${dayText(s.date)}에 적음'),
        const SizedBox(height: 10),
        KeepWords('환산은 사이트 약관 때문에 앱이 알아서 못 가져와요. 지금처럼 사이트를 열고 숫자를 복사해 오면 채워져요.',
            style: mapleText(12.5, _w6, Ui.questSub)),
        Align(
          alignment: Alignment.centerLeft,
          child: InkWell(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ScorePage(charId: c.id)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('환산 적으러 가기',
                  style: mapleText(12.5, _w7, Ui.questText)
                      .copyWith(decoration: TextDecoration.underline, decorationColor: Ui.questText)),
            ),
          ),
        ),
      ];
    } else {
      final cut = w.cut!, need = cut.low;
      final (lo, hi) = gainOf(v.picked);
      final at = v.power / need;
      final note = [
        if (lo > 1.0005) '담은 것까지 하면 ${powerText(v.power * lo)}~${powerText(v.power * hi)} (예상).',
        ?_pace(c, need, now),
      ].join(' ');
      body = [
        Row(spacing: 14, children: [
          BossFace(cut.title, size: 64, radius: 16, bg: const Color(0xFF2A2341)),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${c.name}의 다음 벽', style: small),
              const SizedBox(height: 1),
              KeepWords(cut.title, style: h3),
              const SizedBox(height: 3),
              Text('컷 ${cutText(cut)} · 유저 글 어림값', style: small),
            ]),
          ),
        ]),
        _WallBar(now: at, add: at * (lo + hi) / 2),
        ends(
          v.power > 0 ? powerText(v.power) : '전투력을 아직 몰라요',
          v.power <= 0 ? '' : (at >= 1 ? '컷을 넘었어요' : '${powerText(need)}까지 +${(100 / at - 100).ceil()}%'),
        ),
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: KeepWords(note, style: small),
          ),
      ];
    }
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Ui.quest, borderRadius: BorderRadius.circular(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...body, if (options.length > 1) steps]),
    );
  }

  /// '요즘 4주 속도면 10주쯤, 시즌은 11주 남았어요.'
  static String? _pace(MapleCharacter c, int need, DateTime now) {
    final from = now.subtract(const Duration(days: 28));
    final h = [
      for (final s in c.history)
        if (s.combatPower != null && !DateTime.parse(s.date).isBefore(DateTime(from.year, from.month, from.day))) s,
    ];
    String? weeks;
    if (h.length >= 2 && (c.combatPower ?? 0) < need) {
      final days = DateTime.parse(h.last.date).difference(DateTime.parse(h.first.date)).inDays;
      final up = h.last.combatPower! - h.first.combatPower!;
      if (days >= 7 && up > 0) {
        final n = ((need - c.combatPower!) / (up / days * 7)).ceil();
        final span = days >= 25 ? '4주' : '$days일';
        weeks = n > 104 ? '요즘 $span 속도면 2년이 넘게 걸려요' : '요즘 $span 속도면 $n주쯤';
      }
    }
    final s = c.world.contains('챌린저스') ? seasonAt(now) : null;
    final left = s == null ? 0 : s.daysLeft(now) ~/ 7;
    if (weeks == null) return left > 0 ? '시즌은 $left주 남았어요.' : null;
    if (left <= 0) return weeks.endsWith('요') ? '$weeks.' : '$weeks 걸려요.';
    return weeks.endsWith('요') ? '$weeks. 시즌은 $left주 남았어요.' : '$weeks, 시즌은 $left주 남았어요.';
  }
}

/// 다음 벽 막대: 지금(금색)과 담은 것(빗금)
class _WallBar extends StatelessWidget {
  const _WallBar({required this.now, this.add = 0});

  final double now, add;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 12,
            width: double.infinity,
            child: CustomPaint(painter: _WallPainter(now.clamp(0.0, 1.0), add.clamp(0.0, 1.0), Ui.questLine)),
          ),
        ),
      );
}

class _WallPainter extends CustomPainter {
  const _WallPainter(this.now, this.add, this.bg);

  final double now, add;
  final Color bg;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final gold = Paint()..color = Ui.questGold;
    if (add > now) {
      // 120도로 누운 4칸 줄, 8칸마다
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, size.width * add, size.height));
      final step = 8 / math.cos(math.pi / 6), w = step / 2, lean = size.height * math.tan(math.pi / 6);
      for (var x = -lean; x < size.width * add + lean; x += step) {
        canvas.drawPath(
          Path()..addPolygon([Offset(x, 0), Offset(x + w, 0), Offset(x + w + lean, size.height), Offset(x + lean, size.height)], true),
          gold,
        );
      }
      canvas.restore();
    }
    canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width * now, size.height), const Radius.circular(6)), gold);
  }

  @override
  bool shouldRepaint(_WallPainter old) => old.now != now || old.add != add || old.bg != bg;
}

// ── 뭘 올릴까 ──

class UpSection extends StatelessWidget {
  const UpSection(this.v, {super.key});

  final SpecView v;

  String? _why() {
    final m = v.maple, c = v.c;
    if (m == null || !m.hasKey) return '넥슨 키를 넣으면 같은 직업 사람들과 견줘서 뭘 올리면 좋을지 보여 줘요.';
    if (rankingClass(c.job) == null || v.power <= 0) return '캐릭터를 한 번 갱신하면 같은 직업 표본을 모으기 시작해요.';
    if (!v.ready) {
      return '${c.job} 표본을 모으는 중이에요. 앱을 켠 날마다 ${MapleExtra.peersPerDay}명씩 받아서 $peersNeeded명이 넘으면 제안을 보여 줘요. 지금 ${v.peers.length}명.';
    }
    if (c.gear.isEmpty) return '장비를 불러오면 목표 구간 사람들과 다른 것만 골라 보여 줘요.';
    if (v.target.length < targetNeeded) return '목표 구간에 든 사람이 아직 ${v.target.length}명이라 더 모으는 중이에요.';
    return v.ups.isEmpty ? '목표 구간 사람들과 장비가 거의 같아요.' : null;
  }

  @override
  Widget build(BuildContext context) {
    final why = _why();
    final g = v.store.findMapleGame();
    if (why != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 20),
        const SectionHead('뭘 올릴까'),
        MapleCard(padding: const EdgeInsets.all(16), children: [EmptyText(why)]),
      ]);
    }
    int price(SpecUp u) => u.kind == UpKind.free ? 0 : g?.itemPrices[priceName(u)] ?? 0;
    final sum = v.picked.fold(0, (a, u) => a + price(u));
    final none = v.picked.where((u) => u.kind != UpKind.free && price(u) == 0).length;
    final weekly = g == null ? 0 : BossWeekData(g, v.store.activeCharacters, DateTime.now()).total();
    final weeks = sum == 0 || weekly == 0 ? null : (sum / weekly).ceil();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 20),
      const SectionHead('뭘 올릴까', note: '내 장비와 다른 것만'),
      MapleCard(padding: const EdgeInsets.fromLTRB(16, 2, 16, 8), children: [
        for (final u in v.ups) _UpRow(v, u, price(u)),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              spacing: 10,
              children: [
                Flexible(
                  child: Text('담은 ${v.picked.length}개${none > 0 ? ' (시세 없는 것 $none개 빼고)' : ''}',
                      style: mapleText(14, _w6, Ui.text)),
                ),
                Text(wonText(sum), style: mapleText(18, _w8, Ui.text, spacing: -0.4)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KeepWords(
              sum == 0
                  ? '담으면 메소 목표에 순서대로 들어가요.'
                  : '${weeks == null ? '' : '이번 주만큼 결정석을 팔면 $weeks주 걸려요. '}순서는 담은 대로 메소 목표에 들어가요.',
              style: mapleText(13, _w5, Ui.subtext),
            ),
          ),
        ]),
      ]),
    ]);
  }
}

class _UpRow extends StatelessWidget {
  const _UpRow(this.v, this.u, this.price);

  final SpecView v;
  final SpecUp u;
  final int price;

  @override
  Widget build(BuildContext context) {
    final g = v.store.findMapleGame(), now = DateTime.now();
    final on = g?.picks.containsKey(u.key(v.c.id)) ?? false;
    final date = g?.itemPriceDates[priceName(u)];
    final when = date == null ? '전에 적음' : (date == MapleService.kstDate(now) ? '오늘 적음' : '${dayText(date)} 시세');
    final icon = u.name == u.from.name ? u.from.icon : v.maple?.extra.icons[u.name] ?? '';
    final bold = TextStyle(color: Ui.text, fontWeight: _w7);
    String pct(double x) => '${(x * 100).round()}';
    final lo = u.low == null ? '' : pct(u.low!), hi = u.high == null ? '' : pct(u.high!);
    final gain = u.low == null ? null : (lo == hi ? '+$hi%' : '+$lo~$hi%');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(spacing: 8, children: [
          ItemBox(u.from.icon, grade: gradeRank(u.from.grade), star: u.from.star),
          LineIcon(LineShape.arrow, size: 16, color: Ui.subtext),
          ItemBox(icon, grade: u.grade, star: u.star),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                KeepWords(u.name, style: mapleText(15, _w7, Ui.text, height: 1.3)),
                Text('${u.from.slot} · ${u.what}', style: mapleText(12.5, _w6, Ui.subtext, height: 1.3)),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: KeepWords.join('목표 구간 ${v.c.job} ${u.of}명 중 ')),
            TextSpan(text: KeepWords.join('${u.count}명'), style: bold),
            TextSpan(text: KeepWords.join('이 이렇게 해요. ')),
            if (gain == null)
              TextSpan(text: KeepWords.join('전투력이 얼마나 오를지는 표본이 더 모이면 보여 줄게요.'))
            else ...[
              TextSpan(text: KeepWords.join('전투력 ')),
              TextSpan(text: KeepWords.join(gain), style: bold),
              TextSpan(text: KeepWords.join(' 예상.')),
            ],
          ]),
          style: mapleText(13, _w5, Ui.subtext, height: 1.45),
        ),
        const SizedBox(height: 6),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, spacing: 10, children: [
          Flexible(
            child: u.kind == UpKind.free
                ? Text('메소 안 들어요', style: mapleText(13, _w7, Ui.subtext))
                : InkWell(
                    onTap: () => showPriceSheet(context, v.c.id, u, icon),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 32),
                      alignment: Alignment.centerLeft,
                      child: price > 0
                          ? Text.rich(
                              TextSpan(children: [
                                TextSpan(text: wonText(price)),
                                TextSpan(text: ' · $when', style: mapleText(13, _w5, Ui.subtext)),
                              ]),
                              style: mapleText(13, _w7, Ui.maple),
                            )
                          : Text('시세 적기',
                              style: mapleText(13, _w7, Ui.subtext).copyWith(
                                  decoration: TextDecoration.underline, decorationColor: Ui.subtext)),
                    ),
                  ),
          ),
          Semantics(
            button: true,
            selected: on,
            child: Material(
              color: on ? Ui.text : Ui.field,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => togglePick(v.store, v.c, u, now),
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  child: Text(on ? '담음' : '담기', style: mapleText(13.5, _w7, on ? Ui.onText : Ui.text)),
                ),
              ),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// 시세 적기: 시세 사이트를 열고, 복사해 돌아오면 물어보고 채운다. 앱이 사이트를 읽지는 않는다
Future<void> showPriceSheet(BuildContext context, String charId, SpecUp u, String icon) =>
    showMapleSheet(context, (_) => _PriceSheet(charId, u, icon));

class _PriceSheet extends StatefulWidget {
  const _PriceSheet(this.charId, this.u, this.icon);

  final String charId;
  final SpecUp u;
  final String icon;

  @override
  State<_PriceSheet> createState() => _PriceSheetState();
}

class _PriceSheetState extends State<_PriceSheet> {
  static final _site = Uri.https('pinkbean.gg', '/item-prices');
  late final _life = AppLifecycleListener(onResume: _returned);
  final _text = TextEditingController();
  bool _away = false, _filled = false;
  String? _hint;

  @override
  void initState() {
    super.initState();
    _life;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_filled) return;
    _filled = true;
    final p = StoreScope.read(context).findMapleGame()?.itemPrices[priceName(widget.u)] ?? 0;
    if (p > 0) _text.text = _eok(p);
  }

  @override
  void dispose() {
    _life.dispose();
    _text.dispose();
    super.dispose();
  }

  static String _eok(int meso) {
    final v = meso / 100000000;
    return v == v.roundToDouble() ? '${v.round()}' : '${double.parse(v.toStringAsFixed(4))}';
  }

  Future<void> _open() async {
    var ok = false;
    _away = true;
    try {
      ok = await launchUrl(_site, mode: LaunchMode.inAppBrowserView);
    } catch (_) {}
    if (ok || !mounted) return;
    _away = false;
    setState(() => _hint = '핑크빈지지를 열지 못했어요.');
  }

  /// 돌아왔을 때만 클립보드를 본다
  Future<void> _returned() async {
    if (!_away) return;
    _away = false;
    String? t;
    try {
      t = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {}
    if (!mounted) return;
    final n = parseMeso(t);
    setState(() {
      if (n == null) {
        _hint = '본 가격을 아래에 적어 주세요.';
      } else {
        _text.text = _eok(n);
        _hint = '방금 복사한 가격이 ${_eok(n)}억 맞아요? 맞으면 아래 단추를 눌러 주세요.';
      }
    });
  }

  void _save() {
    final v = double.tryParse(_text.text.replaceAll(',', '').trim());
    final store = StoreScope.read(context), c = store.characterById(widget.charId);
    if (v == null || v <= 0 || v > 100000 || c == null) {
      setState(() => _hint = '가격을 억 단위 숫자로 적어 주세요. 예: 12.5');
      return;
    }
    savePrice(store, c, widget.u, (v * 100000000).round(), DateTime.now());
    Navigator.pop(context);
    saySnack('오늘 날짜로 적었어요');
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.u;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
          child: Row(spacing: 12, children: [
            ItemBox(widget.icon, grade: u.grade),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
                KeepWords(u.name, style: mapleText(19, _w7, Ui.text)),
                Text('${u.star > 0 ? '${u.star}성 · ' : ''}${u.from.slot}', style: mapleText(13, _w6, Ui.subtext)),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: KeepWords('넥슨은 옥션 시세를 안 줘요. 시세 사이트를 열고 가격을 복사해 돌아오면 물어보고 채워요. 적은 날짜도 같이 남아요.',
              style: mapleText(13, _w5, Ui.subtext)),
        ),
        WideButton('핑크빈지지에서 보기', onTap: _open),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 4, 16, 4),
          decoration: BoxDecoration(color: Ui.field, borderRadius: BorderRadius.circular(16)),
          child: Row(spacing: 8, children: [
            Expanded(
              child: SizedBox(
                height: 50,
                child: TextField(
                  controller: _text,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9.,]'))],
                  textAlignVertical: TextAlignVertical.center,
                  decoration: InputDecoration(
                    isCollapsed: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 13),
                    hintText: '12.5',
                    hintStyle: mapleText(16, FontWeight.w400, Ui.subtext),
                  ),
                  style: mapleText(16, FontWeight.w400, Ui.text),
                  onSubmitted: (_) => _save(),
                ),
              ),
            ),
            Text('억', style: mapleText(15, _w7, Ui.text)),
          ]),
        ),
        if (_hint != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: KeepWords(_hint!, style: mapleText(13, _w6, Ui.accent)),
          ),
        const SizedBox(height: 12),
        WideButton('이 가격으로 적기', ink: true, onTap: _save),
      ]),
    );
  }
}

// ── 비슷한 사람들 ──

class PeerSection extends StatelessWidget {
  const PeerSection(this.v, {super.key});

  final SpecView v;

  @override
  Widget build(BuildContext context) {
    if (!v.ready) return const SizedBox.shrink();
    final c = v.c, band = MapleExtra.bandOf(c.level), n = v.peers.length;
    final bins = PeerBins(v.peers, v.power), hot = bins.targets(v.range);
    final top = bins.counts.reduce(math.max), rank = peerRank(v.peers, v.power);
    final day = v.maple?.extra.lastDay(c);
    final spec = v.maple?.specCache[c.id];
    final me22 = c.gear.where((g) => g.star >= 22).length;
    final hexa = spec == null || spec.hexa.isEmpty ? null : spec.hexa.fold(0, (a, h) => a + h.level);
    final f = NumberFormat('#,###');
    String cell(int? v, String unit) => v == null ? '–' : '${f.format(v)}$unit';
    final rows = [
      ('22성 장비', cell(c.gear.isEmpty ? null : me22, '개'), cell(peerMedian([for (final p in v.target) p.stars22]), '개')),
      ('HEXA 코어 레벨 합', cell(hexa, ''), cell(peerMedian([for (final p in v.target) p.hexa]), '')),
      ('유니온', cell(spec?.unionLevel, ''), cell(peerMedian([for (final p in v.target) p.union]), '')),
      ('무릉 최고', cell(spec?.dojangFloor, '층'), cell(peerMedian([for (final p in v.target) p.dojang]), '층')),
    ];
    final headStyle = mapleText(12, _w6, Ui.subtext);
    final line = BoxDecoration(border: Border(top: BorderSide(color: Ui.line)));
    final hotMid = hot.isEmpty ? null : (hot.reduce(math.min) + hot.reduce(math.max) + 1) / 2;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 20),
      SectionHead('비슷한 ${c.job} $n명',
          note: 'Lv.$band~${band + 9}${day == null ? '' : ' · ${dayText(day)}까지'}'),
      MapleCard(padding: const EdgeInsets.all(16), children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('$n명 중 $rank번째', style: LeadText.style),
          Text('전투력이 높은 순으로 위에서 ${(rank / n * 100).ceil().clamp(1, 100)}%예요', style: mapleText(13, _w5, Ui.subtext)),
          const SizedBox(height: 30),
          LayoutBuilder(builder: (context, box) {
            const gap = 3.0;
            final w = (box.maxWidth - gap * 7) / 8;
            Widget label(String t, double center, double height, Color color) => Positioned(
                  left: center - 40,
                  width: 80,
                  bottom: height + 3,
                  child: Text(t, textAlign: TextAlign.center, style: mapleText(11.5, _w8, color)),
                );
            double h(int i) => top == 0 ? 0 : 96 * bins.counts[i] / top;
            final hotTop = hot.isEmpty ? 0.0 : hot.map(h).reduce(math.max);
            return Semantics(
              label: '전투력 분포. 나는 ${n - rank + 1}명보다 세요',
              child: SizedBox(
                height: 96,
                child: Stack(clipBehavior: Clip.none, children: [
                  for (var i = 0; i < 8; i++)
                    Positioned(
                      left: i * (w + gap),
                      width: w,
                      bottom: 0,
                      height: h(i),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: i == bins.me
                              ? Ui.purple
                              : hot.contains(i)
                                  ? Color.lerp(Ui.field, Ui.maple, 0.55)
                                  : Ui.field,
                          borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                        ),
                      ),
                    ),
                  label('나', bins.me * (w + gap) + w / 2, h(bins.me), Ui.purple),
                  if (hotMid != null) label('목표 구간', hotMid * (w + gap) - gap / 2, hotTop, Ui.maple),
                ]),
              ),
            );
          }),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, box) => Padding(
              padding: EdgeInsets.symmetric(horizontal: box.maxWidth * 0.06),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                for (final e in bins.edges) Text(powerText(e), textScaler: TextScaler.noScaling, style: mapleText(11, _w6, Ui.subtext)),
              ]),
            ),
          ),
          const SizedBox(height: 14),
          Table(
            columnWidths: const {0: FlexColumnWidth(), 1: IntrinsicColumnWidth(), 2: IntrinsicColumnWidth()},
            children: [
              TableRow(children: [
                const SizedBox(),
                Text('나', textAlign: TextAlign.right, style: headStyle),
                Padding(
                  padding: const EdgeInsets.only(left: 18, bottom: 6),
                  child: Text('목표 구간 가운데값', textAlign: TextAlign.right, style: headStyle),
                ),
              ]),
              for (final (name, a, b) in rows)
                TableRow(decoration: line, children: [
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Text(name, style: mapleText(14, FontWeight.w400, Ui.text))),
                  Padding(
                      padding: const EdgeInsets.fromLTRB(18, 9, 0, 9),
                      child: Text(a, textAlign: TextAlign.right, style: mapleText(14, _w7, Ui.text))),
                  Padding(
                      padding: const EdgeInsets.fromLTRB(18, 9, 0, 9),
                      child: Text(b, textAlign: TextAlign.right, style: mapleText(14, _w6, Ui.subtext))),
                ]),
            ],
          ),
        ]),
      ]),
    ]);
  }
}

// ── 장비 ──

class GearSection extends StatelessWidget {
  const GearSection(this.v, {super.key});

  final SpecView v;

  Future<void> _load(BuildContext context) async {
    final m = v.maple!;
    await runNexon(context, () => m.equipment(v.c, force: true));
    if (m.equipmentCache.containsKey(v.c.id)) saySnack('장비창을 넥슨에서 받아왔어요');
  }

  Future<void> _detail(BuildContext context, String slot) async {
    final m = v.maple;
    if (m == null || !m.hasKey) return;
    if (!m.equipmentCache.containsKey(v.c.id)) await runNexon(context, () => m.equipment(v.c));
    final item = (m.equipmentCache[v.c.id]?['item_equipment'] as List? ?? [])
        .whereType<Map>()
        .where((i) => i['item_equipment_slot'] == slot)
        .firstOrNull;
    if (item != null && context.mounted) showItemDetail(context, item.cast<String, dynamic>());
  }

  @override
  Widget build(BuildContext context) {
    final c = v.c, m = v.maple;
    if (c.gear.isEmpty) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SizedBox(height: 20),
        const SectionHead('장비'),
        MapleCard(padding: const EdgeInsets.all(16), children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            EmptyText(m != null && m.hasKey ? '아직 장비창을 안 받았어요.' : '넥슨 키를 넣으면 장비창을 그림으로 보여 줘요.'),
            if (m != null && m.hasKey) WideButton('장비 불러오기', icon: LineShape.refresh, onTap: () => _load(context)),
          ]),
        ]),
      ]);
    }
    final hot = {for (final u in v.ups) u.from.slot};
    final by = {for (final g in c.gear) g.slot: g};
    final known = {for (final r in EquipGrid.layout) ...r.whereType<String>()};
    final extra = [for (final k in by.keys) if (!known.contains(k)) k];
    final rows = [
      ...EquipGrid.layout,
      for (var k = 0; k < extra.length; k += 7) extra.sublist(k, math.min(k + 7, extra.length)),
    ];
    final col = charCols(v.store.characters).firstWhere((k) => k.char?.id == c.id);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 20),
      SectionHead('장비', note: hot.isEmpty ? '누르면 잠재가 열려요' : '점이 찍힌 칸에 제안이 있어요'),
      MapleCard(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12), children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 374),
              child: LayoutBuilder(builder: (context, box) {
                const gap = 4.0;
                final w = (box.maxWidth - gap * 6) / 7;
                double at(int n) => n * (w + gap);
                return SizedBox(
                  height: at(rows.length) - gap,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Positioned(
                      left: at(2),
                      top: 0,
                      width: w * 3 + gap * 2,
                      height: w * 4 + gap * 3,
                      child: Container(
                        decoration: BoxDecoration(color: Ui.quest, borderRadius: BorderRadius.circular(14)),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [
                          CharMark(col, size: 64, radius: 20, font: 28),
                          Text(c.name,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: mapleText(13, _w7, Ui.questText)),
                        ]),
                      ),
                    ),
                    for (final (r, row) in rows.indexed)
                      for (final (k, slot) in row.indexed)
                        if (slot != null && slot.isNotEmpty)
                          Positioned(
                            left: at(k),
                            top: at(r),
                            width: w,
                            height: w,
                            child: _GearCell(slot, by[slot], hot: hot.contains(slot), onTap: () => _detail(context, slot)),
                          ),
                  ]),
                );
              }),
            ),
          ),
        ),
      ]),
    ]);
  }
}

class _GearCell extends StatelessWidget {
  const _GearCell(this.slot, this.item, {required this.hot, required this.onTap});

  final String slot;
  final GearItem? item;
  final bool hot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final i = item;
    if (i == null) {
      return Opacity(
        opacity: 0.5,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: Ui.soft, borderRadius: BorderRadius.circular(10), border: Border.all(color: Ui.line, width: 2)),
          child: Text(slot.replaceAll(' 아이템', ''), textAlign: TextAlign.center, style: mapleText(9, _w5, Ui.subtext)),
        ),
      );
    }
    final shade = Shadow(color: Ui.card, blurRadius: 2);
    return Semantics(
      button: true,
      label: '$slot ${i.name}${i.star > 0 ? ' ${i.star}성' : ''}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Ui.soft,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: gradeColor(gradeRank(i.grade)), width: 2),
              ),
              child: i.icon.isEmpty
                  ? Text(slot.replaceAll(' 아이템', ''), textAlign: TextAlign.center, style: mapleText(9, _w6, Ui.text))
                  : FractionallySizedBox(
                      widthFactor: 0.8,
                      heightFactor: 0.8,
                      child: FittedBox(child: NexonImage(i.icon, size: 32)),
                    ),
            ),
          ),
          if (i.star > 0)
            Positioned(
              left: 4,
              top: 2,
              child: Text('${i.star}', style: mapleText(10, _w8, Ui.text).copyWith(shadows: [shade, shade, shade])),
            ),
          if (hot)
            Positioned(
              right: -3,
              top: -3,
              child: Container(
                width: 11,
                height: 11,
                decoration: BoxDecoration(
                    color: Ui.accent, shape: BoxShape.circle, border: Border.all(color: Ui.card, width: 2)),
              ),
            ),
        ]),
      ),
    );
  }
}

// ── 왜 올랐나 ──

class GrowSection extends StatelessWidget {
  const GrowSection(this.v, {super.key, required this.onBook});

  final SpecView v;

  /// 강화 장부로 (null이면 이미 장부)
  final VoidCallback? onBook;

  @override
  Widget build(BuildContext context) {
    final c = v.c, m = v.maple, now = DateTime.now();
    final since = MapleService.kstDate(now.subtract(const Duration(days: 28)));
    final h = [for (final s in c.history) if (s.combatPower != null && s.date.compareTo(since) >= 0) s];
    final logs = m?.extra.logs ?? const <UpgradeLog>[];
    final ups = whyUps(c, logs, since: since);
    // 그림에 이름을 적는 것: 가장 많이 오른 강화
    final best = ([for (final u in ups) if (u.gain != null) u]..sort((a, b) => b.gain!.compareTo(a.gain!))).firstOrNull;
    final note = h.length < 2
        ? null
        : () {
            final a = DateTime.parse(h.first.date), b = DateTime.parse(h.last.date);
            return '${DateFormat('M월 d일').format(a)} – ${a.month == b.month ? '${b.day}일' : DateFormat('M월 d일').format(b)}';
          }();
    final icons = iconsByName(v.store, m);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 20),
      SectionHead('왜 올랐나', note: note),
      MapleCard(padding: const EdgeInsets.all(16), children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (h.length < 2) ...[
            const EmptyText('전투력 기록이 이틀 넘게 쌓이면 언제 왜 올랐는지 보여 줘요.'),
            if (m != null && m.hasKey)
              WideButton(m.busy.contains(c.id) ? '불러오는 중' : '지난 14일 불러오기',
                  onTap: m.busy.contains(c.id) ? null : () => runNexon(context, () => m.backfill(c))),
          ] else
            PowerChart(h, mark: best == null ? null : (best.date, _short(best.title))),
          for (final (i, u) in ups.take(3).toList().reversed.indexed) ...[
            if (i > 0) Container(height: 1, color: Ui.line),
            LogLine(
              icon: icons[u.item.item] ?? '',
              title: u.title,
              detail: '${dayText(u.date)} · ${u.detail}',
              trailing: u.gain == null ? '' : '+${(u.gain! * 100).toStringAsFixed(1)}%',
              color: Ui.green,
            ),
          ],
          if (ups.isEmpty && h.length >= 2 && m != null && m.hasKey) logState(m, '이 사이에 별이나 등급이 오른 강화 기록이 없어요.'),
          if (onBook != null) LinkRow('강화 기록 전부 보기', onTap: onBook!),
        ]),
      ]),
    ]);
  }

  /// '하의 21성 → 22성' → '하의 22성'
  static String _short(String t) => t.replaceFirstMapped(RegExp(r' \d+성 → (\d+)성'), (m) => ' ${m[1]}성');
}

/// 강화 기록을 받는 중이거나 못 받았을 때의 글
Widget logState(MapleService m, String empty) {
  final x = m.extra, p = x.logProgress;
  return EmptyText(x.logsLoading
      ? '강화 기록 받는 중${p == null ? '' : ' ${p.$1}/${p.$2}'}'
      : x.logError ?? empty);
}

/// 아이템 이름 → 그림 (내 장비, 없으면 표본에서 모은 것)
Map<String, String> iconsByName(AppStore store, MapleService? m) => {
      ...?m?.extra.icons,
      for (final c in store.characters)
        for (final g in c.gear)
          if (g.icon.isNotEmpty) g.name: g.icon,
    };

/// 그림 40 · 제목 · 아랫줄 · 오른쪽 값
class LogLine extends StatelessWidget {
  const LogLine({super.key, required this.icon, required this.title, required this.detail, required this.trailing, required this.color, this.font = 14});

  final String icon, title, detail, trailing;
  final Color color;
  final double font;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(spacing: 10, children: [
          SizedBox(width: 44, child: Align(alignment: Alignment.centerLeft, child: ItemBox(icon, size: 40))),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              KeepWords(title, style: mapleText(14, _w6, Ui.text)),
              KeepWords(detail, style: mapleText(13, _w5, Ui.subtext)),
            ]),
          ),
          Text(trailing, style: mapleText(font, _w7, color)),
        ]),
      );
}

/// 전투력 선 (시안의 340×150 그림, 좁으면 줄여서)
class PowerChart extends StatelessWidget {
  const PowerChart(this.history, {super.key, this.mark});

  /// 두 개 이상
  final List<MapleSnapshot> history;

  /// (날짜, 이름)
  final (String, String)? mark;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '전투력이 ${powerText(history.first.combatPower!)}에서 ${powerText(history.last.combatPower!)}으로',
        child: SizedBox(
          height: 150,
          child: CustomPaint(painter: _ChartPainter(history, mark, Ui.purple, Ui.line, Ui.text, Ui.subtext)),
        ),
      );
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.h, this.mark, this.line, this.base, this.text, this.sub);

  final List<MapleSnapshot> h;
  final (String, String)? mark;
  final Color line, base, text, sub;

  @override
  void paint(Canvas canvas, Size size) {
    const w = 340.0, ht = 150.0;
    final k = math.min(size.width / w, size.height / ht);
    canvas
      ..translate((size.width - w * k) / 2, (size.height - ht * k) / 2)
      ..scale(k);
    final first = DateTime.parse(h.first.date), days = math.max(1, DateTime.parse(h.last.date).difference(first).inDays);
    final values = [for (final s in h) s.combatPower!];
    final lo = values.reduce(math.min), hi = values.reduce(math.max);
    double x(String d) => 16 + DateTime.parse(d).difference(first).inDays / days * (w - 32);
    double y(num v) => hi == lo ? 75 : 112 - (v - lo) / (hi - lo) * 74;
    canvas.drawLine(const Offset(16, 126), const Offset(324, 126), Paint()..color = base);
    final pts = [for (final s in h) Offset(x(s.date), y(s.combatPower!))];
    canvas.drawPath(
      Path()..addPolygon(pts, false),
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );
    final dot = Paint()..color = line;
    canvas.drawCircle(pts.last, 4.5, dot);
    // SVG 글자처럼 밑줄 기준으로 놓는다. align: 0 왼쪽 · 0.5 가운데 · 1 오른쪽
    void put(String t, Offset at, double align, FontWeight weight, Color color) {
      final p = TextPainter(
        text: TextSpan(text: t, style: mapleText(12, weight, color, height: 1).copyWith(fontFamily: 'Pretendard')),
        textDirection: TextDirection.ltr,
      )..layout();
      p.paint(canvas, Offset(at.dx - p.width * align, at.dy - p.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    }

    final m = mark;
    if (m != null) {
      final i = h.indexWhere((s) => s.date.compareTo(m.$1) >= 0);
      if (i > 0) {
        final at = pts[i];
        canvas.drawCircle(at, 4.5, dot);
        if (at.dx > 90 && at.dx < 240) put(m.$2, at.translate(0, -12), 0.5, _w7, text);
      }
    }
    put(powerText(h.first.combatPower!), pts.first.translate(0, -10), 0, _w6, sub);
    put(powerText(h.last.combatPower!), pts.last.translate(0, -10), 1, _w7, text);
  }

  @override
  bool shouldRepaint(_ChartPainter old) => old.h != h || old.mark != mark || old.line != line;
}
