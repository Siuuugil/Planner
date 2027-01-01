import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../maple/boss_cuts.dart';
import '../maple/maple_service.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../ui/maple_kit.dart';
import '../widgets/game_widgets.dart';
import '../widgets/undo.dart';
import 'character_chips.dart';
import 'crystal_screen.dart';
import 'maple_api_sections.dart';

/// 메이플 보스 칸 (시안 2026-12-30): [BossWeek] 이번 주 · [BossReach] 어디까지 잡나.

const _w5 = FontWeight.w500, _w6 = FontWeight.w600, _w7 = FontWeight.w700, _w8 = FontWeight.w800;

/// 이번 주기가 끝나는 날을 말로: '내일 밤까지' '12월 31일 밤까지'
String _untilLabel(DateTime end, DateTime now) {
  final last = end.hour == 0 ? DateTime(end.year, end.month, end.day - 1) : end;
  final d = DateTime.utc(last.year, last.month, last.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final day = d == 0 ? '오늘' : (d == 1 ? '내일' : DateFormat('M월 d일').format(last));
  return end.hour == 0 ? '$day 밤까지' : '$day ${end.hour}시까지';
}

/// 다음 주간 초기화
DateTime nextWeekly(Game g, DateTime now) {
  final s = g.periodStart(ChorePeriod.weekly, now);
  return DateTime(s.year, s.month, s.day + 7, g.resetHour);
}

/// 이번 주 결정석 한 번에: 캐릭터(와 캐릭터를 안 정한 것)마다 보스 줄
class BossWeekData {
  BossWeekData(this.g, List<MapleCharacter> chars, this.now) {
    final cols = charCols(chars);
    final weekly = [for (final c in g.activeChores) if (c.isBoss && !g.isMonthly(c)) c];
    for (final k in cols) {
      if (k.char != null) rows.add((k, _sorted([for (final c in weekly) if (c.charName == k.name) c])));
    }
    final known = {for (final c in chars) c.name};
    final rest = <String, List<Chore>>{};
    for (final c in weekly) {
      if (!known.contains(c.charName)) (rest[c.charName ?? '캐릭터 미지정'] ??= []).add(c);
    }
    for (final e in rest.entries) {
      rows.add((CharCol(e.key, e.key.characters.first, const Color(0xFFBCB3CC), null), _sorted(e.value)));
    }
  }

  final Game g;
  final DateTime now;
  final List<(CharCol, List<Chore>)> rows = [];

  /// 결정석이 비싼 보스부터 (파티로 나눠도 순서는 그대로)
  List<Chore> _sorted(List<Chore> l) {
    int price(Chore c) => g.bossById(c.bossId)?.price ?? 0;
    return l..sort((a, b) => price(b).compareTo(price(a)));
  }

  Iterable<Chore> get all => rows.expand((r) => r.$2);
  bool done(Chore c) => g.isChoreDone(c, now);
  int earned([Iterable<Chore>? l]) => (l ?? all).where(done).fold(0, (a, c) => a + g.bossIncome(c));
  int total([Iterable<Chore>? l]) => (l ?? all).fold(0, (a, c) => a + g.bossIncome(c));
  int left([Iterable<Chore>? l]) => (l ?? all).where((c) => !done(c)).length;
}

class BossWeek extends StatelessWidget {
  const BossWeek({super.key, this.wide = false});

  /// PC: 한 줄에 12개
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context), now = DateTime.now();
    final g = store.crystalGame() ?? store.findMapleGame() ?? store.mapleGame();
    final d = BossWeekData(g, store.activeCharacters, now);
    final monthly = [for (final c in g.activeChores) if (g.isMonthly(c)) c];
    final monthEnd = g.monthStart(now);
    final any = d.all.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Hero(d),
      const SizedBox(height: 12),
      if (!any && monthly.isEmpty)
        MapleCard(padding: const EdgeInsets.all(16), children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const EmptyText('매주 잡는 보스를 고르면 여기서 체크하고 결정석을 셀 수 있어요.'),
            const SizedBox(height: 8),
            WideButton('보스 고르기', onTap: () => showBossChoreEditor(context, g, charName: store.activeCharacters.firstOrNull?.name)),
          ]),
        ])
      else
        MapleCard(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2), children: [
          for (final (col, list) in d.rows) _CharBosses(d, col, list, columns: wide ? 12 : 6),
        ]),
      if (monthly.isNotEmpty) ...[
        const SizedBox(height: 20),
        SectionHead('월간 보스',
            note: _untilLabel(DateTime(monthEnd.year, monthEnd.month + 1, 1, g.resetHour), now)),
        MapleCard(padding: const EdgeInsets.fromLTRB(14, 4, 6, 4), children: [
          for (final c in monthly)
            BossLine(
              title: g.bossById(c.bossId)?.name ?? c.title,
              sub: Text('${c.charName ?? '캐릭터 미지정'} · ${wonText(g.bossIncome(c))}', style: mapleText(13, _w7, Ui.maple)),
              onLongPress: () => showBossChoreEditor(context, g, existing: c),
              trailing: MapleCheck(
                on: g.isChoreDone(c, now),
                gold: true,
                label: '${c.title} ${g.isChoreDone(c, now) ? '완료 취소' : '완료'}',
                onTap: () => store.toggleChore(g, c),
              ),
            ),
        ]),
      ],
      const SizedBox(height: 14),
      if (any || monthly.isNotEmpty)
        LinkRow('잡을 보스와 파티 인원 고르기',
            onTap: () => showBossChoreEditor(context, g, charName: store.activeCharacters.firstOrNull?.name)),
      if (MapleScope.of(context)?.hasKey ?? false)
        LinkRow('게임에 등록한 보스 가져오기',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const _BossImportScreen()))),
      LinkRow('결정석 가격표와 지난 수익',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CrystalScreen()))),
    ]);
  }
}

/// 게임 스케줄러에 등록해 둔 보스를 캐릭터마다 가져온다
class _BossImportScreen extends StatelessWidget {
  const _BossImportScreen();

  @override
  Widget build(BuildContext context) => AppScaffold(
        title: '게임에 등록한 보스',
        body: ListView(padding: const EdgeInsets.only(top: 8, bottom: 32), children: [
          for (final c in StoreScope.of(context).activeCharacters) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(c.name, style: mapleText(17, _w8, Ui.text)),
            ),
            SchedulerSection(c, key: ValueKey(c.id)),
          ],
        ]),
      );
}

class _Hero extends StatelessWidget {
  const _Hero(this.d);

  final BossWeekData d;

  @override
  Widget build(BuildContext context) {
    final e = d.earned(), a = d.total(), n = d.left();
    final sub = mapleText(13, _w6, Ui.questSub);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Ui.quest, borderRadius: BorderRadius.circular(24)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Flexible(child: Text('이번 주 결정석 · 캐릭터 전체', style: sub)),
          Text('${resetLabel(nextWeekly(d.g, d.now), d.now)} 초기화', style: sub),
        ]),
        const SizedBox(height: 6),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: wonText(e)),
            const WidgetSpan(child: SizedBox(width: 6)),
            TextSpan(text: '/ ${wonText(a)}', style: mapleText(15, _w6, Ui.questSub, spacing: 0)),
          ]),
          style: mapleText(34, _w8, Ui.questText, height: 1.1, spacing: -1),
        ),
        const SizedBox(height: 14),
        QuestBar(value: a == 0 ? 0 : e / a),
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(
            children: a == 0
                ? const [TextSpan(text: '아직 고른 보스가 없어요')]
                : n == 0
                    ? const [TextSpan(text: '이번 주 보스를 다 잡았어요')]
                    : [
                        const TextSpan(text: '남은 '),
                        TextSpan(text: '$n마리', style: const TextStyle(color: Ui.questText, fontWeight: _w7)),
                        const TextSpan(text: '를 못 잡으면 '),
                        TextSpan(text: wonText(a - e), style: const TextStyle(color: Ui.questGold, fontWeight: _w7)),
                        const TextSpan(text: '이 사라져요'),
                      ],
          ),
          style: mapleText(13.5, _w6, Ui.questSub),
        ),
      ]),
    );
  }
}

/// 보라 판 위의 금색 막대 (높이 8)
class QuestBar extends StatelessWidget {
  const QuestBar({super.key, required this.value});

  final double value;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: Container(
          height: 8,
          color: Ui.questLine,
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: value.clamp(0.0, 1.0),
            child: Container(
                decoration: BoxDecoration(color: Ui.questGold, borderRadius: BorderRadius.circular(3))),
          ),
        ),
      );
}

/// 보스 그림 · 이름 · 아랫줄 · 오른쪽
class BossLine extends StatelessWidget {
  const BossLine({super.key, required this.title, required this.sub, this.trailing, this.onTap, this.onLongPress});

  final String title;
  final Widget sub;
  final Widget? trailing;
  final VoidCallback? onTap, onLongPress;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(spacing: 12, children: [
              BossFace(title, radius: 13),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: mapleText(15.5, _w6, Ui.text)),
                  sub,
                ]),
              ),
              ?trailing,
            ]),
          ),
        ),
      );
}

/// 캐릭터 한 명의 보스 격자
class _CharBosses extends StatelessWidget {
  const _CharBosses(this.d, this.col, this.list, {required this.columns});

  final BossWeekData d;
  final CharCol col;
  final List<Chore> list;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final left = d.left(list), done = list.length - left;
    final over = list.length > weeklyBossLimit;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(spacing: 10, children: [
          CharMark(col),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(col.name, style: mapleText(15, _w7, Ui.text)),
              Text(
                list.isEmpty
                    ? '고른 보스가 없어요'
                    : '${left > 0 ? '$left마리 남음' : '다 잡음'} · 처치 $done/$weeklyBossLimit',
                style: mapleText(12, _w6, Ui.subtext),
              ),
            ]),
          ),
          if (list.isNotEmpty)
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(wonText(d.earned(list)), style: mapleText(13, _w7, Ui.maple)),
              Text('/ ${wonText(d.total(list))}', style: mapleText(12, _w6, Ui.subtext)),
            ]),
        ]),
        if (over)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: KeepWords('주간 보스는 캐릭터마다 한 주에 $weeklyBossLimit번까지만 잡을 수 있어요.', style: mapleText(12.5, _w5, Ui.red)),
          ),
        if (list.isNotEmpty) ...[
          const SizedBox(height: 8),
          LayoutBuilder(builder: (context, box) {
            const gap = 6.0;
            final w = (box.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(spacing: gap, runSpacing: gap, children: [
              for (final c in list) SizedBox(width: w, child: _BossTile(d, c, col.name)),
            ]);
          }),
        ],
      ]),
    );
  }
}

/// 격자 한 칸: 누르면 잡음, 꾹 누르면 보스 고치기
class _BossTile extends StatelessWidget {
  const _BossTile(this.d, this.c, this.who);

  final BossWeekData d;
  final Chore c;
  final String who;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final title = d.g.bossById(c.bossId)?.name ?? c.title;
    final (diff, name) = splitBossName(title);
    final on = d.done(c);
    final party = partyOf(store, c);
    final time = party == null ? null : DateFormat('HH:mm').format(party.start);
    return Semantics(
      button: true,
      checked: on,
      label: '$title ${on ? '잡음' : '안 잡음'}${time == null ? '' : ', 파티 $time'}',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => runWithUndo(store, '$who $title', () => store.toggleChore(d.g, c)),
        onLongPress: () => showBossChoreEditor(context, d.g, existing: c),
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 4),
            child: Column(spacing: 3, children: [
              BossFace(title, done: on),
              if (diff.isNotEmpty) DiffTag(diff),
              SizedBox(
                width: double.infinity,
                child: Text(shortBoss(name),
                    maxLines: 1,
                    overflow: TextOverflow.fade,
                    softWrap: false,
                    textAlign: TextAlign.center,
                    style: mapleText(11.5, _w6, on ? Ui.subtext : Ui.text)),
              ),
            ]),
          ),
          if (time != null && !on)
            Positioned(
              top: -3,
              child: Container(
                transform: Matrix4.translationValues(6, 0, 0),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: Ui.purple, borderRadius: BorderRadius.circular(7)),
                child: Text(time, style: mapleText(10.5, _w8, Ui.card)),
              ),
            ),
        ]),
      ),
    );
  }
}

// ── 어디까지 잡나 ──

/// 앱에 남은 처치 기록: (횟수, 가장 낮았던 전투력)
(int, int?) killsOf(AppStore store, Game? g, String who, String title) {
  if (g == null) return (0, null);
  final now = {for (final c in g.chores) if (c.isBoss) c.id: g.bossById(c.bossId)?.name};
  final by = {for (final c in g.chores) c.id: c.charName};
  var n = 0;
  int? low;
  for (final m in store.marks.values) {
    if (m.gameId != g.id || m.week == null || (m.who ?? by[m.choreId]) != who) continue;
    if ((m.boss ?? now[m.choreId]) != title) continue;
    n++;
    if (m.power != null && (low == null || m.power! < low)) low = m.power;
  }
  return (n, low);
}

class BossReach extends StatelessWidget {
  const BossReach({super.key, required this.char, required this.onChar, required this.onWall, this.bleed = 16});

  final MapleCharacter? char;
  final ValueChanged<String> onChar;

  /// 다음 벽으로 정한 뒤 (스펙 칸으로)
  final VoidCallback onWall;

  /// 캐릭터 줄이 넘어갈 바깥 여백 (PC는 0)
  final double bleed;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final c = char;
    if (c == null) {
      return const Padding(
        padding: EdgeInsets.only(top: 12),
        child: MapleCard(padding: EdgeInsets.all(16), children: [EmptyText('캐릭터를 넣으면 전투력으로 어디까지 잡을 수 있는지 보여 줘요.')]),
      );
    }
    final g = store.crystalGame() ?? store.findMapleGame();
    final power = c.combatPower ?? 0;
    final list = ladderFor(c.world);
    final at = list.indexWhere((b) => b.low <= power);
    final col = charCols(store.characters).firstWhere((k) => k.char?.id == c.id);
    final me = Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      color: Ui.text,
      child: Row(spacing: 10, children: [
        CharMark(col),
        Expanded(child: Text('지금 ${c.name}', style: mapleText(14, _w7, Ui.onText))),
        Text(power == 0 ? '전투력을 아직 몰라요' : '전투력 ${powerText(power)}',
            style: mapleText(12.5, _w6, Ui.onText.withValues(alpha: 0.75))),
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 16),
      CharacterChips(chars: store.characters, selected: c.id, onChanged: onChar, bleed: bleed),
      const SizedBox(height: 8),
      Material(
        color: Ui.card,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, b) in list.indexed) ...[
              if (i == at) me,
              _LadderRow(b, power, killsOf(store, g, c.name, b.title).$1,
                  line: i > 0 && i != at, onTap: () => showCutSheet(context, c.id, b, onWall)),
            ],
            if (at < 0) me,
          ]),
        ),
      ),
      const SourceText('컷은 유저 글을 옮긴 어림값이에요 ($cutPostName, $cutPostDate, 도핑하고 혼자 여유 있게 잡는 기준). 직업과 손에 따라 달라져요. 줄을 누르면 다른 근거도 같이 볼 수 있어요.'),
    ]);
  }
}

/// (글, 작은 글, 색)
(String, String?, Color) _verdict(BossCut b, int power) {
  final (l, need) = judgeCut(b, power);
  if (power <= 0) return ('모름', null, Ui.subtext);
  return switch (l) {
    CutLevel.easy => ('여유', null, Ui.green),
    CutLevel.ok => ('될 만해요', null, Ui.green),
    CutLevel.tight => ('빠듯해요', '+$need%', Ui.maple),
    CutLevel.short => ('+$need%', '더 필요', Ui.accent),
  };
}

class _Verdict extends StatelessWidget {
  const _Verdict(this.b, this.power, {this.font = 12.5});

  final BossCut b;
  final int power;
  final double font;

  @override
  Widget build(BuildContext context) {
    final (t, small, color) = _verdict(b, power);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
      Text(t, style: mapleText(font, _w7, color)),
      if (small != null) Text(small, style: mapleText(11.5, _w6, Ui.subtext)),
    ]);
  }
}

class _LadderRow extends StatelessWidget {
  const _LadderRow(this.b, this.power, this.kills, {required this.line, required this.onTap});

  final BossCut b;
  final int power, kills;
  final bool line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 66),
          margin: const EdgeInsets.symmetric(horizontal: 14),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: line ? BoxDecoration(border: Border(top: BorderSide(color: Ui.line))) : null,
          child: Row(spacing: 12, children: [
            BossFace(b.title),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  DiffTag(b.difficulty),
                  Text(b.name, style: mapleText(15, _w6, Ui.text)),
                ]),
                const SizedBox(height: 2),
                Text('컷 ${cutText(b)}${kills > 0 ? ' · $kills번 잡음' : ''}', style: mapleText(13, _w5, Ui.subtext)),
              ]),
            ),
            _Verdict(b, power),
          ]),
        ),
      );
}

/// 보스 하나의 근거 넷
Future<void> showCutSheet(BuildContext context, String charId, BossCut b, VoidCallback onWall) {
  final maple = MapleScope.of(context);
  final c0 = StoreScope.read(context).characterById(charId);
  if (maple != null && maple.hasKey && c0 != null) maple.extra.loadPractice(c0);
  return showMapleSheet(context, (sheet) {
    final store = StoreScope.of(sheet), m = MapleScope.of(sheet);
    final c = store.characterById(charId);
    if (c == null) return const SizedBox.shrink();
    final g = store.crystalGame() ?? store.findMapleGame();
    final power = c.combatPower ?? 0;
    final price = b.season ? 0 : (g ?? store.mapleGame()).priceOf(b.title);
    final score = c.scores.where((s) => s.score != null).lastOrNull;
    final dps = m?.extra.dpsOf(c);
    final (kills, low) = killsOf(store, g, c.name, b.title);
    final points = c.world.contains('챌린저스') && b.points > 0
        ? ' · 혼자 잡으면 ${NumberFormat('#,###').format(b.points)}점'
        : '';
    String? time;
    if (dps != null && b.hp != null) {
      final min = b.hp! * 1e12 / dps / 60;
      time = min < 1 ? '1분 안' : (min < 180 ? '${min.round()}분' : '${(min / 60).round()}시간');
    }
    final hp = b.hp == null ? '' : '${NumberFormat('#,###').format(b.hp!.round())}조';
    final options = wallOptions(power: power, score: score?.score, chosen: g?.walls[c.id]);
    final can = b.low > power || options.any((w) => w.key == b.title);
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 14),
        child: Row(spacing: 12, children: [
          BossFace(b.title),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
              Text(b.title, style: mapleText(19, _w7, Ui.text)),
              Text('결정석 ${price > 0 ? wonText(price) : '없음'}$points', style: mapleText(13, _w6, Ui.subtext)),
            ]),
          ),
          _Verdict(b, power, font: 15),
        ]),
      ),
      _Evidence('유저 글의 전투력 컷', cutText(b),
          '지금 ${power > 0 ? powerText(power) : '전투력을 아직 몰라요'}. $cutPostName $cutPostShort 글이고, 도핑하고 혼자 잡는 기준이에요.'),
      _Evidence(
        '유저 글의 환산 컷',
        b.score == null ? '자료 없음' : '${_trim(b.score!)}만',
        '${score == null ? '적어 둔 환산이 없어요.' : '내가 적어 둔 환산은 ${scoreText(score.score!)} (${dayText(score.date)}).'} $scorePostName 기준이에요.',
      ),
      _Evidence(
        '내 연무장 딜로 계산',
        time ?? '기록 없음',
        dps == null
            ? '게임 연무장에서 리플레이를 등록하면 채워져요.'
            : b.hp == null
                ? '이 보스는 체력 자료가 없어서 계산을 못 해요.'
                : '보스 체력 $hp를 초당 ${powerDamage(dps)}으로 나눴어요. 허수아비를 친 기록이라 실제로는 더 걸려요.',
      ),
      _Evidence(
        '내가 잡은 기록',
        kills > 0 ? '$kills번' : '없음',
        kills > 0
            ? '이 앱에 남은 완료 기록이에요.${low == null ? '' : ' 가장 낮은 전투력으로 잡은 게 ${powerText(low)}이에요.'} 파티였는지는 넥슨이 안 알려 줘요.'
            : '잡으면 그때 전투력이랑 같이 자동으로 남아요.',
      ),
      if (can) ...[
        const SizedBox(height: 8),
        WideButton('이 보스를 다음 벽으로', ink: true, onTap: () {
          setWall(store, c, Wall.boss(b));
          Navigator.pop(sheet);
          onWall();
        }),
      ],
    ]);
  });
}

/// 다음 벽을 정한다
void setWall(AppStore store, MapleCharacter c, Wall w) {
  final g = store.mapleGame();
  g
    ..mapleRev = 1
    ..walls[c.id] = w.key;
  store.commit();
}

String _trim(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

/// 52000 → '5만 2,000'
String scoreText(int v) {
  final f = NumberFormat('#,###'), e = v ~/ 10000, r = v % 10000;
  return e == 0 ? f.format(v) : (r == 0 ? '$e만' : '$e만 ${f.format(r)}');
}

/// 초당 대미지 ('7,400억')
String powerDamage(double v) {
  final f = NumberFormat('#,###');
  return v >= 1e8 ? '${f.format((v / 1e8).round())}억' : '${f.format((v / 1e4).round())}만';
}

class _Evidence extends StatelessWidget {
  const _Evidence(this.title, this.value, this.text);

  final String title, value, text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Ui.line))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 4, children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, spacing: 10, children: [
            Flexible(child: Text(title, style: mapleText(14, _w7, Ui.text))),
            Text(value, style: mapleText(14, _w7, Ui.text)),
          ]),
          KeepWords(text, style: mapleText(13, FontWeight.w400, Ui.subtext)),
        ]),
      );
}
