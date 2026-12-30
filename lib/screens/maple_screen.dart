import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../ui/line_icon.dart';
import '../widgets/app_chrome.dart';
import '../widgets/game_widgets.dart';
import '../widgets/maple_widgets.dart';
import '../widgets/undo.dart';
import 'ai_screen.dart';
import 'character_screen.dart';
import 'chore_table.dart';
import 'crystal_screen.dart';
import 'game_detail_screen.dart';
import 'maple_api_sections.dart';
import 'maple_stats_screen.dart';
import 'score_section.dart';
import 'settings_screen.dart';
import 'symbol_event_sections.dart';

enum _Tab { chores, boss, spec, day }

/// 메이플: 제목 줄 → [숙제 | 보스 | 스펙 | 일정].
/// 숙제는 시안(2026-12-30)대로 캐릭터를 한 표에 모은다. 나머지 칸은 시안으로 바꾸기 전까지 예전 내용을 담아 둔다
/// (보스 = 결정석, 스펙 = 목표·성장, 일정 = 이벤트·다른 게임)
class MapleScreen extends StatefulWidget {
  const MapleScreen({super.key});

  @override
  State<MapleScreen> createState() => _MapleScreenState();
}

class _MapleScreenState extends State<MapleScreen> {
  _Tab _tab = _Tab.chores;

  /// 스펙 칸에서 성장을 보는 중 (아니면 목표)
  bool _growthView = false;

  /// PC: 왼쪽에 '가져올 숙제 정하기'를 펼친 상태
  bool _sorting = false;

  /// 캐릭터 없이 손으로 시작하기를 누름
  bool _manual = false;

  /// 고른 캐릭터 (순서를 바꿔도 그대로 있게 id로)
  String? _charId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final maple = MapleScope.of(context);
    final chars = store.characters;
    final char = store.characterById(_charId) ?? chars.firstOrNull;
    final g = store.crystalGame() ?? store.findMapleGame();
    // 캐릭터도 숙제도 없으면 시작 안내
    final first = chars.isEmpty && !_manual && (store.findMapleGame()?.chores.isEmpty ?? true);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 1080;
          Widget page(List<Widget> children, {EdgeInsets padding = const EdgeInsets.only(bottom: 24)}) => Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: ListView(padding: padding, children: children),
                ),
              );
          const side = EdgeInsets.fromLTRB(16, 0, 16, 24);
          final old = [
            if (chars.isNotEmpty)
              _CharacterChips(
                chars: chars,
                selected: char!.id,
                onChanged: (id) => setState(() => _charId = id),
                onAdd: maple == null
                    ? null
                    : maple.hasKey
                        ? () => showCharacterSearch(context, maple)
                        : () => _openSettings(context),
              ),
            if (g != null)
              CrystalHeroCard(
                g,
                charName: char?.name,
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CrystalScreen())),
              ),
          ];
          final body = first
              ? page([_FirstGuide(maple: maple, onManual: () => setState(() => _manual = true))], padding: side)
              : switch (_tab) {
                  _Tab.chores => wide ? _wideChores(context, g) : page([_choreTab(context, wide: false)], padding: side),
                  _Tab.boss => page([const SizedBox(height: 12), ...old, ..._crystal(context, char)]),
                  _Tab.spec => page([
                      const SizedBox(height: 12),
                      ...old,
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                        child: SegTabs<bool>(
                          items: const [(false, '목표'), (true, '성장')],
                          value: _growthView,
                          onChanged: (v) => setState(() => _growthView = v),
                        ),
                      ),
                      ...(_growthView ? _growth(char) : _goals(context, char)),
                    ]),
                  _Tab.day => page([const SizedBox(height: 4), ..._day(context)]),
                };
          return Column(children: [
            _header(context, maple, char, wide: wide, first: first),
            Expanded(child: body),
          ]);
        }),
      ),
    );
  }

  Widget _header(BuildContext context, MapleService? maple, MapleCharacter? char, {required bool wide, required bool first}) {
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
      onChanged: (t) => setState(() {
        _tab = t;
        _sorting = false;
      }),
    );
    // 받은 시각을 누르면 다시 받는다
    final received = over == null
        ? null
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: maple == null || at == null ? null : () => maple.prepareChores(force: true),
            child: Text(over, style: mapleText(13, FontWeight.w500, Ui.subtext)),
          );
    final actions = [
      if (_tab == _Tab.boss || _tab == _Tab.spec) ...[
        IconButton(
          tooltip: 'AI 메이플 코치',
          icon: Icon(Icons.auto_awesome_outlined, color: Ui.purple),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AiScreen())),
        ),
        if (char != null)
          IconButton(
            tooltip: '캐릭터 정보',
            icon: const Icon(Icons.person_outline),
            onPressed: () =>
                Navigator.push(context, MaterialPageRoute(builder: (_) => CharacterScreen(characterId: char.id))),
          ),
      ],
      MapleIconButton(
        LineShape.chart,
        tooltip: '메이플 통계',
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MapleStatsScreen())),
      ),
    ];
    final title = Text('메이플', style: mapleText(28, FontWeight.w800, Ui.text, height: wide ? 1.5 : 1.15, spacing: -0.8));
    if (wide) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(28, 22, 28, 14),
        child: Row(spacing: 18, children: [
          title,
          if (!first) SizedBox(width: 380, child: tabs),
          const Spacer(),
          ?received,
          Row(mainAxisSize: MainAxisSize.min, children: actions),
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
              ...actions,
              const SizedBox(width: 10),
              const MeButton(),
            ]),
          ),
          if (!first) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: tabs),
        ]),
      ),
    );
  }

  Widget _choreTab(BuildContext context, {required bool wide, bool tableOnly = false}) => ChoreTab(
        tableOnly: tableOnly,
        onSort: () => wide
            ? setState(() => _sorting = true)
            : Navigator.push(context, MaterialPageRoute(builder: (_) => const ChoreSortScreen())),
        onEvents: () => setState(() => _tab = _Tab.day),
      );

  /// PC: 왼쪽 표, 오른쪽 420. 정리할 때는 왼쪽에 정리 화면, 오른쪽에 표
  Widget _wideChores(BuildContext context, Game? g) {
    Widget column(List<Widget> children) =>
        ListView(primary: false, padding: const EdgeInsets.only(bottom: 28), children: children);
    // 오른쪽 카드들은 양옆에 16씩 여백이 붙어 있어서, 카드가 420 너비로 28 안쪽에 오게 칸을 넓혀 둔다
    return Padding(
      padding: const EdgeInsets.only(left: 28, right: 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
        Expanded(
          child: _sorting
              ? column([
                  Align(
                    alignment: Alignment.centerLeft,
                    child: LinkRow('메이플로', back: true, onTap: () => setState(() => _sorting = false)),
                  ),
                  const ChoreSortBody(),
                ])
              : column([_choreTab(context, wide: true)]),
        ),
        SizedBox(
          width: 452,
          child: _sorting
              ? column([
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _choreTab(context, wide: true, tableOnly: true),
                  ),
                ])
              // 시안의 '다음 벽'·파티 시간·이벤트 자리: 스펙·일정 칸을 만들 때까지 지금 있는 카드로
              : column([
                  const SizedBox(height: 12),
                  if (g != null)
                    CrystalHeroCard(
                      g,
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CrystalScreen())),
                    ),
                  const EventSection(),
                ]),
        ),
      ]),
    );
  }

  void _openSettings(BuildContext context) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));

  /// 일정 칸: 썬데이 메이플·이벤트, 다른 게임, 초기화 시각
  List<Widget> _day(BuildContext context) {
    final store = StoreScope.of(context);
    final g = store.findMapleGame();
    final now = DateTime.now();
    final others = store.games.where((x) => x != g).toList();
    return [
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
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => GameDetailScreen(gameId: x.id)),
                    ),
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
    ];
  }

  List<Widget> _crystal(BuildContext context, MapleCharacter? char) {
    final store = StoreScope.of(context);
    final g = store.crystalGame() ?? store.findMapleGame();
    if (g == null) {
      return [
        AppSection(
          title: '보스 결정석',
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('매주 잡는 보스를 등록하면 주간 메소 수익을 계산해 줘요.',
                    style: TextStyle(color: Ui.subtext)),
                const SizedBox(height: 10),
                FilledButton(
                  onPressed: () => showBossChoreEditor(context, store.mapleGame(), charName: char?.name),
                  child: const Text('보스 선택하기'),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    return [
      if (char != null) SchedulerSection(char, key: ValueKey(char.id)),
      CrystalBody(g, summary: false, charName: char?.name),
    ];
  }

  List<Widget> _growth(MapleCharacter? c) {
    if (c == null) {
      return const [AppSection(child: EmptyHint('캐릭터를 추가하면 레벨·전투력 변화와 장비를 볼 수 있어요'))];
    }
    return [
      ScoreSection(c, key: ValueKey('h${c.id}')),
      CharacterGrowthSection(c, key: ValueKey('g${c.id}')),
      SpecSection(c, key: ValueKey('s${c.id}')),
      SymbolSection(c),
      CharacterGearSection(c, key: ValueKey('e${c.id}')),
    ];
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
    Widget button(String text, VoidCallback onTap, {required bool ink}) => Material(
          color: ink ? Ui.text : Ui.field,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: SizedBox(
              height: 48,
              child: Center(child: Text(text, style: mapleText(15, FontWeight.w700, ink ? Ui.onText : Ui.text))),
            ),
          ),
        );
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
            : button(
                hasKey ? '캐릭터 고르기' : '넥슨 키 넣기',
                () => hasKey
                    ? showCharacterSearch(context, maple!)
                    : Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen(group: 'game'))),
                ink: true,
              ),
      ),
      card('숙제는 앱이 먼저 골라요', '지난 14일 동안 게임에서 한 것만 "꼭"으로 올려요. 안 한 건 처음부터 안 보여요.'),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
        child: Text('키 없이도 숙제 표와 보스 체크는 손으로 쓸 수 있어요.', style: mapleText(12.5, FontWeight.w500, Ui.subtext)),
      ),
      button('손으로 시작하기', onManual, ink: false),
    ]);
  }
}

/// 캐릭터 칩 가로줄 + 맨 끝 "캐릭터 추가". 꾹 눌러 끌면 자리 옮기기, 우클릭하면 메뉴
class _CharacterChips extends StatelessWidget {
  const _CharacterChips({required this.chars, required this.selected, required this.onChanged, this.onAdd});

  final List<MapleCharacter> chars;
  final String selected;
  final ValueChanged<String> onChanged;
  final VoidCallback? onAdd;

  Future<void> _menu(BuildContext context, MapleCharacter c, Offset at) async {
    final maple = MapleScope.of(context);
    final area = Overlay.of(context).context.findRenderObject()! as RenderBox;
    PopupMenuItem<String> item(String v, IconData icon, String text, {Color? color, bool enabled = true}) => PopupMenuItem(
          value: v,
          enabled: enabled,
          height: 44,
          child: Row(children: [
            Icon(icon, size: 20, color: color ?? Ui.subtext),
            const SizedBox(width: 12),
            Text(text, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: enabled ? color ?? Ui.text : Ui.subtext)),
          ]),
        );
    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(at & Size.zero, Offset.zero & area.size),
      color: Ui.card,
      surfaceTintColor: Colors.transparent,
      constraints: const BoxConstraints(minWidth: 190),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Ui.line)),
      items: [
        item('info', Icons.person_outline, '캐릭터 정보'),
        item('stats', Icons.bar_chart_rounded, '통계 보기'),
        item('refresh', Icons.refresh, '지금 갱신', enabled: maple != null && maple.hasKey && !maple.busy.contains(c.id)),
        const PopupMenuDivider(),
        item('delete', Icons.delete_outline, '캐릭터 삭제', color: Ui.red),
      ],
    );
    if (v == null || !context.mounted) return;
    switch (v) {
      case 'info':
        Navigator.push(context, MaterialPageRoute(builder: (_) => CharacterScreen(characterId: c.id)));
      case 'stats':
        Navigator.push(context, MaterialPageRoute(builder: (_) => MapleStatsScreen(who: c.name)));
      case 'refresh':
        runNexon(context, () => maple!.refresh(c));
      case 'delete':
        confirmDeleteCharacter(context, c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maple = MapleScope.of(context);
    Widget chip(MapleCharacter c) {
      final on = c.id == selected;
      return Material(
        color: Ui.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: on ? Ui.text : Ui.line, width: on ? 1.5 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => onChanged(c.id),
          onSecondaryTapUp: (e) => _menu(context, c, e.globalPosition),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              CharacterAvatar(c.image, size: 44),
              const SizedBox(width: 10),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                  Text('Lv.${c.level} · ${c.world}',
                      style: TextStyle(fontSize: 12, color: Ui.subtext, fontFeatures: Ui.tabular)),
                ],
              ),
              if (maple?.busy.contains(c.id) ?? false) ...[
                const SizedBox(width: 8),
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ]),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: 64,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
          child: ReorderableListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            buildDefaultDragHandles: false,
            // 들어 올린 칩: 살짝 커지고 그림자
            proxyDecorator: (child, _, anim) => AnimatedBuilder(
              animation: anim,
              builder: (_, _) => Transform.scale(
                scale: 1 + 0.04 * anim.value,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18 * anim.value), blurRadius: 14, offset: const Offset(0, 5))],
                  ),
                  child: child,
                ),
              ),
            ),
            onReorderItem: (from, to) {
              final store = StoreScope.read(context);
              if (from != to) runWithUndo(store, '캐릭터 순서 바꿈', () => store.moveCharacter(from, to));
            },
            footer: onAdd == null
                ? null
                : Material(
                    color: Ui.field,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: onAdd,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(children: [
                          Icon(Icons.person_add_alt, size: 18, color: Ui.subtext),
                          const SizedBox(width: 6),
                          Text('캐릭터 추가',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Ui.subtext)),
                        ]),
                      ),
                    ),
                  ),
            children: [
              for (final (i, c) in chars.indexed)
                ReorderableDelayedDragStartListener(
                  key: ValueKey(c.id),
                  index: i,
                  child: Padding(padding: const EdgeInsets.only(right: 8), child: chip(c)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
