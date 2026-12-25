import 'package:flutter/material.dart';

import '../data/maple_stats.dart';
import '../data/store_scope.dart';
import '../models/game.dart';
import '../ui/kit.dart';
import 'maple_widgets.dart';

/// 캐릭터 구분 색 (순서째로 색약 구분 검사를 통과한 다섯). 나머지 캐릭터·예전 기록은 회색
Color charColor(Map<String, int> slots, String name) {
  const light = [0xFF257DE0, 0xFFF47230, 0xFF00B894, 0xFFF2A600, 0xFFEE7FAC];
  const dark = [0xFF338CED, 0xFFE76624, 0xFF00A888, 0xFFD28E05, 0xFFE24D8B];
  final i = slots[name];
  return i == null ? Ui.ring : Color((Ui.dark ? dark : light)[i]);
}

/// 최근 12주 결정석 수익. 전체면 캐릭터별로 쌓은 막대. 막대를 짚거나 누르면 그 주 내역이 아래에 나온다
class CrystalTrendCard extends StatefulWidget {
  const CrystalTrendCard(this.g, {super.key, this.who, this.trailing});

  final Game g;

  /// null이면 캐릭터 전체
  final String? who;
  final Widget? trailing;

  @override
  State<CrystalTrendCard> createState() => _CrystalTrendCardState();
}

class _CrystalTrendCardState extends State<CrystalTrendCard> {
  static const _n = 12;
  int _pick = _n - 1;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final s = MapleIncome(store, widget.g, DateTime.now(), who: widget.who);
    final starts = s.weekStarts(_n);
    final totals = [for (final w in starts) s.weekTotal(w)];
    final slots = colorSlots(s.earners());
    // 쌓는 순서는 색 번호 순, 회색(그 밖)은 맨 위
    int rank(String n) => slots[n] ?? 9;
    List<MapEntry<String, int>> parts(int i) =>
        s.week(starts[i]).entries.toList()..sort((a, b) => rank(a.key).compareTo(rank(b.key)));
    final maxV = totals.fold<int>(0, (a, b) => a > b ? a : b);
    final avg = s.weekAverage;
    String md(DateTime d) => '${d.month}/${d.day}';
    final picked = parts(_pick)..sort((a, b) => b.value.compareTo(a.value));
    final prev = _pick > 0 ? totals[_pick - 1] : 0;

    return AppSection(
      title: widget.who == null ? '주간 결정석' : '주간 결정석 · ${widget.who}',
      subtitle: '최근 $_n주, 주간 보스만 · 막대를 누르면 그 주 내역',
      trailing: widget.trailing,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: maxV == 0
            ? Text('보스를 체크하면 여기에 주마다 쌓여요', style: TextStyle(color: Ui.subtext, height: 1.45))
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_pick == _n - 1 ? '이번 주 (${md(starts[_pick])}부터)' : '${md(starts[_pick])} 주',
                          style: TextStyle(fontSize: 12.5, color: Ui.subtext)),
                      Text(koreanNumber(totals[_pick]), style: Ui.title(22).copyWith(fontFeatures: Ui.tabular)),
                    ]),
                  ),
                  if (prev > 0 && _pick < _n - 1)
                    Text('앞 주보다 ${totals[_pick] < prev ? '-' : '+'}${koreanNumber((totals[_pick] - prev).abs())}',
                        style: TextStyle(fontSize: 12.5, color: Ui.subtext, fontFeatures: Ui.tabular)),
                ]),
                const SizedBox(height: 12),
                SizedBox(
                  height: 140,
                  child: LayoutBuilder(builder: (context, box) {
                    const label = 18.0;
                    final h = box.maxHeight - label;
                    return Stack(children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (var i = 0; i < _n; i++)
                          Expanded(
                            child: Semantics(
                              button: true,
                              selected: i == _pick,
                              label: '${md(starts[i])} 주 ${koreanNumber(totals[i])}',
                              child: MouseRegion(
                                onEnter: (_) => setState(() => _pick = i),
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => setState(() => _pick = i),
                                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                                    Opacity(
                                      opacity: i == _pick ? 1 : 0.55,
                                      child: _Bar(
                                        height: h * totals[i] / maxV,
                                        parts: [
                                          for (final e in parts(i))
                                            (e.value, widget.who == null ? charColor(slots, e.key) : Ui.maple),
                                        ],
                                      ),
                                    ),
                                    SizedBox(
                                      height: label,
                                      child: Center(
                                        child: Text(i == _pick || (i % 4 == 0 && (i - _pick).abs() > 1) ? md(starts[i]) : '',
                                            maxLines: 1,
                                            softWrap: false,
                                            overflow: TextOverflow.visible,
                                            style: TextStyle(
                                                fontSize: 11,
                                                height: 1,
                                                fontWeight: i == _pick ? FontWeight.w700 : FontWeight.w500,
                                                color: i == _pick ? Ui.text : Ui.subtext)),
                                      ),
                                    ),
                                  ]),
                                ),
                              ),
                            ),
                          ),
                      ]),
                      if (avg != null && avg <= maxV)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: label + h * avg / maxV,
                          child: IgnorePointer(child: Container(height: 1, color: Ui.ring)),
                        ),
                    ]);
                  }),
                ),
                if (avg != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('가로선은 주 평균 ${koreanNumber(avg)} (이번 주 빼고)',
                        style: TextStyle(fontSize: 12, color: Ui.subtext, fontFeatures: Ui.tabular)),
                  ),
                if (widget.who == null && picked.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  for (final e in picked)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: charColor(slots, e.key), borderRadius: BorderRadius.circular(3))),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5))),
                        Text(koreanNumber(e.value),
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, fontFeatures: Ui.tabular)),
                        SizedBox(
                          width: 44,
                          child: Text('${(e.value * 100 / totals[_pick]).round()}%',
                              textAlign: TextAlign.right,
                              style: TextStyle(fontSize: 12.5, color: Ui.subtext, fontFeatures: Ui.tabular)),
                        ),
                      ]),
                    ),
                ],
              ]),
      ),
    );
  }
}

/// 쌓은 막대 하나 (칸 사이 2px, 위 모서리만 둥글게)
class _Bar extends StatelessWidget {
  const _Bar({required this.height, required this.parts});

  final double height;

  /// 아래부터 (값, 색)
  final List<(int, Color)> parts;

  @override
  Widget build(BuildContext context) {
    if (parts.isEmpty) return Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 3), color: Ui.line);
    return Container(
      height: height < 3 ? 3 : height,
      constraints: const BoxConstraints(maxWidth: 24),
      margin: const EdgeInsets.symmetric(horizontal: 3),
      decoration: const BoxDecoration(borderRadius: BorderRadius.vertical(top: Radius.circular(4))),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        for (final (i, p) in parts.reversed.indexed)
          Expanded(
            flex: (p.$1 ~/ 10000).clamp(1, 1 << 30),
            child: Container(
              decoration: BoxDecoration(
                color: p.$2,
                border: i == 0 || height < 24 ? null : Border(top: BorderSide(color: Ui.card, width: 2)),
              ),
            ),
          ),
      ]),
    );
  }
}
