import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../widgets/app_chrome.dart';
import '../widgets/game_widgets.dart';
import '../widgets/maple_widgets.dart';
import 'ai_screen.dart';
import 'character_screen.dart';
import 'crystal_screen.dart';
import 'game_detail_screen.dart';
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
  int _charIndex = 0;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final maple = MapleScope.of(context);
    final chars = store.characters;
    if (_charIndex >= chars.length) _charIndex = 0;
    final char = chars.isEmpty ? null : chars[_charIndex];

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
                    index: _charIndex,
                    onChanged: (i) => setState(() => _charIndex = i),
                    onAdd: maple == null
                        ? null
                        : maple.hasKey
                            ? () => showCharacterSearch(context, maple)
                            : () => _openSettings(context),
                  ),
                if (g != null) CrystalHeroCard(g),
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
                  _Tab.chores => _chores(context),
                  _Tab.crystal => _crystal(context),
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

  List<Widget> _chores(BuildContext context) {
    final store = StoreScope.of(context);
    final g = store.findMapleGame();
    final now = DateTime.now();
    List<Chore> of(ChorePeriod p) => g?.chores.where((c) => c.period == p && !c.isBoss).toList() ?? [];
    final daily = of(ChorePeriod.daily);
    final weekly = of(ChorePeriod.weekly);
    String count(List<Chore> l) => '${l.where((c) => g!.isChoreDone(c, now)).length}/${l.length}';
    final others = store.games.where((x) => x != g).toList();

    return [
      const EventSection(),
      AppSection(
        title: g == null ? '일일 숙제' : '일일 숙제 · 매일 ${g.resetHour}시 초기화',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (daily.isNotEmpty) CountBadge(count(daily)),
          AddButton(tooltip: '일일 숙제 추가', onPressed: () => showChoreEditor(context, store.mapleGame())),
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
            onPressed: () => showChoreEditor(context, store.mapleGame(), period: ChorePeriod.weekly),
          ),
        ]),
        child: weekly.isEmpty
            ? const EmptyHint('예: 길드 컨텐츠, 에픽 던전 · 보스는 결정석 탭에서')
            : Column(children: weekly.map((c) => ChoreTile(game: g!, chore: c)).toList()),
      ),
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

  List<Widget> _crystal(BuildContext context) {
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
                  onPressed: () => showBossChoreEditor(context, store.mapleGame()),
                  child: const Text('보스 선택하기'),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    return [CrystalBody(g, summary: false)];
  }

  List<Widget> _growth(MapleCharacter? c) {
    if (c == null) {
      return const [AppSection(child: EmptyHint('캐릭터를 추가하면 레벨·전투력 변화와 장비를 볼 수 있어요'))];
    }
    return [CharacterGrowthSection(c), SymbolSection(c), CharacterGearSection(c)];
  }

  List<Widget> _goals(BuildContext context, MapleCharacter? c) {
    final store = StoreScope.of(context);
    final g = store.findMapleGame();
    final manual = g?.goals.where((x) => x.autoMetric == null).toList() ?? [];
    return [
      if (c != null) CharacterGoalsSection(c),
      CrystalGoalSection(g ?? store.crystalGame() ?? store.mapleGame()),
      AppSection(
        title: '직접 기록하는 목표',
        trailing: AddButton(tooltip: '목표 추가', onPressed: () => showGoalEditor(context, store.mapleGame())),
        child: manual.isEmpty
            ? const EmptyHint('예: 스타포스 22성, 유니온 8000 — 현재값을 직접 고쳐가며 기록')
            : Column(children: manual.map((x) => GoalTile(game: g!, goal: x)).toList()),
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

/// 캐릭터 칩 가로줄 (아바타 칸은 quest 바탕) + 맨 끝 "캐릭터 추가". 길게 누르면 삭제
class _CharacterChips extends StatelessWidget {
  const _CharacterChips({required this.chars, required this.index, required this.onChanged, this.onAdd});

  final List<MapleCharacter> chars;
  final int index;
  final ValueChanged<int> onChanged;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final maple = MapleScope.of(context);
    return SizedBox(
      height: 64,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (final (i, c) in chars.indexed)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Material(
                  color: Ui.card,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: i == index ? Ui.text : Ui.line, width: i == index ? 1.5 : 1),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => onChanged(i),
                    onLongPress: () => confirmDeleteCharacter(context, c),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
                      child: Row(children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: Ui.quest, borderRadius: BorderRadius.circular(12)),
                          clipBehavior: Clip.antiAlias,
                          child: NexonImage(c.image, size: 40),
                        ),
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
                ),
              ),
            if (onAdd != null)
              Material(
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
                      Text('캐릭터 추가', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Ui.subtext)),
                    ]),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
