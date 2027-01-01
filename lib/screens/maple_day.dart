import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../maple/boss_cuts.dart' show shortBoss;
import '../maple/event_groups.dart';
import '../maple/maple_service.dart';
import '../maple/season.dart';
import '../models/game.dart';
import '../models/schedule.dart';
import '../ui/kit.dart';
import '../ui/maple_kit.dart';
import '../widgets/game_widgets.dart';
import 'game_detail_screen.dart';
import 'maple_boss.dart';
import 'symbol_event_sections.dart';

/// 메이플 일정 칸 (시안 2026-12-30): 시즌 띠 · 파티 시간 · 끝나는 날로 묶은 이벤트 · 캘린더에 넣을 것.

const _w5 = FontWeight.w500, _w6 = FontWeight.w600, _w7 = FontWeight.w700, _w8 = FontWeight.w800;

String _md(DateTime d) => '${d.month}/${d.day}';
int _days(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// 챌린저스 시즌 띠. 시즌이 없는 때는 아무것도 안 그린다
class SeasonSection extends StatelessWidget {
  const SeasonSection({super.key, this.top = 16});

  final double top;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now(), s = seasonAt(now);
    if (s == null) return const SizedBox.shrink();
    final playing = StoreScope.of(context).activeCharacters.any((c) => c.world.contains('챌린저스'));
    final open = now.isBefore(s.end);
    final last = s.moves.last, day = DateFormat('M월 d일');
    final at = s.at(now);
    final label = mapleText(11.5, _w7, Ui.subtext, height: 1.25);
    return Container(
      margin: EdgeInsets.only(top: top),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LeadText([
          ('${s.name} ${open ? '끝까지' : '종료 리프'} ', false),
          (open ? '${s.daysLeft(now)}일' : '${_days(now, s.last) + 1}일 남음', true),
        ]),
        Text('본서버로 옮기는 리프는 ${const ['', '한', '두', '세', '네'][s.moves.length]} 번 열려요', style: mapleText(13, _w5, Ui.subtext)),
        Semantics(
          label: '${day.format(s.start)}부터 ${day.format(s.last)}까지. 지금은 ${day.format(now)}. '
              '${s.moves.map((m) => '${m.$3} 리프 ${day.format(m.$1)}').join(', ')}',
          excludeSemantics: true,
          child: Container(
            height: 64,
            margin: const EdgeInsets.fromLTRB(6, 18, 6, 0),
            child: LayoutBuilder(builder: (context, box) {
              final w = box.maxWidth;
              return Stack(clipBehavior: Clip.none, children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 12,
                  height: 10,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: ColoredBox(
                      color: Ui.field,
                      child: Stack(children: [
                        Positioned(
                            left: 0, top: 0, bottom: 0, width: w * at, child: ColoredBox(color: Ui.ring.withValues(alpha: 0.5))),
                        for (final (i, m) in s.moves.indexed)
                          Positioned(
                            left: w * s.at(m.$1),
                            top: 0,
                            bottom: 0,
                            width: w * (_days(m.$1, m.$2) + 1) / s.days,
                            child: ColoredBox(
                                color: Ui.purple.withValues(alpha: i == s.moves.length - 1 ? 1 : (i == 0 ? 0.55 : 0.8))),
                          ),
                      ]),
                    ),
                  ),
                ),
                Positioned(
                  left: w * at - 1.5,
                  top: 0,
                  width: 3,
                  height: 34,
                  child: DecoratedBox(decoration: BoxDecoration(color: Ui.accent, borderRadius: BorderRadius.circular(2))),
                ),
                Positioned(
                    left: w * (at - 0.02),
                    top: 36,
                    child: Text('지금', style: label.copyWith(color: Ui.accent))),
                for (final m in s.moves.take(s.moves.length - 1))
                  // '지금' 글자와 겹치면 지나간 것부터 뺀다
                  if ((s.at(m.$1) - at).abs() * w > 34)
                    Positioned(left: w * s.at(m.$1), top: 32, child: Text('${_md(m.$1)}\n${m.$3}', style: label)),
                if ((s.at(last.$1) - at).abs() * w > 34)
                  Positioned(
                    right: 0,
                    top: 32,
                    child: Text(
                        '${_md(last.$1)}~${last.$1.month == last.$2.month ? last.$2.day : _md(last.$2)}\n${last.$3}',
                        textAlign: TextAlign.right,
                        style: label),
                  ),
              ]);
            }),
          ),
        ),
        SourceText(
          '${day.format(s.last)}까지 안 옮기면 캐릭터와 아이템이 사라져요.'
          '${playing ? ' ${day.format(last.$1)}부터 날마다 알려 줄게요.' : ''}',
          padding: const EdgeInsets.only(top: 14),
        ),
      ]),
    );
  }
}

/// 파티 일정 → (보스 숙제, 게임)
(Game, Chore)? partyChore(AppStore store, Schedule s) {
  if (!s.id.startsWith('party-')) return null;
  final id = s.root.id.substring(6);
  for (final g in store.games) {
    for (final c in g.chores) {
      if (c.id == id) return (g, c);
    }
  }
  return null;
}

/// 화면에 쓰는 일정 제목: 파티는 짧은 보스 이름으로 ('노멀 대적자 파티'). 직접 고친 제목은 그대로
String partyTitle(AppStore store, Schedule s) {
  final c = partyChore(store, s)?.$2;
  if (c == null || s.title != '${c.title} 파티') return s.title;
  final (d, b) = splitBossName(c.title);
  return '${[if (d.isNotEmpty) d, shortBoss(b)].join(' ')} 파티';
}

/// '별빛숍 · 2인'
String partyWho(Chore c, {String sep = ' · ', String party = '인'}) =>
    [?c.charName, if (c.partySize > 1) '${c.partySize}$party'].join(sep);

class PartySection extends StatelessWidget {
  const PartySection({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final list = [
      for (final s in store.schedules)
        if (!store.isOffParty(s))
          if (partyChore(store, s) case final p?) (s, p.$1, p.$2),
    ]..sort((a, b) {
        int key(Schedule s) => s.start.weekday * 1440 + s.start.hour * 60 + s.start.minute;
        return key(a.$1).compareTo(key(b.$1));
      });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 20),
      SectionHead('파티 시간', action: '+ 추가', onAction: () => _add(context)),
      MapleCard(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), children: [
        if (list.isEmpty) const EmptyText('보스를 골라 요일과 시간을 정하면 매주 일정으로 들어가요.'),
        for (final (s, g, c) in list)
          BossLine(
            title: g.bossById(c.bossId)?.name ?? c.title,
            sub: KeepWords(
              '매주 ${weekdayNames[s.start.weekday - 1]}요일 ${DateFormat('HH:mm').format(s.start)}'
              '${c.charName == null ? '' : ' · ${c.charName}'}${c.partySize > 1 ? ' · ${c.partySize}인 파티' : ''}',
              style: mapleText(13, _w5, Ui.subtext),
            ),
            onTap: () => showPartyTimeDialog(context, g, c),
          ),
      ]),
    ]);
  }

  /// 파티 시간을 정할 보스 고르기
  Future<void> _add(BuildContext context) async {
    final store = StoreScope.read(context);
    final g = store.crystalGame() ?? store.findMapleGame();
    final list = [
      for (final c in g?.activeChores ?? const <Chore>[])
        if (c.isBoss && partyOf(store, c) == null) c,
    ];
    Chore? pick;
    await showMapleSheet(
      context,
      (sheet) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        sheetHead('어느 보스 파티예요?', '고르면 요일과 시간을 정해요'),
        if (list.isEmpty) const EmptyText('파티 시간을 정할 보스가 없어요. 보스 칸에서 먼저 골라 주세요.'),
        for (final (i, c) in list.indexed) ...[
          if (i > 0) Container(height: 1, color: Ui.line),
          BossLine(
            title: g!.bossById(c.bossId)?.name ?? c.title,
            sub: Text(partyWho(c), style: mapleText(13, _w5, Ui.subtext)),
            onTap: () {
              pick = c;
              Navigator.pop(sheet);
            },
          ),
        ],
      ]),
    );
    if (pick != null && context.mounted) await showPartyTimeDialog(context, g!, pick!);
  }
}

/// 이벤트를 끝나는 날로 묶는다
class EndsSection extends StatefulWidget {
  const EndsSection({super.key});

  @override
  State<EndsSection> createState() => _EndsSectionState();
}

class _EndsSectionState extends State<EndsSection> {
  final Set<DateTime> _open = {};
  bool _started = false, _loading = false, _rest = false;
  String? _error;

  Future<void> _load(MapleService m) async {
    setState(() => _loading = true);
    try {
      await m.loadEvents();
      _error = null;
    } catch (e) {
      _error = '$e';
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final m = MapleScope.of(context), store = StoreScope.of(context), now = DateTime.now();
    if (!_started && m != null && m.hasKey) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load(m);
      });
    }
    final g = store.findMapleGame();
    final events = [for (final e in m?.others ?? const <NexonEvent>[]) if (e.end != null && e.end!.isAfter(now)) e];
    final groups = groupByEnd(events);
    bool star(NexonEvent e) => g?.stars.containsKey(e.id) ?? false;
    int count(EventKind k) => events.where((e) => eventKind(e.title) == k).length;
    final auto = count(EventKind.auto), buy = count(EventKind.buy);
    final only = [for (final x in groups) if (x.todo.isEmpty) x];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 20),
      if (events.isEmpty) ...[
        const SectionHead('이벤트'),
        MapleCard(padding: const EdgeInsets.all(16), children: [
          EmptyText(m == null || !m.hasKey
              ? '넥슨 키를 넣으면 진행 중인 이벤트를 끝나는 날로 묶어 보여 줘요.'
              : _loading
                  ? '불러오는 중'
                  : _error ?? '진행 중인 이벤트가 없어요.'),
        ]),
      ] else ...[
        SectionHead('이벤트 ${events.length}개, 끝나는 날로', note: '챙기는 것 ${events.where(star).length}개'),
        MapleCard(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2), children: [
          for (final x in groups)
            if (x.todo.isNotEmpty || _rest) _edge(store, x, star, now),
          if (auto + buy > 0)
            InkWell(
              onTap: only.isEmpty ? null : () => setState(() => _rest = !_rest),
              child: _row(
                Text('안 보임', style: mapleText(14, _w8, Ui.text, height: 1.2, spacing: -0.3)),
                Container(
                  constraints: const BoxConstraints(minHeight: 36),
                  alignment: Alignment.centerLeft,
                  child: KeepWords(
                    '${[if (auto > 0) '켜 두면 끝인 것 $auto개', if (buy > 0) '사는 것과 홍보 $buy개'].join(', ')}는 끝나는 날 줄 안에 접어 뒀어요',
                    style: mapleText(13, _w6, Ui.subtext, height: 1.4),
                  ),
                ),
              ),
            ),
        ]),
      ],
    ]);
  }

  Widget _row(Widget day, Widget body) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
          SizedBox(width: 62, child: day),
          Expanded(child: body),
        ]),
      );

  Widget _edge(AppStore store, EndGroup x, bool Function(NexonEvent) star, DateTime now) {
    final n = _days(now, x.day), open = _open.contains(x.day) || x.todo.isEmpty;
    final shown = open ? [...x.todo, ...x.rest] : x.shown(star);
    final rest = x.length - shown.length;
    return _row(
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_md(x.day), style: mapleText(16, _w8, n <= 1 ? Ui.accent : Ui.text, height: 1.2, spacing: -0.3)),
        Text(n == 0 ? '오늘' : '${weekdayNames[x.day.weekday - 1]} · $n일',
            style: mapleText(12, _w6, Ui.subtext, height: 1.2, spacing: 0)),
      ]),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final e in shown) _event(store, e, star(e), now),
        if (x.todo.isNotEmpty && (rest > 0 || (open && x.length > x.shown(star).length)))
          Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              onTap: () => setState(() => open ? _open.remove(x.day) : _open.add(x.day)),
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                alignment: Alignment.centerLeft,
                child: Text(open ? '접기' : '그 밖에 $rest개', style: mapleText(13, _w6, Ui.subtext, height: 1.4)),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _event(AppStore store, NexonEvent e, bool on, DateTime now) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(spacing: 8, children: [
          Expanded(
            child: InkWell(
              onTap: e.url.isEmpty ? null : () => launchUrl(Uri.parse(e.url), mode: LaunchMode.externalApplication),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: KeepWords(e.title, style: mapleText(14.5, _w6, Ui.text, height: 1.3)),
              ),
            ),
          ),
          Semantics(
            button: true,
            selected: on,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                toggleStar(store.mapleGame(), e, now);
                store.commit();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: on ? Ui.text : Ui.field, borderRadius: BorderRadius.circular(10)),
                  child: Text(on ? '챙기는 중' : '챙기기', style: mapleText(13, _w7, on ? Ui.onText : Ui.subtext)),
                ),
              ),
            ),
          ),
        ]),
      );
}

/// 캘린더에 넣을 것 (이 기기 설정)
class CalendarOptions extends StatelessWidget {
  const CalendarOptions({super.key});

  @override
  Widget build(BuildContext context) {
    final m = MapleScope.of(context);
    if (m == null) return const SizedBox.shrink();
    Widget opt(String title, String sub, bool on, VoidCallback tap) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Row(spacing: 12, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: mapleText(14.5, _w6, Ui.text)),
                KeepWords(sub, style: mapleText(12.5, _w5, Ui.subtext)),
              ]),
            ),
            MapleSwitch(on: on, label: title, onTap: tap),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 20),
      const SectionHead('캘린더에 넣을 것'),
      MapleCard(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2), children: [
        opt('파티 시간', '일정으로 들어가고 30분 전에 알려요', m.calendarParty, () => m.calendarParty = !m.calendarParty),
        opt('챙기는 이벤트가 끝나는 날', '하루에 여러 개면 한 줄로 묶어요', m.calendarEnds, () => m.calendarEnds = !m.calendarEnds),
        opt('썬데이 메이플', '일요일 칸에 작은 점만', m.autoEventSchedules, () {
          m.autoEventSchedules = !m.autoEventSchedules;
          if (m.autoEventSchedules) m.addEventSchedules();
        }),
        opt('나머지 이벤트', '꺼 두는 걸 권해요', m.calendarMode == CalendarMaple.all,
            () => m.calendarMode = m.calendarMode == CalendarMaple.all ? CalendarMaple.mine : CalendarMaple.all),
      ]),
    ]);
  }
}

/// 예전 일정 칸에 있던 것으로 가는 줄
class DayLinks extends StatelessWidget {
  const DayLinks({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: LinkRow('썬데이 메이플 공지, 다른 게임, 초기화 시각',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const _DayMoreScreen()))),
      );
}

class _DayMoreScreen extends StatelessWidget {
  const _DayMoreScreen();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final g = store.findMapleGame();
    final now = DateTime.now();
    final others = store.games.where((x) => x != g).toList();
    return AppScaffold(
      title: '그 밖의 일정',
      body: ListView(padding: const EdgeInsets.only(top: 4, bottom: 32), children: [
        const EventSection(),
        AppSection(
          title: '다른 게임',
          trailing: AddButton(tooltip: '게임 추가', onPressed: () => showGameEditor(context)),
          child: others.isEmpty
              ? const EmptyHint('메이플 말고 다른 게임 숙제도 여기서 관리할 수 있어요')
              : Column(
                  children: others.map((x) {
                    final left = x.chores.where((c) => !x.isChoreDone(c, now)).length;
                    return ListTile(
                      leading: CircleAvatar(radius: 6, backgroundColor: Color(x.colorValue)),
                      title: Text(x.name),
                      subtitle: Text('남은 숙제 $left · 목표 ${x.goals.length}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () =>
                          Navigator.push(context, MaterialPageRoute(builder: (_) => GameDetailScreen(gameId: x.id))),
                    );
                  }).toList(),
                ),
        ),
        if (g != null)
          Center(
            child: TextButton.icon(
              icon: const Icon(Icons.tune, size: 18),
              label: const Text('메이플 초기화 시각·색 바꾸기'),
              onPressed: () => showGameEditor(context, existing: g),
            ),
          ),
      ]),
    );
  }
}
