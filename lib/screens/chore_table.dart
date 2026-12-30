import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_store.dart';
import '../data/capture.dart' show captureMessenger;
import '../data/store_scope.dart';
import '../maple/chore_rows.dart';
import '../maple/maple_service.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../ui/line_icon.dart';
import '../widgets/game_widgets.dart';
import '../widgets/maple_widgets.dart';
import '../widgets/undo.dart';

/// 메이플 숙제: 캐릭터를 한 표에 모은다. 크기·간격·문구의 정본은 메이플 탭 시안(2026-12-30).
/// 규칙(묶음·등급·새로 들어온 것)은 `lib/maple/chore_rows.dart`, 자료 받기는 [MapleService.prepareChores].

/// 시안의 글자: 줄 높이 1.5, 자간 -0.15
TextStyle mapleText(double size, FontWeight weight, Color color, {double height = 1.5, double spacing = -0.15}) =>
    TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: spacing,
      leadingDistribution: TextLeadingDistribution.even,
      fontFeatures: Ui.tabular,
    );

/// 낱말 가운데서 줄이 바뀌지 않는 글 (한글은 원래 글자마다 줄이 바뀔 수 있어서, 글자 사이에 폭 없는 이음 글자를 넣는다)
class KeepWords extends StatelessWidget {
  const KeepWords(this.text, {super.key, required this.style, this.textAlign});

  final String text;
  final TextStyle style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) => Text(
        text.replaceAllMapped(RegExp(r'(?<=\S)(?=\S)'), (_) => '\u2060'),
        semanticsLabel: text,
        textAlign: textAlign,
        style: style,
      );
}

const _w5 = FontWeight.w500, _w6 = FontWeight.w600, _w7 = FontWeight.w700, _w8 = FontWeight.w800;
const _gold = Ui.questGold, _onGold = Color(0xFF1E1830);

/// 캐릭터 색 (순서대로)
const _charColors = [0xFFF4C25B, 0xFFB8A6FF, 0xFF8FD0B0, 0xFFF0A58F, 0xFF9CC4F0, 0xFFE3A6D0, 0xFFC9CF7A, 0xFFD2B48C];

/// 캐릭터마다 한 글자: 첫 글자, 겹치면 끝 글자, 그것도 겹치면 가운데에서
List<String> charMarks(List<String> names) {
  final used = <String>{}, out = <String>[];
  for (final n in names) {
    final l = n.characters.toList();
    if (l.isEmpty) {
      out.add('?');
      continue;
    }
    final mark = [l.first, l.last, ...l].firstWhere((x) => !used.contains(x), orElse: () => l.first);
    used.add(mark);
    out.add(mark);
  }
  return out;
}

/// 표의 한 열. [char]가 null이면 캐릭터 없이 쓰는 '공통'
class _Col {
  const _Col(this.name, this.mark, this.color, this.char);

  final String name;
  final String mark;
  final Color color;
  final MapleCharacter? char;
}

List<_Col> _colsOf(List<MapleCharacter> chars) {
  if (chars.isEmpty) return const [_Col('공통', '공', Color(0xFFF4C25B), null)];
  final marks = charMarks([for (final c in chars) c.name]);
  return [
    for (final (i, c) in chars.indexed) _Col(c.name, marks[i], Color(_charColors[i % _charColors.length]), c),
  ];
}

// ── 시각 ──

/// 초기화 시각을 말로: '오늘 밤 0시' '내일 6시' '수요일 밤 0시'
String resetLabel(DateTime reset, DateTime now) {
  final midnight = reset.hour == 0;
  // 0시는 그 전날 밤이라고 부른다
  final day = midnight ? DateTime(reset.year, reset.month, reset.day - 1) : DateTime(reset.year, reset.month, reset.day);
  final d = DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final name = d == 0 ? '오늘' : (d == 1 ? '내일' : '${weekdayNames[day.weekday - 1]}요일');
  return midnight ? '$name 밤 0시' : '$name ${reset.hour}시';
}

String _leftTime(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  return h == 0 ? '$m분' : (m == 0 ? '$h시간' : '$h시간 $m분');
}

/// 받은 시각: 오늘이면 '20:31에 받은 자료', 아니면 '이틀 전 자료'
String receivedLabel(DateTime at, DateTime now) {
  final d = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
  return switch (d) {
    <= 0 => '${DateFormat('HH:mm').format(at)}에 받은 자료',
    1 => '어제 자료',
    2 => '이틀 전 자료',
    _ => '$d일 전 자료',
  };
}

// ── 작은 부품 ──

class _Avatar extends StatelessWidget {
  const _Avatar(this.col);

  final _Col col;

  @override
  Widget build(BuildContext context) => Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: col.color, borderRadius: BorderRadius.circular(10)),
        child: Text(col.mark, style: mapleText(14, _w8, _onGold)),
      );
}

/// 카드 바깥 위 제목 (왼쪽 굵게, 오른쪽 설명이나 단추)
class _SectionHead extends StatelessWidget {
  const _SectionHead(this.title, {this.note, this.action, this.onAction});

  final String title;
  final String? note;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(title, style: mapleText(14, _w7, Ui.text)),
            if (note != null)
              Flexible(child: Text(note!, textAlign: TextAlign.right, style: mapleText(14, _w7, Ui.subtext))),
            if (action != null)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onAction,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: Text(action!, style: mapleText(13, _w6, Ui.subtext)),
                ),
              ),
          ],
        ),
      );
}

class _Card extends StatelessWidget {
  const _Card({required this.padding, required this.children});

  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
        color: Ui.card,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: padding,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, w) in children.indexed) ...[
              if (i > 0) Container(height: 1, color: Ui.line),
              w,
            ],
          ]),
        ),
      );
}

/// 꼭 | 틈나면 | 안 봄
class _TierPicker extends StatelessWidget {
  const _TierPicker({required this.value, required this.onChanged});

  final ChoreTier value;
  final ValueChanged<ChoreTier> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Ui.field, borderRadius: BorderRadius.circular(12)),
        child: Row(spacing: 3, children: [
          for (final t in ChoreTier.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: t == value,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(t),
                  child: Container(
                    height: 38,
                    alignment: Alignment.center,
                    decoration: t == value
                        ? BoxDecoration(
                            color: Ui.card,
                            borderRadius: BorderRadius.circular(9),
                            boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))],
                          )
                        : null,
                    child: Text(t.label, style: mapleText(13.5, _w6, t == value ? Ui.text : Ui.subtext)),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// 시안의 동그라미 체크 (26, 누르는 자리 44)
class _Check extends StatelessWidget {
  const _Check({required this.on, required this.label, required this.onTap, this.gold = false});

  final bool on, gold;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fill = gold ? _gold : Ui.text;
    return Semantics(
      button: true,
      checked: on,
      label: label,
      child: InkResponse(
        radius: 22,
        onTap: onTap,
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? fill : fill.withValues(alpha: 0),
                border: Border.all(color: on || gold ? fill : Ui.ring, width: 2),
              ),
              child: on ? LineIcon(LineShape.check, size: 15, color: gold ? _onGold : Ui.onText) : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _WideButton extends StatelessWidget {
  const _WideButton(this.text, {required this.onTap, this.ink = false});

  final String text;
  final VoidCallback onTap;
  final bool ink;

  @override
  Widget build(BuildContext context) => Material(
        color: ink ? Ui.text : Ui.field,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Center(child: Text(text, style: mapleText(15, _w7, ink ? Ui.onText : Ui.text))),
          ),
        ),
      );
}

/// 점선 동그라미 (자료가 오래돼서 했는지 모르는 칸)
class _DashedRing extends CustomPainter {
  const _DashedRing(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(1, 1, size.width - 2, size.height - 2);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    const n = 11;
    for (var i = 0; i < n; i++) {
      canvas.drawArc(r, i * 2 * math.pi / n, math.pi / n * 1.15, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedRing old) => old.color != color;
}

void _say(String text) => captureMessenger.currentState
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));

// ── 숙제 ──

/// 숙제 칸 전체 (제목 줄 아래부터). [onSort]는 '가져올 숙제 정하기', [onEvents]는 일정 칸으로
class ChoreTab extends StatefulWidget {
  const ChoreTab({super.key, required this.onSort, required this.onEvents, this.tableOnly = false, this.clock});

  final VoidCallback onSort;
  final VoidCallback onEvents;

  /// 제목과 표만 (PC에서 정리 화면 옆에)
  final bool tableOnly;
  final DateTime Function()? clock;

  @override
  State<ChoreTab> createState() => _ChoreTabState();
}

class _ChoreTabState extends State<ChoreTab> {
  static const _eventKey = 'nx_event_done';

  bool _started = false, _later = false;
  Set<String> _eventsDone = {};
  Timer? _tick;

  DateTime get _now => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    // 남은 시간 글과 초기화
    _tick = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _eventsDone = (p.getStringList(_eventKey) ?? []).toSet());
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _toggleEvent(NexonEvent e) {
    setState(() => _eventsDone.contains(e.id) ? _eventsDone.remove(e.id) : _eventsDone.add(e.id));
    final alive = {for (final x in MapleScope.of(context)?.events ?? const <NexonEvent>[]) x.id};
    SharedPreferences.getInstance()
        .then((p) => p.setStringList(_eventKey, _eventsDone.where((id) => alive.contains(id)).toList()));
  }

  @override
  Widget build(BuildContext context) {
    final maple = MapleScope.of(context);
    if (!_started && maple != null) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        maple.prepareChores();
        if (maple.hasKey) maple.loadEvents().then((_) {}, onError: (_) {});
      });
    }
    final store = StoreScope.of(context);
    final now = _now;
    final g = store.findMapleGame();
    final chars = store.characters;
    final cols = _colsOf(chars);
    final rows = g == null ? const <ChoreRow>[] : _rows(g, chars);
    final must = [for (final r in rows) if (r.tier == ChoreTier.must) r];
    final later = [for (final r in rows) if (r.tier == ChoreTier.later) r];
    final common = g == null || chars.isEmpty ? const <Chore>[] : commonChores(g, chars);
    final stale = maple != null && !maple.choresLoading && maple.choresStale(now);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _lead(g, must, now),
      if (stale && !widget.tableOnly) ...[
        _StaleBar(at: maple.choresReceivedAt!, onReload: () async {
          await maple.prepareChores(force: true);
          if (!maple.choresStale(_now)) _say('방금 자료로 바꿨어요');
        }),
        const SizedBox(height: 12),
      ],
      if (g == null || (must.isEmpty && later.isEmpty))
        _empty(store, rows.isNotEmpty)
      else
        _Table(
          game: g,
          cols: cols,
          must: must,
          later: later,
          showLater: _later,
          onLater: () => setState(() => _later = !_later),
          now: now,
          unsure: stale,
        ),
      if (!widget.tableOnly) ...[
        if (common.isNotEmpty) _commonSection(store, g!, common, now),
        if (maple != null) ..._errors(maple, chars),
        if (g != null && maple != null) ..._newSection(store, maple, g, now),
        if (maple != null) ..._endingEvents(maple, now),
        const SizedBox(height: 14),
        _sortLink(maple, rows, g, chars),
        if (maple != null && maple.hasKey) const NexonNote(),
      ],
    ]);
  }

  static List<ChoreRow> _rows(Game g, List<MapleCharacter> chars) {
    if (chars.isNotEmpty) return buildChoreRows(g, chars);
    // 캐릭터 없이 쓸 때: 공통 숙제를 한 열로
    final solo = MapleCharacter(id: '', name: '공통', ocid: '');
    final copy = Game(id: g.id, name: g.name, choreTiers: g.choreTiers, chores: [
      for (final c in g.chores)
        if (!c.isBoss) Chore(id: c.id, title: c.title, period: c.period, lastDone: c.lastDone, charName: '공통'),
    ]);
    final real = {for (final c in g.chores) c.id: c};
    final rows = buildChoreRows(copy, [solo]);
    for (final r in rows) {
      r.cells.updateAll((_, l) => [for (final c in l) real[c.id]!]);
    }
    return rows;
  }

  Widget _lead(Game? g, List<ChoreRow> must, DateTime now) {
    int left(ChorePeriod p) => g == null
        ? 0
        : must
            .where((r) => r.period == p)
            .fold(0, (a, r) => a + r.cells.values.where((l) => l.any((c) => !g.isChoreDone(c, now))).length);
    final d = left(ChorePeriod.daily), w = left(ChorePeriod.weekly);
    final base = g ?? Game(id: '', name: '', resetHour: 0, weeklyResetWeekday: DateTime.thursday);
    final daily = _next(base, ChorePeriod.daily, now), weekly = _next(base, ChorePeriod.weekly, now);
    final same = daily == weekly;
    final n = same ? d + w : d;
    final boss = g?.chores.where((c) => c.isBoss && !g.isMonthly(c)).toList() ?? [];
    final bossLeft = boss.where((c) => !g!.isChoreDone(c, now)).length;
    final time = _leftTime(daily.difference(now));
    final bossText = boss.isEmpty ? '' : (bossLeft == 0 ? '보스는 다 잡았어요.' : '보스는 $bossLeft마리 남았어요.');
    final sub = same
        ? '일일이랑 주간이 같이 초기화돼요. $time ${bossText.isEmpty ? '남았어요.' : '남았고 $bossText'}'
        : '$time 남았어요.${w > 0 ? ' 이번 주 것은 $w칸이고 ${resetLabel(weekly, now)}까지예요.' : ''}${bossText.isEmpty ? '' : ' $bossText'}';
    final big = mapleText(20, _w8, Ui.text, height: 1.3, spacing: -0.5);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text.rich(
          TextSpan(children: [
            if (n > 0) ...[
              TextSpan(text: '${resetLabel(daily, now)}까지 '),
              TextSpan(text: '$n칸', style: TextStyle(color: Ui.accent)),
            ] else
              TextSpan(text: same || w == 0 ? '꼭 할 것은 다 했어요' : '오늘 할 것은 다 했어요'),
          ]),
          style: big,
        ),
        const SizedBox(height: 3),
        KeepWords(sub, style: mapleText(13, _w5, Ui.subtext)),
      ]),
    );
  }

  Widget _empty(AppStore store, bool hidden) => _Card(padding: const EdgeInsets.all(16), children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Text(hidden ? '표에 올린 숙제가 없어요.' : '아직 숙제가 없어요.',
                textAlign: TextAlign.center, style: mapleText(14, FontWeight.w400, Ui.subtext)),
          ),
          _WideButton('숙제 직접 적기', onTap: () => showChoreEditor(context, store.mapleGame())),
        ]),
      ]);

  /// 캐릭터를 안 정한 숙제 (한 번 체크하면 끝)
  Widget _commonSection(AppStore store, Game g, List<Chore> list, DateTime now) => Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _SectionHead('모든 캐릭터 공통', action: '캐릭터별로 나누기', onAction: () => splitCommonChores(context, g, list)),
          _Card(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), children: [
            for (final c in list)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPress: () => showChoreEditor(context, g, existing: c),
                onSecondaryTap: () => showChoreEditor(context, g, existing: c),
                child: _eventLine(
                  c.title,
                  c.period == ChorePeriod.daily ? '매일' : '이번 주',
                  _Check(
                    on: g.isChoreDone(c, now),
                    gold: true,
                    label: c.title,
                    onTap: () => runWithUndo(store, c.title, () => store.toggleChore(g, c)),
                  ),
                ),
              ),
          ]),
        ]),
      );

  /// 게임 기록을 못 받은 캐릭터
  List<Widget> _errors(MapleService m, List<MapleCharacter> chars) {
    final by = <String, List<String>>{};
    for (final c in chars) {
      if (m.schedulerError[c.id] case final e?) (by[e] ??= []).add(c.name);
    }
    return [
      for (final e in by.entries)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: KeepWords('${e.value.join(', ')}: ${e.key}', style: mapleText(12.5, _w5, Ui.subtext)),
        ),
    ];
  }

  List<Widget> _newSection(AppStore store, MapleService m, Game g, DateTime now) {
    final list = m.newChores(now);
    if (list.isEmpty) return const [];
    return [
      const SizedBox(height: 20),
      const _SectionHead('새로 들어온 것', note: '고르기 전에는 표에 안 넣어요'),
      _Card(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), children: [
        for (final n in list)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(n.name, style: mapleText(15, _w6, Ui.text)),
              KeepWords(n.why, style: mapleText(13, _w5, Ui.subtext)),
              _TierPicker(
                value: n.suggest,
                onChanged: (t) => runWithUndo(store, '${n.name}: ${t.label}', () {
                  chooseNew(g, n, t);
                  m.fillChores(g);
                  store.commit();
                }),
              ),
            ]),
          ),
      ]),
    ];
  }

  Widget _eventLine(String title, String meta, Widget check) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(spacing: 12, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: mapleText(14.5, _w6, Ui.text, height: 1.3)),
                Text(meta, style: mapleText(13, _w5, Ui.subtext)),
              ]),
            ),
            check,
          ]),
        ),
      );

  List<Widget> _endingEvents(MapleService m, DateTime now) {
    final list = m.othersEndingOn(now);
    if (list.isEmpty) return const [];
    return [
      const SizedBox(height: 20),
      _SectionHead('오늘 끝나는 이벤트', action: '일정에서 보기', onAction: widget.onEvents),
      _Card(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), children: [
        for (final e in list)
          _eventLine(
            e.title,
            '${DateFormat('HH:mm').format(e.end!)}까지',
            _Check(on: _eventsDone.contains(e.id), label: e.title, onTap: () => _toggleEvent(e)),
          ),
      ]),
    ];
  }

  Widget _sortLink(MapleService? m, List<ChoreRow> rows, Game? g, List<MapleCharacter> chars) {
    final all = g == null || m == null ? const <ChoreRow>[] : buildChoreRows(g, chars, states: m.schedulerCache);
    final raw = all.fold(0, (a, r) => a + r.registered);
    final hid = all.where((r) => r.tier == ChoreTier.hidden).fold(0, (a, r) => a + r.registered);
    return LinkRow(
      raw == 0
          ? '숙제 더하거나 빼기'
          : hid == 0
              ? '넥슨에서 온 $raw줄을 다 보이게 했어요. 다시 정하기'
              : '넥슨에서 온 $raw줄 중 $hid줄은 안 보이게 했어요. 다시 정하기',
      onTap: widget.onSort,
    );
  }
}

DateTime _next(Game g, ChorePeriod p, DateTime now) {
  final s = g.periodStart(p, now);
  return DateTime(s.year, s.month, s.day + (p == ChorePeriod.daily ? 1 : 7), g.resetHour);
}

/// 넥슨 자료를 쓰는 화면 맨 아래에 적는 출처 (넥슨 Open API 약관)
class NexonNote extends StatelessWidget {
  const NexonNote({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 0),
        child: Text('Data based on NEXON Open API',
            textAlign: TextAlign.center, style: mapleText(12.5, _w5, Ui.subtext)),
      );
}

/// 회색 글 + 오른쪽 꺾쇠 한 줄
class LinkRow extends StatelessWidget {
  const LinkRow(this.text, {super.key, required this.onTap, this.back = false});

  final String text;
  final VoidCallback onTap;

  /// 왼쪽에 뒤로 화살표
  final bool back;

  @override
  Widget build(BuildContext context) {
    final label = Text(text, style: mapleText(13.5, _w6, Ui.subtext));
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: back ? MainAxisSize.min : MainAxisSize.max,
            spacing: 10,
            children: back
                ? [LineIcon(LineShape.back, size: 16, color: Ui.subtext), label]
                : [Expanded(child: label), LineIcon(LineShape.chevron, size: 16, color: Ui.subtext)],
          ),
        ),
      ),
    );
  }
}

class _StaleBar extends StatelessWidget {
  const _StaleBar({required this.at, required this.onReload});

  final DateTime at;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: Ui.accentSoft, borderRadius: BorderRadius.circular(16)),
        child: Row(spacing: 10, children: [
          Expanded(
            child: KeepWords(
              '${DateFormat('M월 d일 HH:mm').format(at)}에 받은 자료예요. 그 뒤에 한 건 빈칸으로 보일 수 있어요.',
              style: mapleText(13.5, _w5, Ui.text, height: 1.45),
            ),
          ),
          Material(
            color: Ui.card,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onReload,
              child: Container(
                height: 36,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('다시 받기', style: mapleText(13, _w7, Ui.text)),
              ),
            ),
          ),
        ]),
      );
}

// ── 표 ──

class _Table extends StatelessWidget {
  const _Table({
    required this.game,
    required this.cols,
    required this.must,
    required this.later,
    required this.showLater,
    required this.onLater,
    required this.now,
    required this.unsure,
  });

  final Game game;
  final List<_Col> cols;
  final List<ChoreRow> must, later;
  final bool showLater;
  final VoidCallback onLater;
  final DateTime now;

  /// 받은 자료가 오래돼서 빈칸이 '안 함'인지 모르는지
  final bool unsure;

  int _left(List<ChoreRow> l, [String? name]) => l.fold(
      0,
      (a, r) =>
          a +
          r.cells.entries
              .where((e) => (name == null || e.key == name) && e.value.any((c) => !game.isChoreDone(c, now)))
              .length);

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        // 글자를 크게 쓰는 기기에서는 줄도 같이 키운다
        final scale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0);
        final wide = box.maxWidth >= 560;
        final inner = box.maxWidth - 20;
        // 넓으면 92씩, 캐릭터가 많아 이름 자리가 모자라면 48까지 좁힌다
        final cellW = wide ? ((inner - 210) / math.max(1, cols.length)).clamp(48.0, 92.0) : 48.0;
        const minName = 96.0;
        // 여섯 명부터는 칸을 줄이지 않고 이름만 세워 둔 채 옆으로 민다
        final scroll = inner - cellW * cols.length < minName;
        final nameW = scroll ? 116.0 : inner - cellW * cols.length;

        final d = _next(game, ChorePeriod.daily, now), w = _next(game, ChorePeriod.weekly, now);
        final names = <Widget>[], cells = <Widget>[];
        void line(double h, Widget name, Widget row, {bool top = false}) {
          final border = top ? BoxDecoration(border: Border(top: BorderSide(color: Ui.line))) : null;
          names.add(Container(height: h, width: nameW, decoration: border, child: name));
          cells.add(Container(height: h, width: cellW * cols.length, decoration: border, child: row));
        }

        void group(String title, List<ChoreRow> rows, {bool hot = false}) {
          if (rows.isEmpty) return;
          line(
            33.625 * scale,
            // 옆으로 밀 때도 제목은 칸을 넘어 한 줄로
            OverflowBox(
              alignment: Alignment.bottomLeft,
              maxWidth: inner,
              child: Container(
                alignment: Alignment.bottomLeft,
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(title,
                    maxLines: 1, style: mapleText(12.5, _w7, hot ? Ui.accent : Ui.subtext, height: 1.25)),
              ),
            ),
            const SizedBox.shrink(),
          );
          for (final r in rows) {
            line(
              49 * scale,
              _Name(r, inline: wide && nameW >= 200, onEdit: () => showRowChores(context, game, r)),
              Row(children: [for (final c in cols) SizedBox(width: cellW, child: _Cell(this, r, c))]),
              top: true,
            );
          }
        }

        line(
          65.25 * scale,
          const SizedBox.shrink(),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final c in cols)
              SizedBox(
                width: cellW,
                child: Tooltip(
                  message: c.name,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(children: [
                      _Avatar(c),
                      const SizedBox(height: 4),
                      Text(_left(must, c.name) == 0 ? '끝' : '${_left(must, c.name)}칸',
                          style: mapleText(11.5, _w6, Ui.subtext)),
                    ]),
                  ),
                ),
              ),
          ]),
        );
        group('매일', [for (final r in must) if (r.period == ChorePeriod.daily) r]);
        group('이번 주 · ${resetLabel(w, now)}까지', [for (final r in must) if (r.period == ChorePeriod.weekly) r],
            hot: d == w);
        if (showLater) group('틈나면', later);

        final cellCol = Column(crossAxisAlignment: CrossAxisAlignment.start, children: cells);
        return Material(
          color: Ui.card,
          borderRadius: BorderRadius.circular(20),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // 제목이 칸 쪽으로 넘어갈 수 있게 이름 쪽을 나중에 그리지 않고 칸 밑에 둔다
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: names),
                Expanded(
                  child: scroll
                      ? SingleChildScrollView(
                          key: const PageStorageKey('chore-cols'), scrollDirection: Axis.horizontal, child: cellCol)
                      : cellCol,
                ),
              ]),
              if (later.isNotEmpty)
                Semantics(
                  button: true,
                  expanded: showLater,
                  child: InkWell(
                    onTap: onLater,
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      padding: const EdgeInsets.only(right: 10),
                      decoration: BoxDecoration(border: Border(top: BorderSide(color: Ui.line))),
                      child: Row(spacing: 8, children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: showLater
                                  ? const [TextSpan(text: '틈나면 할 것 접기')]
                                  : [
                                      const TextSpan(text: '틈나면 할 것 '),
                                      TextSpan(
                                          text: '${_left(later)}칸',
                                          style: TextStyle(color: Ui.text, fontWeight: _w7)),
                                    ],
                            ),
                            style: mapleText(14, _w6, Ui.subtext),
                          ),
                        ),
                        AnimatedRotation(
                          turns: showLater ? 0.25 : 0,
                          duration: const Duration(milliseconds: 150),
                          child: LineIcon(LineShape.chevron, size: 18, color: Ui.subtext),
                        ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        );
      });
}

class _Name extends StatelessWidget {
  const _Name(this.row, {required this.inline, required this.onEdit});

  final ChoreRow row;

  /// PC: 작은 글을 이름 옆에
  final bool inline;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final style = mapleText(14.5, _w6, Ui.text, height: 1.25);
    final small = row.grouped ? (row.bundle?.unit ?? '남은 수') : null;
    final smallStyle = mapleText(11.5, _w6, Ui.subtext, height: 1.25);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: onEdit,
      onSecondaryTap: onEdit,
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: inline
              ? Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                  Flexible(child: Text(row.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: style)),
                  if (small != null) Text(small, style: smallStyle),
                ])
              : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 1, children: [
                  Text(row.name, maxLines: small == null ? 2 : 1, overflow: TextOverflow.ellipsis, style: style),
                  if (small != null) Text(small, maxLines: 1, style: smallStyle),
                ]),
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.t, this.row, this.col);

  final _Table t;
  final ChoreRow row;
  final _Col col;

  @override
  Widget build(BuildContext context) {
    final list = row.cells[col.name] ?? const <Chore>[];
    if (list.isEmpty) {
      return Center(child: Text('–', semanticsLabel: '해당 없음', style: mapleText(13, _w6, Ui.ring)));
    }
    final done = list.where((c) => t.game.isChoreDone(c, t.now)).length, all = list.length;
    final full = done == all, part = done > 0 && !full, unknown = t.unsure && done == 0;
    final store = StoreScope.read(context);
    return Semantics(
      button: true,
      label: '${col.name} ${row.name} ${all > 1 ? '$all개 중 $done개 함' : full ? '함' : '안 함'}',
      excludeSemantics: true,
      child: InkResponse(
        radius: 24,
        onTap: () {
          if (all > 1 && !full) {
            showBundleSheet(context, t.game, row, col.name, col.char);
          } else {
            runWithUndo(store, '${col.name} ${row.name}', () => setChores(store, t.game, list, !full));
          }
        },
        child: Center(
          child: CustomPaint(
            foregroundPainter: unknown ? _DashedRing(Ui.ring) : null,
            child: Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: full ? _gold : (part ? Ui.maple.withValues(alpha: 0.14) : null),
                border: unknown ? null : Border.all(color: full ? _gold : (part ? Ui.maple : Ui.ring), width: 2),
              ),
              child: full
                  ? const LineIcon(LineShape.check, size: 15, color: _onGold)
                  : all > 1
                      ? Text('${all - done}',
                          textScaler: TextScaler.noScaling,
                          style: mapleText(11, _w8, unknown ? Ui.subtext : Ui.text, height: 1))
                      : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// 한 칸의 숙제를 모두 끝냄/안 끝냄으로
void setChores(AppStore store, Game g, List<Chore> list, bool done) {
  if (done) {
    store.markDone(g, list);
  } else {
    final now = DateTime.now();
    for (final c in list) {
      if (g.isChoreDone(c, now)) store.toggleChore(g, c);
    }
  }
}

// ── 시트 ──

/// 시안의 시트: 폰은 아래에서, 넓은 화면은 가운데 창
Future<void> _showSheet(BuildContext context, WidgetBuilder builder) {
  const barrier = Color(0x6B0A0A0C);
  Widget handle(BuildContext c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(
          child: Container(
            width: 40,
            height: 5,
            margin: const EdgeInsets.only(top: 4, bottom: 12),
            decoration: BoxDecoration(color: Ui.line, borderRadius: BorderRadius.circular(3)),
          ),
        ),
        Flexible(child: SingleChildScrollView(child: Builder(builder: builder))),
      ]);
  const padding = EdgeInsets.fromLTRB(16, 8, 16, 22);
  if (MediaQuery.sizeOf(context).width >= 720) {
    return showDialog<void>(
      context: context,
      barrierColor: barrier,
      builder: (c) => Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 460, maxHeight: MediaQuery.sizeOf(c).height * 0.84),
          child: Material(
            color: Ui.card,
            borderRadius: BorderRadius.circular(26),
            child: Padding(padding: padding, child: handle(c)),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    barrierColor: barrier,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
    builder: (c) => SafeArea(top: false, child: Padding(padding: padding, child: handle(c))),
  );
}

Widget _sheetHead(String title, String small) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: mapleText(19, _w7, Ui.text)),
        const SizedBox(height: 2),
        Text(small, style: mapleText(13, _w6, Ui.subtext)),
      ]),
    );

/// 묶음 한 칸 안에 든 것을 고르는 시트
Future<void> showBundleSheet(BuildContext context, Game game, ChoreRow row, String name, MapleCharacter? char) {
  final ids = [for (final c in row.cells[name] ?? const <Chore>[]) c.id];
  final gameId = game.id;
  return _showSheet(context, (context) {
    final store = StoreScope.of(context);
    final g = store.gameById(gameId);
    final now = DateTime.now();
    final list = [for (final id in ids) ...?g?.chores.where((c) => c.id == id)];
    if (g == null || list.isEmpty) return const SizedBox.shrink();
    String? icon(ChoreContent x) => x.region == null || char == null
        ? null
        : char.symbols.where((s) => squashHas(s.region, x.region!)).firstOrNull?.icon;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sheetHead(row.name, '$name · ${list.length}개 중 ${list.where((c) => g.isChoreDone(c, now)).length}개 했어요'),
      for (final (i, c) in list.indexed)
        Container(
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: i == 0 ? null : BoxDecoration(border: Border(top: BorderSide(color: Ui.line))),
          child: Row(spacing: 6, children: [
            if (icon(ChoreContent(c.period, c.title)) case final url? when url.isNotEmpty) NexonImage(url, size: 34),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 2),
                child: Text(ChoreContent(c.period, c.title).label, style: mapleText(15.5, _w6, Ui.text)),
              ),
            ),
            _Check(on: g.isChoreDone(c, now), gold: true, label: c.title, onTap: () => store.toggleChore(g, c)),
          ]),
        ),
      const SizedBox(height: 12),
      _WideButton('전부 끝냄', ink: true, onTap: () {
        Navigator.pop(context);
        runWithUndo(store, '$name ${row.name} 끝', () => setChores(store, g, list, true));
      }),
    ]);
  });
}

bool squashHas(String a, String b) => a.replaceAll(' ', '').contains(b.replaceAll(' ', ''));

/// 줄 이름을 길게 누르거나 우클릭: 그 줄의 숙제를 고치거나 지운다
Future<void> showRowChores(BuildContext context, Game game, ChoreRow row) => _showSheet(context, (context) {
      final all = [for (final e in row.cells.entries) for (final c in e.value) (e.key, c)];
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _sheetHead(row.name, '이름을 바꾸거나 지울 숙제를 고르세요'),
        for (final (i, (name, c)) in all.indexed)
          InkWell(
            onTap: () {
              Navigator.pop(context);
              showChoreEditor(context, game, existing: c);
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 58),
              decoration: i == 0 ? null : BoxDecoration(border: Border(top: BorderSide(color: Ui.line))),
              child: Row(spacing: 6, children: [
                Expanded(child: Text(c.title, style: mapleText(15.5, _w6, Ui.text))),
                Text(name, style: mapleText(13, _w6, Ui.subtext)),
              ]),
            ),
          ),
      ]);
    });

/// 공통 숙제를 고른 캐릭터들 것으로 나눈다
Future<void> splitCommonChores(BuildContext context, Game g, List<Chore> common) async {
  final store = StoreScope.read(context);
  final names = {for (final c in store.characters) c.name};
  final chosen = {...names};
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setD) => AlertDialog(
        title: const Text('캐릭터별로 나누기'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('공통 숙제 ${common.length}개를 고른 캐릭터마다 하나씩 만들어요.', style: TextStyle(color: Ui.subtext)),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final n in names)
                  FilterChip(
                    label: Text(n),
                    labelStyle: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600, color: chosen.contains(n) ? Ui.onText : Ui.text),
                    selected: chosen.contains(n),
                    onSelected: (v) => setD(() => v ? chosen.add(n) : chosen.remove(n)),
                  ),
              ]),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('취소')),
          FilledButton(onPressed: chosen.isEmpty ? null : () => Navigator.pop(d, true), child: const Text('나누기')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  runWithUndo(store, '공통 숙제를 ${chosen.length}개 캐릭터로 나눔', () {
    for (final c in common) {
      g.splitChore(c, [for (final n in names) if (chosen.contains(n)) n], newId);
    }
    store.commit();
  });
}

// ── 가져올 숙제 정하기 ──

/// 줄마다 꼭·틈나면·안 봄을 한 번만 고르는 화면의 본문
class ChoreSortBody extends StatelessWidget {
  const ChoreSortBody({super.key, this.clock});

  final DateTime Function()? clock;

  static const _titles = ['꼭 하는 것', '틈나면 하는 것', '안 보는 것'];
  static const _notes = ['표와 알림에 나와요', '표 아래에 접혀 있어요', '어디에도 안 나와요'];

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), maple = MapleScope.of(context);
    final now = (clock ?? DateTime.now)();
    final g = store.findMapleGame(), chars = store.characters;
    final rows = g == null
        ? const <ChoreRow>[]
        : chars.isEmpty
            ? _ChoreTabState._rows(g, chars)
            : buildChoreRows(g, chars, states: maple?.schedulerCache ?? const {});
    final raw = rows.fold(0, (a, r) => a + r.registered);
    final n = rows.where((r) => r.tier == ChoreTier.must).fold(0, (a, r) => a + r.cells.length);
    final history = maple?.choreHistory ?? const {};
    final em = TextStyle(color: Ui.accent);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text.rich(
            TextSpan(
              children: raw == 0
                  ? [const TextSpan(text: '표에 '), TextSpan(text: '$n칸', style: em)]
                  : [TextSpan(text: '$raw줄을 '), TextSpan(text: '$n칸', style: em), const TextSpan(text: '으로')],
            ),
            style: mapleText(20, _w8, Ui.text, height: 1.3, spacing: -0.5),
          ),
          const SizedBox(height: 3),
          KeepWords(
            history.isEmpty
                ? '줄마다 한 번만 고르면 되고, 모든 캐릭터에 같이 적용돼요.'
                : '지난 14일 게임 스케줄러 기록을 보고 먼저 골라 뒀어요. 틀린 것만 바꾸면 되고, 모든 캐릭터에 같이 적용돼요.',
            style: mapleText(13, _w5, Ui.subtext),
          ),
        ]),
      ),
      for (final (i, t) in ChoreTier.values.indexed)
        if (rows.any((r) => r.tier == t)) ...[
          const SizedBox(height: 20),
          _SectionHead(_titles[i], note: _notes[i]),
          _Card(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2), children: [
            for (final r in rows)
              if (r.tier == t) _SortRow(g!, r, chars, inHistory(r, history) ? rowHistory(g, r, history, now) : null),
          ]),
        ],
      const SizedBox(height: 20),
      _WideButton('숙제 직접 적기', onTap: () => showChoreEditor(context, store.mapleGame())),
    ]);
  }
}

class _SortRow extends StatelessWidget {
  const _SortRow(this.g, this.r, this.chars, this.history);

  final Game g;
  final ChoreRow r;
  final List<MapleCharacter> chars;
  final RowHistory? history;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.read(context), maple = MapleScope.of(context);
    final h = history;
    final n = r.contents.length;
    final icons = r.bundle?.symbol != true
        ? const <String>[]
        : [
            for (final p in r.bundle!.parts.where(r.contents.containsValue))
              ?chars.expand((c) => c.symbols).where((s) => squashHas(s.region, p) && s.icon.isNotEmpty).firstOrNull?.icon,
          ].take(4).toList();
    final daily = r.period == ChorePeriod.daily;
    final why = r.maxed
        ? '심볼이 만렙이라 앱이 뺐어요'
        : h == null
            ? (r.registered > 0 ? '게임 스케줄러에서 왔어요' : '직접 적은 숙제예요')
            : h.known == 0
                ? '지난 14일 기록이 아직 없어요'
                : daily
                    ? '${h.known}일 중 ${h.hit}일 했어요'
                    : h.hit > 0
                        ? '지난 2주에 ${h.hit}번 했어요'
                        : '지난 2주 동안 안 했어요';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: r.cells.isEmpty ? null : () => showRowChores(context, g, r),
          onSecondaryTap: r.cells.isEmpty ? null : () => showRowChores(context, g, r),
          child: Row(spacing: 10, children: [
            if (icons.isNotEmpty)
              SizedBox(
                width: 26 + 18.0 * (icons.length - 1),
                height: 26,
                child: Stack(children: [
                  for (final (i, u) in icons.indexed) Positioned(left: 18.0 * i, child: NexonImage(u, size: 26)),
                ]),
              ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.name, style: mapleText(15, _w6, Ui.text, height: 1.3)),
                Text('${n > 1 ? '$n개를 한 줄로 묶음 · ' : ''}$why', style: mapleText(12.5, _w5, Ui.subtext, height: 1.3)),
              ]),
            ),
          ]),
        ),
        if (daily && !r.maxed && h != null && h.known > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(spacing: 2, children: [
              for (final on in h.days)
                Expanded(
                  child: Container(
                    height: 7,
                    decoration: BoxDecoration(
                        color: on == true ? Ui.maple : Ui.field, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
            ]),
          ),
        _TierPicker(
          value: r.tier,
          onChanged: (t) {
            if (t == r.tier) return;
            runWithUndo(store, '${r.name}: ${t.label}', () {
              g.choreTiers[r.key] = t.index;
              for (final k in r.contents.keys) {
                if (r.bundle != null) g.choreTiers['c:$k'] = followsBundle;
              }
              maple?.fillChores(g);
              store.commit();
            });
          },
        ),
      ]),
    );
  }
}

/// 폰: 가져올 숙제 정하기 (PC는 메이플 탭 왼쪽에 [ChoreSortBody])
class ChoreSortScreen extends StatelessWidget {
  const ChoreSortScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
                  child: Row(spacing: 4, children: [
                    MapleIconButton(LineShape.back, tooltip: '뒤로', onTap: () => Navigator.maybePop(context)),
                    Expanded(child: Text('가져올 숙제 정하기', style: mapleText(19, _w7, Ui.text, spacing: -0.4))),
                  ]),
                ),
                Expanded(
                  child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: const [ChoreSortBody()]),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// 제목 줄의 44 단추
class MapleIconButton extends StatelessWidget {
  const MapleIconButton(this.shape, {super.key, required this.tooltip, required this.onTap});

  final LineShape shape;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox.square(dimension: 44, child: Center(child: LineIcon(shape, size: 22, color: Ui.text))),
        ),
      );
}
