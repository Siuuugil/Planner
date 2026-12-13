import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../widgets/game_widgets.dart';
import '../widgets/maple_widgets.dart';
import 'ai_screen.dart';
import 'character_screen.dart';
import 'crystal_screen.dart';
import 'game_detail_screen.dart';
import 'settings_screen.dart';
import 'symbol_event_sections.dart';

enum _Tab { chores, crystal, growth, goals }

/// 메이플 탭: 캐릭터 카드 + [숙제 | 결정석 | 성장 | 목표]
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

    return AppScaffold(
      title: '메이플',
      actions: [
        IconButton(
          tooltip: 'AI 메이플 코치',
          icon: Icon(Icons.auto_awesome, color: Ui.purple),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AiScreen())),
        ),
        if (maple != null && chars.isNotEmpty)
          IconButton(
            tooltip: '캐릭터 추가',
            icon: const Icon(Icons.person_add_alt),
            onPressed: maple.hasKey ? () => showCharacterSearch(context, maple) : () => _openSettings(context),
          ),
        if (char != null)
          IconButton(
            tooltip: '${char.name} 삭제',
            icon: const Icon(Icons.person_remove_alt_1_outlined),
            onPressed: () => confirmDeleteCharacter(context, char),
          ),
      ],
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          if (chars.isEmpty)
            _NoCharacter(maple: maple, openSettings: () => _openSettings(context))
          else
            _CharacterPager(
              chars: chars,
              index: _charIndex,
              onChanged: (i) => setState(() => _charIndex = i),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: SegmentedButton<_Tab>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: _Tab.chores, label: Text('숙제')),
                ButtonSegment(value: _Tab.crystal, label: Text('결정석')),
                ButtonSegment(value: _Tab.growth, label: Text('성장')),
                ButtonSegment(value: _Tab.goals, label: Text('목표')),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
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
    return [CrystalBody(g)];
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

/// 캐릭터 카드 (여러 개면 좌우로 넘김)
/// 캐릭터 카드 넘기기: 손가락·마우스 드래그, 좌우 화살표(PC), 아래 점 누르기
class _CharacterPager extends StatefulWidget {
  const _CharacterPager({required this.chars, required this.index, required this.onChanged});

  final List<MapleCharacter> chars;
  final int index;
  final ValueChanged<int> onChanged;

  @override
  State<_CharacterPager> createState() => _CharacterPagerState();
}

class _CharacterPagerState extends State<_CharacterPager> {
  late final _ctrl = PageController(initialPage: widget.index, viewportFraction: 0.92);

  @override
  void didUpdateWidget(covariant _CharacterPager old) {
    super.didUpdateWidget(old);
    // 캐릭터를 지우거나 바깥에서 번호가 바뀌면 그 자리로
    if (_ctrl.hasClients && (_ctrl.page?.round() ?? widget.index) != widget.index) {
      _ctrl.jumpToPage(widget.index);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (i < 0 || i >= widget.chars.length) return;
    _ctrl.animateToPage(i, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final chars = widget.chars, index = widget.index;
    final many = chars.length > 1;
    return Column(
      children: [
        SizedBox(
          height: 132,
          child: Stack(
            alignment: Alignment.center,
            children: [
              ScrollConfiguration(
                // PC: 마우스·트랙패드로 끌어도 넘어가게 (Flutter 데스크톱 기본은 터치만)
                behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                child: PageView.builder(
                  controller: _ctrl,
                  padEnds: !many,
                  itemCount: chars.length,
                  onPageChanged: widget.onChanged,
                  itemBuilder: (_, i) => _CharacterCard(chars[i]),
                ),
              ),
              if (many && index > 0)
                Positioned(
                  left: 0,
                  child: _Arrow(icon: Icons.chevron_left, tooltip: '이전 캐릭터', onTap: () => _go(index - 1)),
                ),
              if (many && index < chars.length - 1)
                Positioned(
                  right: 0,
                  child: _Arrow(icon: Icons.chevron_right, tooltip: '다음 캐릭터', onTap: () => _go(index + 1)),
                ),
            ],
          ),
        ),
        if (many)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < chars.length; i++)
                  Tooltip(
                    message: chars[i].name,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => _go(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                        child: Container(
                          width: i == index ? 16 : 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: i == index ? Ui.text : Ui.ring,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: Ui.card.withValues(alpha: 0.85),
        shape: const CircleBorder(),
        elevation: 2,
        child: IconButton(visualDensity: VisualDensity.compact, tooltip: tooltip, icon: Icon(icon), onPressed: onTap),
      );
}

class _CharacterCard extends StatelessWidget {
  const _CharacterCard(this.c);

  final MapleCharacter c;

  @override
  Widget build(BuildContext context) {
    final maple = MapleScope.of(context);
    final busy = maple?.busy.contains(c.id) ?? false;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Material(
        color: Ui.card,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => CharacterScreen(characterId: c.id)),
          ),
          onLongPress: () => confirmDeleteCharacter(context, c),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
            child: Row(
              children: [
                Container(
                  decoration: BoxDecoration(color: Ui.field, borderRadius: BorderRadius.circular(14)),
                  child: NexonImage(c.image, size: 96),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Ui.title(19)),
                      Text('${c.job} · ${c.world}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: Ui.subtext)),
                      const SizedBox(height: 8),
                      Text.rich(
                        TextSpan(children: [
                          TextSpan(text: 'Lv.${c.level} '),
                          TextSpan(
                            text: '${c.expRate.toStringAsFixed(2)}%',
                            style: TextStyle(color: Ui.accent, fontSize: 13),
                          ),
                        ]),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      GaugeBar(value: c.expRate / 100, height: 6),
                      if (c.combatPower != null) ...[
                        const SizedBox(height: 4),
                        Text('전투력 ${koreanNumber(c.combatPower!)}',
                            style: TextStyle(fontSize: 12.5, color: Ui.subtext)),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '갱신',
                  onPressed: busy || maple == null ? null : () => runNexon(context, () => maple.refresh(c)),
                  icon: busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(Icons.refresh, color: Ui.subtext),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
