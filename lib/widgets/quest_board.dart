import 'package:flutter/material.dart';

import '../data/store_scope.dart';
import '../maple/chore_rows.dart';
import '../maple/event_groups.dart';
import '../models/game.dart';
import '../ui/kit.dart';
import '../ui/maple_kit.dart';

/// 오늘 화면의 메이플 판 (시안 2026-12-30): 캐릭터마다 숙제 점과 남은 수. 누르면 메이플 탭
class QuestBoard extends StatelessWidget {
  const QuestBoard({super.key, required this.now, required this.onTap});

  final DateTime now;
  final VoidCallback onTap;

  static const _w6 = FontWeight.w600, _w7 = FontWeight.w700;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final g = store.findMapleGame() ?? store.crystalGame();
    final cells = g == null ? const <ChoreCell>[] : choreCells(g, store.activeCharacters);
    final boss = g == null ? const <Chore>[] : [for (final c in g.activeChores) if (c.isBoss && !g.isMonthly(c)) c];
    final small = mapleText(12, _w6, Ui.questSub);
    if (g == null || (cells.isEmpty && boss.isEmpty)) {
      return _Panel(onTap: onTap, children: [
        _head('메이플', store.characters.isEmpty ? '캐릭터를 넣으면 여기에 나와요' : '숙제를 정하면 여기에 나와요', small),
      ]);
    }
    final daily = DateTime(g.periodStart(ChorePeriod.daily, now).year, g.periodStart(ChorePeriod.daily, now).month,
        g.periodStart(ChorePeriod.daily, now).day + 1, g.resetHour);
    final w = g.periodStart(ChorePeriod.weekly, now);
    final same = daily == DateTime(w.year, w.month, w.day + 7, g.resetHour);
    int left(Iterable<ChoreCell> l) => l.where((c) => !c.done(g, now)).length;
    int bossLeft(Iterable<Chore> l) => l.where((c) => !g.isChoreDone(c, now)).length;
    final d = left(cells.where((c) => c.period == ChorePeriod.daily)), wk = left(cells) - d, b = bossLeft(boss);
    final counts = [
      if (same) '숙제 ${d + wk}칸' else ...['오늘 $d칸', if (wk > 0) '이번 주 $wk칸'],
      if (boss.isNotEmpty) '보스 $b마리',
    ].join(' · ');
    final earned = boss.where((c) => g.isChoreDone(c, now)).fold(0, (a, c) => a + g.bossIncome(c));
    final total = boss.fold(0, (a, c) => a + g.bossIncome(c));
    final ending = starsEndingOn(g, now).length;
    return _Panel(onTap: onTap, children: [
      _head('${resetLabel(daily, now)}까지', counts, small),
      for (final col in charCols(store.activeCharacters))
        _char(g, col, [for (final c in cells) if (col.char == null || c.charName == col.name) c],
            [for (final c in boss) if (col.char == null || c.charName == col.name) c]),
      if (total > 0 || ending > 0)
        Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: Ui.questLine))),
          child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 10, children: [
            Text.rich(
              TextSpan(children: [
                const TextSpan(text: '결정석 '),
                TextSpan(text: wonText(earned), style: const TextStyle(color: Ui.questGold, fontWeight: _w7)),
                TextSpan(text: ' / ${wonText(total)}'),
              ]),
              style: mapleText(12.5, _w6, Ui.questSub),
            ),
            if (ending > 0) Text('오늘 끝나는 이벤트 $ending개', style: mapleText(12.5, _w6, Ui.questSub)),
          ]),
        ),
    ]);
  }

  /// 점과 글이 한 줄에 서야 해서 글자는 1.3배까지만 키운다
  static Widget _clamp(Widget child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.3, child: child);

  Widget _head(String title, String sub, TextStyle small) => Row(spacing: 10, children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xFF2C2445), borderRadius: BorderRadius.circular(11)),
          child: const CustomPaint(size: Size.square(20), painter: _Leaf()),
        ),
        Text(title, style: mapleText(16, _w7, Ui.questText)),
        Expanded(child: Text(sub, textAlign: TextAlign.right, style: small)),
      ]);

  Widget _char(Game g, CharCol col, List<ChoreCell> cells, List<Chore> boss) {
    final n = cells.where((c) => !c.done(g, now)).length, b = boss.where((c) => !g.isChoreDone(c, now)).length;
    return Padding(
      padding: const EdgeInsets.only(top: 11),
      child: Row(spacing: 9, children: [
        CharMark(col, size: 24, radius: 8, font: 12),
        SizedBox(
          width: 62,
          child: Text(col.name,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: mapleText(13.5, FontWeight.w400, Ui.questText)),
        ),
        Expanded(
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (final c in cells)
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.done(g, now) ? Ui.questGold : null,
                  border: Border.all(color: c.done(g, now) ? Ui.questGold : Ui.questSub, width: 1.5),
                ),
              ),
          ]),
        ),
        Text(n + b == 0 ? '끝' : [if (n > 0) '숙제 $n', if (b > 0) '보스 $b'].join(' · '),
            style: mapleText(12.5, _w6, Ui.questSub)),
      ]),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.onTap, required this.children});

  final VoidCallback onTap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => QuestBoard._clamp(Material(
        color: Ui.quest,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      ));
}

/// 단풍잎
class _Leaf extends CustomPainter {
  const _Leaf();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 24);
    final p = Path()..moveTo(12, 2.5);
    for (final (x, y) in const [
      (1.9, 3.8), (3.4, -1.3), (-.6, 3.8), (3.8, 1.0), (-2.8, 2.7), (2.1, 2.4), (-4.0, .5), (.4, 3.5), (-3.4, -1.7), //
    ]) {
      p.relativeLineTo(x, y);
    }
    p.lineTo(12, 21.5);
    for (final (x, y) in const [
      (-.8, -4.3), (-3.4, 1.7), (.4, -3.5), (-4.0, -.5), (2.1, -2.4), (-2.8, -2.7), (3.8, -1.0), (-.6, -3.8), (3.4, 1.3), //
    ]) {
      p.relativeLineTo(x, y);
    }
    canvas
      ..drawPath(p..close(), Paint()..color = Ui.questGold)
      ..drawLine(
          const Offset(12, 9),
          const Offset(12, 21),
          Paint()
            ..color = const Color(0xFF1E1830)
            ..strokeWidth = 1.2);
  }

  @override
  bool shouldRepaint(_Leaf old) => false;
}
