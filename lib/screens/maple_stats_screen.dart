import 'package:flutter/material.dart';

import '../ai/context.dart' show levelPerDay;
import '../data/maple_stats.dart';
import '../data/store_scope.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../ui/growth_chart.dart';
import '../ui/kit.dart';
import '../widgets/crystal_trend.dart';
import '../widgets/maple_widgets.dart';

/// 메이플 통계: 캐릭터 고르기 → 이번 달 번 메소 → 주간 결정석 → 이번 주 진행 → 보스별 수익 → 성장
class MapleStatsScreen extends StatefulWidget {
  const MapleStatsScreen({super.key, this.who});

  /// 처음에 고를 캐릭터 이름 (null = 전체)
  final String? who;

  @override
  State<MapleStatsScreen> createState() => _MapleStatsScreenState();
}

class _MapleStatsScreenState extends State<MapleStatsScreen> {
  late String? _who = widget.who;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = DateTime.now();
    final g = store.crystalGame() ?? store.findMapleGame();
    final names = {
      for (final c in store.activeCharacters) c.name,
      if (g != null && store.characters.isEmpty)
        for (final c in g.chores)
          if (c.isBoss) ?c.charName,
    }.toList();
    final who = names.contains(_who) ? _who : null;
    final chars = [for (final c in store.activeCharacters) if (who == null || c.name == who) c];
    return AppScaffold(
      title: '메이플 통계',
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (names.length > 1)
            SizedBox(
              height: 56,
              child: SideScroll(child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                children: [
                  for (final n in [null, ...names])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        showCheckmark: false,
                        label: Text(n ?? '전체'),
                        selected: n == who,
                        labelStyle: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w600, color: n == who ? Ui.onText : Ui.text),
                        onSelected: (_) => setState(() => _who = n),
                      ),
                    ),
                ],
              )),
            ),
          if (g != null) ...[
            _IncomeHero(MapleIncome(store, g, now, who: who)),
            CrystalTrendCard(g, key: ValueKey(who), who: who),
            if (who == null) _WeekProgress(g, now, onPick: (n) => setState(() => _who = n)),
            _BossRanking(incomeByBoss(store, g, now, who: who)),
          ],
          if (who == null && chars.length > 1)
            _GrowthCompare(chars, now, onPick: (c) => setState(() => _who = c.name))
          else
            for (final c in chars) _GrowthDetail(c, now, key: ValueKey(c.id)),
          if (g == null && chars.isEmpty)
            const AppSection(child: EmptyHint('메이플 탭에서 캐릭터를 추가하고 보스를 체크하면 통계가 쌓여요')),
        ],
      ),
    );
  }
}

class _IncomeHero extends StatelessWidget {
  const _IncomeHero(this.s);

  final MapleIncome s;

  @override
  Widget build(BuildContext context) {
    final month = s.month(), last = s.month(1);
    final bg = Ui.questLine.withValues(alpha: 0.6);
    MiniStat mini(String v, String l) => MiniStat(value: v, label: l, bg: bg, fg: Ui.questText, sub: Ui.questSub);
    return QuestCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${s.now.month}월에 번 메소 · ${s.who ?? '캐릭터 전체'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: Ui.questSub, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(koreanNumber(month),
            style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: -1, fontFeatures: Ui.tabular)),
        Text(
          last == 0
              ? '주간 보스 + 월간 보스'
              : month == last
                  ? '지난달과 똑같이 벌었어요'
              : month > last
                  ? '지난달(${koreanNumber(last)})보다 ${koreanNumber(month - last)} 더 벌었어요'
                  : '지난달 ${koreanNumber(last)}까지 ${koreanNumber(last - month)} 남았어요',
          style: const TextStyle(fontSize: 13, color: Ui.questGold, fontFeatures: Ui.tabular),
        ),
        const SizedBox(height: 14),
        Row(children: [
          mini(s.weekAverage == null ? '—' : shortMeso(s.weekAverage!), '주 평균'),
          const SizedBox(width: 8),
          mini(shortMeso(s.bestWeek), '최고 주'),
          const SizedBox(width: 8),
          mini(shortMeso(s.total), '모두 합쳐'),
        ]),
      ]),
    );
  }
}

/// 이번 주 캐릭터별 보스 진행
class _WeekProgress extends StatelessWidget {
  const _WeekProgress(this.g, this.now, {required this.onPick});

  final Game g;
  final DateTime now;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final by = <String, List<Chore>>{};
    for (final c in g.activeChores) {
      if (c.isBoss && !g.isMonthly(c) && c.charName != null) by.putIfAbsent(c.charName!, () => []).add(c);
    }
    if (by.isEmpty) return const SizedBox.shrink();
    int sum(Iterable<Chore> l) => l.fold(0, (a, c) => a + g.bossIncome(c));
    final rows = by.entries.toList()..sort((a, b) => sum(b.value).compareTo(sum(a.value)));
    return AppSection(
      title: '이번 주 보스 진행',
      child: Column(children: [
        for (final e in rows)
          () {
            final done = e.value.where((c) => g.isChoreDone(c, now)).toList();
            return InkWell(
              onTap: () => onPick(e.key),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 9, 16, 9),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                        child: Text(e.key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600))),
                    Text('${done.length}/${e.value.length}',
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, fontFeatures: Ui.tabular)),
                  ]),
                  const SizedBox(height: 6),
                  GaugeBar(value: done.length / e.value.length, height: 6),
                  const SizedBox(height: 4),
                  Text(
                      done.length == e.value.length
                          ? '다 잡았어요 · ${koreanNumber(sum(done))}'
                          : '${koreanNumber(sum(done))} 벌고 ${koreanNumber(sum(e.value) - sum(done))} 남음',
                      style: TextStyle(fontSize: 12.5, color: Ui.subtext, fontFeatures: Ui.tabular)),
                ]),
              ),
            );
          }(),
      ]),
    );
  }
}

/// 어느 보스가 제일 벌어 줬나
class _BossRanking extends StatelessWidget {
  const _BossRanking(this.list);

  final List<(String, int, int)> list;

  @override
  Widget build(BuildContext context) {
    if (list.isEmpty) return const SizedBox.shrink();
    final top = list.first.$2;
    return AppSection(
      title: '많이 벌어 준 보스',
      subtitle: '최근 12주 · 지금 보스 목록에 있는 것만',
      child: Column(children: [
        for (final (name, meso, n) in list.take(6))
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 16, 6),
            child: Row(children: [
              BossIcon(name, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                        child: Text('$name · $n번',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                    Text(koreanNumber(meso),
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Ui.maple, fontFeatures: Ui.tabular)),
                  ]),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                        value: top == 0 ? 0 : meso / top, minHeight: 6, color: Ui.maple, backgroundColor: Ui.line),
                  ),
                ]),
              ),
            ]),
          ),
      ]),
    );
  }
}

/// 다음 레벨까지 며칠 (기록이 모자라면 null)
int? _daysToNext(MapleCharacter c) {
  final r = levelPerDay([for (final h in c.history) (date: h.date, progress: h.levelProgress)]);
  return r == null ? null : ((c.level + 1 - c.levelProgress) / r).ceil();
}

/// 캐릭터 성장 비교 (많이 큰 순)
class _GrowthCompare extends StatelessWidget {
  const _GrowthCompare(this.chars, this.now, {required this.onPick});

  final List<MapleCharacter> chars;
  final DateTime now;
  final ValueChanged<MapleCharacter> onPick;

  @override
  Widget build(BuildContext context) {
    final rows = [for (final c in chars) (c, levelGain(c, now, 30))]..sort((a, b) => (b.$2 ?? -1).compareTo(a.$2 ?? -1));
    return AppSection(
      title: '캐릭터 성장',
      subtitle: '최근 30일 동안 오른 레벨 · 누르면 그래프',
      child: Column(children: [
        for (final (c, gain) in rows)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 14),
            leading: CharacterAvatar(c.image, size: 44),
            title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
                [
                  'Lv.${c.level} ${c.expRate.toStringAsFixed(1)}%',
                  if (_daysToNext(c) case final d?) '다음 레벨까지 약 $d일',
                ].join(' · '),
                style: const TextStyle(fontFeatures: Ui.tabular)),
            trailing: Text(gain == null ? '기록 부족' : '+${gain.toStringAsFixed(2)}',
                style: TextStyle(
                    fontSize: gain == null ? 12.5 : 16,
                    fontWeight: FontWeight.w800,
                    color: gain == null || gain <= 0 ? Ui.subtext : Ui.text,
                    fontFeatures: Ui.tabular)),
            onTap: () => onPick(c),
          ),
      ]),
    );
  }
}

/// 한 캐릭터 성장 그래프 (기간·레벨/전투력)
class _GrowthDetail extends StatefulWidget {
  const _GrowthDetail(this.c, this.now, {super.key});

  final MapleCharacter c;
  final DateTime now;

  @override
  State<_GrowthDetail> createState() => _GrowthDetailState();
}

class _GrowthDetailState extends State<_GrowthDetail> {
  int _days = 30;
  bool _combat = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.c, now = widget.now;
    final from = DateTime(now.year, now.month, now.day - _days);
    final h = [
      for (final x in c.history)
        if ((_days == 0 || !DateTime.parse(x.date).isBefore(from)) && (!_combat || x.combatPower != null)) x,
    ];
    final next = _daysToNext(c);
    String gain(int d) => switch (levelGain(c, now, d)) { null => '—', final v => '+${v.toStringAsFixed(2)}' };
    MiniStat mini(String v, String l) => MiniStat(value: v, label: l, bg: Ui.soft, fg: Ui.text, sub: Ui.subtext);
    return AppSection(
      title: '${c.name} 성장',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            mini(gain(7), '7일 레벨'),
            const SizedBox(width: 8),
            mini(gain(30), '30일 레벨'),
            const SizedBox(width: 8),
            mini(next == null ? '—' : '약 $next일', '다음 레벨'),
          ]),
          const SizedBox(height: 12),
          SegTabs<bool>(
              items: const [(false, '레벨'), (true, '전투력')], value: _combat, onChanged: (v) => setState(() => _combat = v)),
          const SizedBox(height: 8),
          SegTabs<int>(
              items: const [(30, '30일'), (90, '90일'), (365, '1년'), (0, '전부')],
              value: _days,
              onChanged: (v) => setState(() => _days = v)),
          const SizedBox(height: 14),
          GrowthChart(
            key: ValueKey((_days, _combat)),
            dates: [for (final x in h) x.date],
            values: [for (final x in h) _combat ? x.combatPower!.toDouble() : x.levelProgress],
            format: _combat ? koreanNumber : (v) => 'Lv.${v.toStringAsFixed(2)}',
            color: _combat ? Ui.purple : Ui.accent,
          ),
        ]),
      ),
    );
  }
}
