import 'package:flutter/material.dart';

import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../ui/line_icon.dart';
import '../ui/maple_kit.dart';
import '../widgets/app_chrome.dart';
import '../widgets/game_widgets.dart';
import '../widgets/maple_widgets.dart';
import 'ai_screen.dart';
import 'character_chips.dart';
import 'character_off.dart';
import 'character_screen.dart';
import 'chore_table.dart';
import 'crystal_screen.dart';
import 'maple_api_sections.dart';
import 'maple_book.dart';
import 'maple_boss.dart';
import 'maple_day.dart';
import 'maple_maker.dart';
import 'maple_spec.dart';
import 'score_section.dart';
import 'settings_screen.dart';
import 'symbol_event_sections.dart';

enum _Tab { chores, boss, spec, day }

/// 메이플: 제목 줄 → [숙제 | 보스 | 스펙 | 일정]. 모양과 움직임의 정본은 시안(2026-12-30).
/// 칸마다 파일이 따로다: `chore_table` · `maple_boss` · `maple_spec`(+`maple_book`) · `maple_day`.
/// 넓은 화면(1080 이상)은 두 단: 왼쪽 그 칸, 오른쪽 420에 이어지는 것
class MapleScreen extends StatefulWidget {
  const MapleScreen({super.key});

  @override
  State<MapleScreen> createState() => _MapleScreenState();
}

class _MapleScreenState extends State<MapleScreen> {
  _Tab _tab = _Tab.chores;

  /// 보스 칸에서 '어디까지 잡나'를 보는 중
  bool _reach = false;

  /// PC: 왼쪽에 펼친 것 ('가져올 숙제 정하기' 또는 '강화 장부')
  bool _sorting = false, _book = false;

  /// 캐릭터 없이 손으로 시작하기를 누름
  bool _manual = false;

  /// 고른 캐릭터 (순서를 바꿔도 그대로 있게 id로)
  String? _charId;

  /// 스펙 자료를 이미 부른 캐릭터
  final Set<String> _visited = {};

  void _go(_Tab t) => setState(() {
        _tab = t;
        _sorting = _book = false;
      });

  void _setChar(String id) => setState(() => _charId = id);

  /// 스펙 칸을 열 때: 전에 받은 적이 있는 장비는 새로, 강화 기록과 표본은 정해진 만큼만
  void _visit(MapleService? m, MapleCharacter? c) {
    if (m == null || !m.hasKey || c == null || !_visited.add(c.id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      Future<void> quiet(Future<void> Function() f) async {
        try {
          await f();
        } catch (_) {}
      }

      if (c.gear.isNotEmpty) await quiet(() => m.equipment(c));
      if (m.extra.peersOf(c).isNotEmpty) await quiet(() => m.loadSpec(c));
      await quiet(m.extra.loadLogs);
      await quiet(() => m.collectPeers(firstId: c.id));
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final maple = MapleScope.of(context);
    final chars = store.characters;
    final char = store.characterById(_charId) ?? store.activeCharacters.firstOrNull ?? chars.firstOrNull;
    // 캐릭터도 숙제도 없으면 시작 안내
    final first = chars.isEmpty && !_manual && (store.findMapleGame()?.chores.isEmpty ?? true);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 1080;
          return Column(children: [
            _header(context, maple, wide: wide, first: first),
            Expanded(
              child: first
                  ? _page([_FirstGuide(maple: maple, onManual: () => setState(() => _manual = true))])
                  : wide
                      ? _wide(context, maple, char)
                      : _page(_phone(context, maple, char), key: ValueKey((_tab, _reach))),
            ),
          ]);
        }),
      ),
    );
  }

  Widget _page(List<Widget> children, {Key? key}) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(key: key, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: children),
        ),
      );

  static List<Widget> _note(MapleService? m) => [if (m?.hasKey ?? false) const NexonNote()];

  /// 스펙 칸의 조각들
  ({List<Widget> chips, Widget? stale, Widget wall, Widget up, Widget peer, Widget gear, Widget grow}) _spec(
      BuildContext context, MapleService? maple, MapleCharacter c, {double bleed = 16}) {
    _charId ??= c.id; // 보던 캐릭터를 비활성화해도 화면이 다른 캐릭터로 넘어가지 않게
    final v = SpecView(c, StoreScope.of(context), maple);
    final stale = maple != null && !maple.choresLoading && maple.choresStale(DateTime.now());
    return (
      chips: [
        const SizedBox(height: 16),
        CharacterChips(chars: v.store.characters, selected: c.id, onChanged: _setChar, bleed: bleed),
        if (c.isOff) ...[const SizedBox(height: 12), CharacterOffCard(c)],
      ],
      stale: stale
          ? Padding(
              padding: const EdgeInsets.only(top: 12),
              child: StaleBar(at: maple.choresReceivedAt!, onReload: () => maple.prepareChores(force: true)),
            )
          : null,
      wall: WallCard(v),
      up: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [UpSection(v), WishSection(v)]),
      peer: PeerSection(v),
      gear: GearSection(v),
      grow: GrowSection(v, onBook: () => _openBook(context)),
    );
  }

  List<Widget> _specLinks(BuildContext context, MapleService? maple, MapleCharacter c) => [
        const SizedBox(height: 14),
        LinkRow('환산, 레벨, 심볼, 직접 적는 목표',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _SpecMoreScreen(c.id)))),
        // 꺼 둔 캐릭터는 칩 바로 아래에 나온다
        if (!c.isOff) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: CharacterOffCard(c)),
        if (maple != null)
          LinkRow('캐릭터 추가하기',
              onTap: () => maple.hasKey ? showCharacterSearch(context, maple) : _openSettings(context)),
      ];

  Widget _noChar(BuildContext context, MapleService? maple) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: MapleCard(padding: const EdgeInsets.all(16), children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const EmptyText('캐릭터를 넣으면 다음에 잡을 보스와 올릴 장비를 보여 줘요.'),
            if (maple != null)
              WideButton(maple.hasKey ? '캐릭터 고르기' : '넥슨 키 넣기',
                  ink: true,
                  onTap: () => maple.hasKey ? showCharacterSearch(context, maple) : _openSettings(context)),
          ]),
        ]),
      );

  List<Widget> _phone(BuildContext context, MapleService? maple, MapleCharacter? char) {
    switch (_tab) {
      case _Tab.chores:
        return [_choreTab(context, wide: false)];
      case _Tab.boss:
        return [
          const SizedBox(height: 16),
          SegTabs<bool>(
            height: 44,
            items: const [(false, '이번 주'), (true, '어디까지 잡나')],
            value: _reach,
            onChanged: (v) => setState(() => _reach = v),
          ),
          if (_reach)
            BossReach(char: char, onChar: _setChar, onWall: () => _go(_Tab.spec))
          else
            const BossWeek(),
          ..._note(maple),
        ];
      case _Tab.spec:
        if (char == null) return [_noChar(context, maple)];
        _visit(maple, char);
        final p = _spec(context, maple, char);
        return [
          ...p.chips, ?p.stale, p.wall, p.up, p.peer, p.gear, p.grow, //
          ..._specLinks(context, maple, char),
          ..._note(maple),
        ];
      case _Tab.day:
        return [
          const SeasonSection(),
          const PartySection(),
          const EndsSection(),
          const CalendarOptions(),
          const DayLinks(),
          ..._note(maple),
        ];
    }
  }

  /// 두 단: 왼쪽은 남는 너비, 오른쪽은 420
  Widget _wide(BuildContext context, MapleService? maple, MapleCharacter? char) {
    final (List<Widget> left, List<Widget> right) = _columns(context, maple, char);
    Widget column(List<Widget> children, String key) => ListView(
        key: ValueKey('$key$_tab$_sorting$_book'),
        primary: false,
        padding: const EdgeInsets.only(bottom: 28),
        children: children);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 24, children: [
        Expanded(child: column(left, 'l')),
        SizedBox(width: 420, child: column(right, 'r')),
      ]),
    );
  }

  (List<Widget>, List<Widget>) _columns(BuildContext context, MapleService? maple, MapleCharacter? char) {
    final note = _note(maple);
    Widget back() => Align(
          alignment: Alignment.centerLeft,
          child: LinkRow('메이플로', back: true, onTap: () => setState(() => _sorting = _book = false)),
        );
    if (_book) {
      if (char != null) _visit(maple, char);
      return (
        [back(), const BookBody(), ...note],
        [if (char != null) GrowSection(SpecView(char, StoreScope.of(context), maple), onBook: () {})],
      );
    }
    switch (_tab) {
      case _Tab.chores:
        if (_sorting) return ([back(), const ChoreSortBody(), ...note], [_choreTab(context, wide: true, tableOnly: true)]);
        return (
          [_choreTab(context, wide: true)],
          [
            if (char != null) WallCard(SpecView(char, StoreScope.of(context), maple)),
            const PartySection(),
            const EndsSection(),
          ],
        );
      case _Tab.boss:
        return (
          [const BossWeek(wide: true), ...note],
          [BossReach(char: char, onChar: _setChar, onWall: () => _go(_Tab.spec), bleed: 0)],
        );
      case _Tab.spec:
        if (char == null) return ([_noChar(context, maple)], const []);
        _visit(maple, char);
        final p = _spec(context, maple, char, bleed: 0);
        return (
          [...p.chips, ?p.stale, p.wall, p.up, ..._specLinks(context, maple, char), ...note],
          [p.gear, p.peer, p.grow],
        );
      case _Tab.day:
        return (
          [const SeasonSection(), const EndsSection(), const DayLinks(), ...note],
          [const PartySection(), const CalendarOptions()],
        );
    }
  }

  Widget _header(BuildContext context, MapleService? maple, {required bool wide, required bool first}) {
    final now = DateTime.now();
    final at = maple?.choresReceivedAt;
    final progress = maple?.historyProgress;
    final over = StoreScope.of(context).characters.isEmpty
        ? '아직 캐릭터가 없어요'
        : progress != null
            ? '지난 14일 기록 보는 중 ${progress.$1}/${progress.$2}'
            : (maple?.choresLoading ?? false)
                ? '게임 기록 받는 중'
                : maple == null || !maple.hasKey || at == null
                    ? null
                    : receivedLabel(at, now);
    final tabs = SegTabs<_Tab>(
      height: 44,
      items: const [(_Tab.chores, '숙제'), (_Tab.boss, '보스'), (_Tab.spec, '스펙'), (_Tab.day, '일정')],
      value: _tab,
      onChanged: _go,
    );
    // 받은 시각을 누르면 다시 받는다
    final received = over == null
        ? null
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: maple == null || at == null ? null : () => maple.prepareChores(force: true),
            child: Text(over, style: mapleText(13, FontWeight.w500, Ui.subtext)),
          );
    final book = MapleIconButton(LineShape.chart, tooltip: '강화 장부와 통계', onTap: () => _openBook(context, wide: wide));
    final title = Text('메이플', style: mapleText(28, FontWeight.w800, Ui.text, height: wide ? 1.5 : 1.15, spacing: -0.8));
    if (wide) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(28, 22, 28, 14),
        child: Row(spacing: 18, children: [
          title,
          if (!first) SizedBox(width: 380, child: tabs),
          const Spacer(),
          ?received,
          book,
          const MeButton(),
        ]),
      );
    }
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [?received, title]),
              ),
              book,
              const SizedBox(width: 10),
              const MeButton(),
            ]),
          ),
          if (!first) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: tabs),
        ]),
      ),
    );
  }

  /// 강화 장부: PC는 왼쪽 단에, 폰은 새 화면으로
  void _openBook(BuildContext context, {bool? wide}) => (wide ?? MediaQuery.sizeOf(context).width >= 1172)
      ? setState(() => _book = true)
      : Navigator.push(context, MaterialPageRoute(builder: (_) => const BookScreen()));

  Widget _choreTab(BuildContext context, {required bool wide, bool tableOnly = false}) => ChoreTab(
        tableOnly: tableOnly,
        onSort: () => wide
            ? setState(() => _sorting = true)
            : Navigator.push(context, MaterialPageRoute(builder: (_) => const ChoreSortScreen())),
        onEvents: () => _go(_Tab.day),
      );

  void _openSettings(BuildContext context) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen(group: 'game')));
}

/// 시안에 없는 예전 기능들: 환산 · 레벨과 성장 · 심볼 · 직접 적는 목표 · 메소 목표 · AI 코치 · 캐릭터 정보
class _SpecMoreScreen extends StatefulWidget {
  const _SpecMoreScreen(this.charId);

  final String charId;

  @override
  State<_SpecMoreScreen> createState() => _SpecMoreScreenState();
}

class _SpecMoreScreenState extends State<_SpecMoreScreen> {
  bool _growth = true;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final c = store.characterById(widget.charId);
    return AppScaffold(
      title: c == null ? '성장과 목표' : '${c.name} 성장과 목표',
      actions: [
        IconButton(
          tooltip: 'AI 메이플 코치',
          icon: Icon(Icons.auto_awesome_outlined, color: Ui.purple),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AiScreen())),
        ),
        if (c != null)
          IconButton(
            tooltip: '캐릭터 정보',
            icon: const Icon(Icons.person_outline),
            onPressed: () =>
                Navigator.push(context, MaterialPageRoute(builder: (_) => CharacterScreen(characterId: c.id))),
          ),
      ],
      body: ListView(padding: const EdgeInsets.only(top: 4, bottom: 32), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: SegTabs<bool>(
            items: const [(true, '성장'), (false, '목표')],
            value: _growth,
            onChanged: (v) => setState(() => _growth = v),
          ),
        ),
        if (c != null && _growth) ...[
          ScoreSection(c, key: ValueKey('h${c.id}')),
          CharacterGrowthSection(c, key: ValueKey('g${c.id}')),
          SpecSection(c, key: ValueKey('s${c.id}')),
          SymbolSection(c),
        ],
        if (!_growth) ..._goals(context, c),
      ]),
    );
  }

  List<Widget> _goals(BuildContext context, MapleCharacter? c) {
    final store = StoreScope.of(context);
    final g = store.findMapleGame();
    // 어느 캐릭터 것도 아닌 목표 (캐릭터를 지워 연결이 끊긴 레벨·전투력 목표도)
    final common = g?.goals
            .where((x) => x.autoMetric != 'crystal' && store.characterById(x.autoCharId) == null)
            .toList() ??
        [];
    return [
      if (c != null) CharacterGoalsSection(c),
      CrystalGoalSection(g ?? store.crystalGame() ?? store.mapleGame()),
      if (c == null || common.isNotEmpty)
        AppSection(
          title: c == null ? '직접 기록하는 목표' : '모든 캐릭터 공통 목표',
          trailing: AddButton(tooltip: '목표 추가', onPressed: () => showGoalEditor(context, store.mapleGame())),
          child: common.isEmpty
              ? const EmptyHint('예: 스타포스 22성, 유니온 8000 — 현재값을 직접 고쳐가며 기록')
              : Column(children: common.map((x) => GoalTile(game: g!, goal: x)).toList()),
        ),
    ];
  }
}

/// 캐릭터 없을 때 시작 안내
class _FirstGuide extends StatelessWidget {
  const _FirstGuide({required this.maple, required this.onManual});

  final MapleService? maple;
  final VoidCallback onManual;

  @override
  Widget build(BuildContext context) {
    final hasKey = maple?.hasKey ?? false;
    Widget card(String title, String text, [Widget? action]) => Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: Ui.card, borderRadius: BorderRadius.circular(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: mapleText(19, FontWeight.w800, Ui.text, spacing: -0.4)),
            const SizedBox(height: 6),
            KeepWords(text, style: mapleText(14, FontWeight.w400, Ui.subtext)),
            if (action != null) ...[const SizedBox(height: 14), action],
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      card(
        '캐릭터부터 고를게요',
        hasKey ? '내 계정 캐릭터가 목록으로 나와요. 닉네임을 칠 필요 없어요.' : '넥슨 키를 넣으면 내 계정 캐릭터가 목록으로 나와요. 닉네임을 칠 필요 없어요.',
        maple == null
            ? null
            : WideButton(
                hasKey ? '캐릭터 고르기' : '넥슨 키 넣기',
                onTap: () => hasKey
                    ? showCharacterSearch(context, maple!)
                    : Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen(group: 'game'))),
                ink: true,
              ),
      ),
      card('숙제는 앱이 먼저 골라요', '지난 14일 동안 게임에서 한 것만 "꼭"으로 올려요. 안 한 건 처음부터 안 보여요.'),
      card('잡고 싶은 보스 하나만', '전투력 목표를 숫자로 적지 않아도 돼요. 보스를 고르면 얼마나 모자란지 나와요.'),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
        child: Text('키 없이도 숙제 표와 보스 체크는 손으로 쓸 수 있어요.', style: mapleText(12.5, FontWeight.w500, Ui.subtext)),
      ),
      WideButton('손으로 시작하기', onTap: onManual),
    ]);
  }
}
