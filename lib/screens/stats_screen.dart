import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_store.dart';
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
                  SizedBox(width: 150, child: StatCard(label: '일정', value: '${s.schedulesThisMonth}개', caption: '반복 포함')),
                  if (!hide) SizedBox(width: 150, child: StatCard(label: '결정석 수익', value: koreanNumber(s.crystalThisMonth), caption: '주간 + 월간 보스')),
                ],
              ),
            ),
          ),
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
