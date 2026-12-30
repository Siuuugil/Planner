import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../widgets/app_chrome.dart';
import '../widgets/game_widgets.dart';
import '../widgets/maple_widgets.dart';
import '../widgets/undo.dart';
import 'ai_screen.dart';
import 'character_screen.dart';
import 'crystal_screen.dart';
import 'game_detail_screen.dart';
import 'maple_api_sections.dart';
import 'maple_stats_screen.dart';
import 'score_section.dart';
import 'settings_screen.dart';
import 'symbol_event_sections.dart';

enum _Tab { chores, crystal, goals, growth }

/// A안 메이플: 캐릭터 칩 → 결정석 카드(퀘스트 판) → [숙제 | 보스 | 목표 | 성장]
class MapleScreen extends StatefulWidget {
  const MapleScreen({super.key});

  @override
  State<MapleScreen> createState() => _MapleScreenState();
}

class _MapleScreenState extends State<MapleScreen> {
  _Tab _tab = _Tab.chores;

  /// 고른 캐릭터 (순서를 바꿔도 그대로 있게 id로)
  String? _charId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final maple = MapleScope.of(context);
    final chars = store.characters;
    final char = store.characterById(_charId) ?? chars.firstOrNull;

    final worlds = {for (final c in chars) c.world}.where((w) => w.isNotEmpty).join(' · ');
    final g = store.crystalGame() ?? store.findMapleGame();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                ScreenHeader(
                  over: worlds.isEmpty ? null : worlds,
                  title: '메이플',
                  actions: [
                    IconButton(
                      tooltip: 'AI 메이플 코치',
                      icon: Icon(Icons.auto_awesome_outlined, color: Ui.purple),
                      onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AiScreen())),
                    ),
                    IconButton(
                      tooltip: '메이플 통계',
                      icon: const Icon(Icons.bar_chart_rounded),
                      onPressed: () =>
                          Navigator.push(context, MaterialPageRoute(builder: (_) => const MapleStatsScreen())),
                    ),
                    if (char != null)
                      IconButton(
                        tooltip: '캐릭터 정보',
                        icon: const Icon(Icons.person_outline),
                        onPressed: () => Navigator.push(
                            context, MaterialPageRoute(builder: (_) => CharacterScreen(characterId: char.id))),
                      ),
                  ],
                ),
                if (chars.isEmpty)
                  _NoCharacter(maple: maple, openSettings: () => _openSettings(context))
                else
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
                    onTap: () =>
                        Navigator.push(context, MaterialPageRoute(builder: (_) => const CrystalScreen())),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: SegTabs<_Tab>(
                    items: const [
                      (_Tab.chores, '숙제'),
                      (_Tab.crystal, '보스'),
                      (_Tab.goals, '목표'),
                      (_Tab.growth, '성장'),
                    ],
                    value: _tab,
                    onChanged: (t) => setState(() => _tab = t),
                  ),
                ),
                ...switch (_tab) {
                  _Tab.chores => _chores(context, char),
                  _Tab.crystal => _crystal(context, char),
                  _Tab.growth => _growth(char),
                  _Tab.goals => _goals(context, char),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openSettings(BuildContext context) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));

  /// 고른 캐릭터의 숙제 + 모든 캐릭터 공통 숙제
  List<Widget> _chores(BuildContext context, MapleCharacter? char) {
    final store = StoreScope.of(context);
    final g = store.findMapleGame();
    final now = DateTime.now();
    final names = {for (final c in store.characters) c.name};
    final plain = g?.chores.where((c) => !c.isBoss).toList() ?? [];
    // 캐릭터 목록에 없는 이름의 숙제도 공통에 보여 준다 (숨어 버리지 않게)
    final common = char == null ? <Chore>[] : plain.where((c) => !names.contains(c.charName)).toList();
    List<Chore> of(ChorePeriod p) =>
        plain.where((c) => c.period == p && (char == null || c.charName == char.name)).toList();
    final daily = of(ChorePeriod.daily);
    final weekly = of(ChorePeriod.weekly);
    String count(List<Chore> l) => '${l.where((c) => g!.isChoreDone(c, now)).length}/${l.length}';
    final others = store.games.where((x) => x != g).toList();

    return [
      if (char != null) SchedulerSection(char, key: ValueKey(char.id)),
      AppSection(
        title: g == null ? '일일 숙제' : '일일 숙제 · 매일 ${g.resetHour}시 초기화',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (daily.isNotEmpty) CountBadge(count(daily)),
          AddButton(tooltip: '일일 숙제 추가', onPressed: () => showChoreEditor(context, store.mapleGame(), charName: char?.name)),
        ]),
        child: daily.isEmpty
            ? const EmptyHint('예: 몬스터 파크, 우르스, 아케인리버 일일 퀘스트')
            : Column(children: daily.map((c) => ChoreTile(game: g!, chore: c)).toList()),
      ),
      AppSection(
        title: g == null
            ? '주간 숙제'
            : '주간 숙제 · ${weekdayNames[g.weeklyResetWeekday - 1]}요일 ${g.resetHour}시 초기화',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (weekly.isNotEmpty) CountBadge(count(weekly)),
          AddButton(
            tooltip: '주간 숙제 추가',
            onPressed: () => showChoreEditor(context, store.mapleGame(), period: ChorePeriod.weekly, charName: char?.name),
          ),
        ]),
        child: weekly.isEmpty
            ? const EmptyHint('예: 길드 컨텐츠, 에픽 던전 · 보스는 보스 탭에서')
            : Column(children: weekly.map((c) => ChoreTile(game: g!, chore: c)).toList()),
      ),
      if (common.isNotEmpty)
        AppSection(
          title: '모든 캐릭터 공통',
          subtitle: '한 번 체크하면 끝이에요. 캐릭터마다 따로 하는 숙제라면 나누세요',
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            CountBadge(count(common)),
            SectionLink('캐릭터별로 나누기', onTap: () => _splitCommon(context, g!, common, char!)),
          ]),
          child: Column(children: common.map((c) => ChoreTile(game: g!, chore: c)).toList()),
        ),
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

  /// 공통 숙제를 고른 캐릭터들 것으로 나눈다
  Future<void> _splitCommon(BuildContext context, Game g, List<Chore> common, MapleCharacter char) async {
    final store = StoreScope.read(context);
    final names = {char.name, for (final c in store.characters) c.name};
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
    return [CrystalBody(g, summary: false, charName: char?.name)];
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
class _NoCharacter extends StatelessWidget {
  const _NoCharacter({required this.maple, required this.openSettings});

  final MapleService? maple;
  final VoidCallback openSettings;

  @override
  Widget build(BuildContext context) {
    final hasKey = maple?.hasKey ?? false;
    return AppSection(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('내 캐릭터 불러오기', style: Ui.title(18)),
          const SizedBox(height: 6),
          Text(
            hasKey
                ? '닉네임으로 검색하면 레벨·전투력이 자동으로 기록되고 목표에 반영돼요.'
                : '넥슨 Open API 키를 넣으면 닉네임으로 캐릭터를 불러올 수 있어요.',
            style: TextStyle(color: Ui.subtext, height: 1.45),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: maple == null
                ? null
                : hasKey
                    ? () => showCharacterSearch(context, maple!)
                    : openSettings,
            child: Text(hasKey ? '닉네임으로 검색' : 'API 키 입력하기'),
          ),
        ],
      ),
    );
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
