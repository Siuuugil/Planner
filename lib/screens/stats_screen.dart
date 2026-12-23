import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_store.dart';
import '../data/focus.dart';
import '../data/store_scope.dart';
import '../models/repeat.dart';
import '../ui/growth_chart.dart';
import '../ui/kit.dart';
import '../widgets/maple_widgets.dart' show koreanNumber;

/// 📊 통계: 할 일 완료, 일정 수, 결정석 수익, 레벨 성장을 한눈에.
class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = DateTime.now();
    final s = statsSummary(store, now);
    final focus = focusByDay(store.tasks);
    final focusMonth = focus.entries.where((e) => e.key.startsWith(DateFormat('yyyy-MM').format(now))).fold(0, (a, e) => a + e.value);
    final hide = store.hideGames;
    return Scaffold(
      appBar: AppBar(title: const Text('📊 통계')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          AppSection(
            title: '이번 달 (${now.month}월)',
            icon: Icons.calendar_month_outlined,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SizedBox(width: 150, child: StatCard(label: '끝낸 할 일', value: '${s.tasksThisMonth}개', caption: '지난달 ${s.tasksLastMonth}개')),
                  SizedBox(width: 150, child: StatCard(label: '집중한 시간', value: minutesLabel(focusMonth), caption: '오늘 ${minutesLabel(focus[dayKey(now)] ?? 0)}')),
                  SizedBox(width: 150, child: StatCard(label: '일정', value: '${s.schedulesThisMonth}개', caption: '반복 포함')),
                  if (!hide) SizedBox(width: 150, child: StatCard(label: '결정석 수익', value: koreanNumber(s.crystalThisMonth), caption: '주간 + 월간 보스')),
                ],
              ),
            ),
          ),
          _Steady(now: now, done: doneByDay(store.tasks), focus: focus),
          AppSection(
            title: '최근 30일 할 일',
            icon: Icons.check_circle_outline,
            subtitle: '하루에 끝낸 할 일 수',
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: s.doneByDay.every((v) => v == 0)
                  ? const EmptyHint('할 일을 끝내면 여기에 쌓여요 (이 버전부터 기록)')
                  : _Bars(values: s.doneByDay, labels: s.dayLabels, color: Ui.accent, format: (v) => '${v.toInt()}'),
            ),
          ),
          if (!hide && s.crystalByWeek.any((v) => v > 0))
            AppSection(
              title: '주간 결정석 수익',
              icon: Icons.diamond_outlined,
              subtitle: '최근 12주 (주간 보스)',
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: _Bars(values: s.crystalByWeek, labels: s.weekLabels, color: Ui.purple, format: koreanNumber),
              ),
            ),
          if (!hide)
            for (final c in store.characters)
              if (c.history.length >= 2)
                AppSection(
                  title: '${c.name} 레벨',
                  icon: Icons.trending_up,
                  subtitle: '최근 60일',
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                    child: Builder(builder: (_) {
                      final h = c.history.where((x) => DateTime.parse(x.date).isAfter(now.subtract(const Duration(days: 60)))).toList();
                      return GrowthChart(
                        dates: [for (final x in h) x.date],
                        values: [for (final x in h) x.levelProgress],
                        format: (v) => v.toStringAsFixed(2),
                      );
                    }),
                  ),
                ),
        ],
      ),
    );
  }
}

/// 꾸준함: 주마다 한 줄(세로 월~일), 끝낸 할 일과 집중 시간이 많을수록 진하다. 칸을 누르면 그날 이야기
class _Steady extends StatefulWidget {
  const _Steady({required this.now, required this.done, required this.focus});

  final DateTime now;
  final Map<String, int> done, focus;

  @override
  State<_Steady> createState() => _SteadyState();
}

class _SteadyState extends State<_Steady> {
  String? _picked;

  @override
  Widget build(BuildContext context) {
    final today = DateTime(widget.now.year, widget.now.month, widget.now.day);
    final days = {...widget.done.keys, ...widget.focus.keys};
    final run = streak(days, today);
    String story(String key) {
      final d = DateTime.parse(key);
      final n = widget.done[key] ?? 0, m = widget.focus[key] ?? 0;
      final what = [if (n > 0) '할 일 $n개 끝냄', if (m > 0) '${minutesLabel(m)} 집중'].join(' · ');
      return '${DateFormat('M월 d일 (E)', 'ko_KR').format(d)}  ${what.isEmpty ? '기록 없음' : what}';
    }

    return AppSection(
      title: '꾸준함',
      icon: Icons.local_fire_department_outlined,
      subtitle: run == 0 ? '오늘 하나만 끝내도 시작돼요' : '$run일째 이어 가는 중',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        child: LayoutBuilder(builder: (context, box) {
          const gap = 3.0, label = 22.0;
          final weeks = ((box.maxWidth - label) / 19).floor().clamp(8, 26);
          final size = ((box.maxWidth - label) / weeks - gap).clamp(8.0, 20.0);
          final monday = DateTime(today.year, today.month, today.day - (today.weekday - 1) - 7 * (weeks - 1));
          Widget cell(int w, int d) {
            final day = DateTime(monday.year, monday.month, monday.day + w * 7 + d);
            if (day.isAfter(today)) return SizedBox.square(dimension: size);
            final key = dayKey(day);
            final level = dayLevel(widget.done[key] ?? 0, widget.focus[key] ?? 0);
            return Semantics(
              label: story(key),
              button: true,
              child: GestureDetector(
                onTap: () => setState(() => _picked = key),
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    color: level == 0 ? Ui.line : Color.lerp(Ui.accentSoft, Ui.accent, (level - 1) / 3),
                    borderRadius: BorderRadius.circular(4),
                    border: key == _picked || (_picked == null && day == today) ? Border.all(color: Ui.text, width: 1.5) : null,
                  ),
                ),
              ),
            );
          }

          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var d = 0; d < 7; d++)
              Padding(
                padding: const EdgeInsets.only(bottom: gap),
                child: Row(children: [
                  SizedBox(
                    width: label,
                    child: d.isOdd ? null : Text('월화수목금토일'[d], style: TextStyle(fontSize: 11, height: 1, color: Ui.subtext)),
                  ),
                  for (var w = 0; w < weeks; w++) Padding(padding: const EdgeInsets.only(right: gap), child: cell(w, d)),
                ]),
              ),
            const SizedBox(height: 8),
            Text(story(_picked ?? dayKey(today)), style: TextStyle(fontSize: 13, color: Ui.subtext, fontFeatures: Ui.tabular)),
          ]);
        }),
      ),
    );
  }
}

/// 통계 숫자 (화면과 테스트가 같이 씀)
class StatsSummary {
  StatsSummary({
    required this.tasksThisMonth,
    required this.tasksLastMonth,
    required this.schedulesThisMonth,
    required this.crystalThisMonth,
    required this.doneByDay,
    required this.dayLabels,
    required this.crystalByWeek,
    required this.weekLabels,
  });

  final int tasksThisMonth, tasksLastMonth, schedulesThisMonth, crystalThisMonth;
  final List<double> doneByDay, crystalByWeek;
  final List<String> dayLabels, weekLabels;
}

StatsSummary statsSummary(AppStore store, DateTime now) {
  final log = [for (final t in store.tasks) ...t.doneLog];
  final month = DateFormat('yyyy-MM').format(now);
  final last = DateFormat('yyyy-MM').format(DateTime(now.year, now.month - 1));
  final today = DateTime(now.year, now.month, now.day);
  final days = [for (var i = 29; i >= 0; i--) today.subtract(Duration(days: i))];
  final counts = <String, int>{};
  for (final d in log) {
    counts[d] = (counts[d] ?? 0) + 1;
  }
  final first = DateTime(now.year, now.month, 1);
  final monthDays = DateTime(now.year, now.month + 1, 0).day;

  // 결정석: 주간 기록 + 이번 달 월간 보스
  var crystal = 0;
  final weeks = <String, int>{};
  for (final g in store.games) {
    for (final e in g.weekIncome.entries) {
      weeks[e.key] = (weeks[e.key] ?? 0) + e.value;
      if (e.key.startsWith(month)) crystal += e.value;
    }
    crystal += g.crystalMonthly['M$month'] ?? 0;
  }
  final weekKeys = (weeks.keys.toList()..sort()).reversed.take(12).toList().reversed.toList();

  return StatsSummary(
    tasksThisMonth: log.where((d) => d.startsWith(month)).length,
    tasksLastMonth: log.where((d) => d.startsWith(last)).length,
    schedulesThisMonth: store.schedulesBetween(first, monthDays).length,
    crystalThisMonth: crystal,
    doneByDay: [for (final d in days) (counts[dayKey(d)] ?? 0).toDouble()],
    dayLabels: [for (final d in days) '${d.month}/${d.day}'],
    crystalByWeek: [for (final k in weekKeys) (weeks[k] ?? 0).toDouble()],
    weekLabels: [for (final k in weekKeys) '${int.parse(k.substring(5, 7))}/${int.parse(k.substring(8, 10))}'],
  );
}

/// 간단한 막대 그래프 (맨 위 값, 처음·끝 날짜 표시)
class _Bars extends StatelessWidget {
  const _Bars({required this.values, required this.labels, required this.color, required this.format});

  final List<double> values;
  final List<String> labels;
  final Color color;
  final String Function(double) format;

  @override
  Widget build(BuildContext context) {
    final max = values.fold<double>(0, (a, v) => v > a ? v : a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('최고 ${format(max)}', style: TextStyle(color: Ui.subtext, fontSize: 12)),
        const SizedBox(height: 6),
        SizedBox(
          height: 120,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, v) in values.indexed)
                Expanded(
                  child: Tooltip(
                    message: '${labels[i]} · ${format(v)}',
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1.5),
                      height: max == 0 ? 2 : 2 + 118 * v / max,
                      decoration: BoxDecoration(
                        color: v == 0 ? Ui.line : color,
                        borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(labels.first, style: TextStyle(color: Ui.subtext, fontSize: 11)),
            Text(labels.last, style: TextStyle(color: Ui.subtext, fontSize: 11)),
          ],
        ),
      ],
    );
  }
}
