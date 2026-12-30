import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/store_scope.dart';
import '../data/app_store.dart';
import '../maple/chore_rows.dart';
import '../models/game.dart';
import '../models/schedule.dart';
import '../models/task.dart';
import '../ui/kit.dart';
import '../widgets/maple_widgets.dart';
import '../widgets/schedule_widgets.dart';
import '../widgets/task_widgets.dart';
import '../widgets/app_chrome.dart';
import 'ai_screen.dart';
import '../widgets/undo.dart';
import 'overdue_screen.dart';
import 'search_screen.dart';

/// A안 오늘: 제목("남은 일 N개") → '지금' 카드(다음 일정·하루 막대·작은 숫자 3칸) → 비서 한 줄 힌트
/// → 오늘 타임라인 → 퀘스트 판(게임, 회사 모드면 숨김)
class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key, this.onOpenMaple, this.onGo});

  final VoidCallback? onOpenMaple;

  /// 탭 이동 (0 오늘, 1 캘린더, 2 할 일, 3 메이플)
  final ValueChanged<int>? onGo;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    final hide = store.hideGames;

    final schedules = store.schedulesOn(now).where((s) => !hide || s.gameId == null).toList()
      ..sort((a, b) => a.allDay == b.allDay ? a.start.compareTo(b.start) : (a.allDay ? -1 : 1));
    final dueTasks = store.tasks
        .where((t) => t.due != null && !DateUtils.dateOnly(t.due!).isAfter(today))
        .where((t) => !t.done || DateUtils.isSameDay(t.due, now))
        .toList()
      ..sort((a, b) => a.due!.compareTo(b.due!));
    final openCount = schedules.where((s) => !s.done && s.gameId == null).length + dueTasks.where((t) => !t.done).length;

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
                  over: DateFormat('M월 d일 EEEE', 'ko_KR').format(now),
                  title: openCount == 0 ? '오늘 할 일 끝!' : '남은 일',
                  emphasis: openCount == 0 ? null : '$openCount개',
                  actions: const [SearchButton()],
                ),
                _NowCard(now: now, schedules: schedules, dueTasks: dueTasks, onGo: onGo ?? (i) => onOpenMaple?.call()),
                const OverdueBanner(margin: EdgeInsets.fromLTRB(16, 0, 16, 12)),
                _AssistantHint(store: store),
                AppSection(
                  title: '오늘',
                  trailing: SectionLink('캘린더에서 보기', onTap: () => onGo?.call(1)),
                  padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
                  child: schedules.isEmpty && dueTasks.isEmpty
                      ? const EmptyHint('오늘은 비어 있어요. 아래 입력창에 "3시 회의"처럼 적어 보세요.')
                      : TodayTimeline(now: now, schedules: schedules, tasks: dueTasks),
                ),
                if (!hide) _QuestBoard(now: now, onTap: () => (onGo ?? (_) => onOpenMaple?.call())(3)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _hm(DateTime t) => DateFormat('HH:mm').format(t);

String _until(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  if (h == 0) return '$m분 뒤';
  return m == 0 ? '$h시간 뒤' : '$h시간 $m분 뒤';
}

/// '지금' 카드: text 바탕(밝은 판은 검정, 어두운 판은 흰색)
class _NowCard extends StatelessWidget {
  const _NowCard({required this.now, required this.schedules, required this.dueTasks, required this.onGo});

  final DateTime now;
  final List<Schedule> schedules;
  final List<Task> dueTasks;
  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final fg = Ui.onText;
    final sub = fg.withValues(alpha: 0.68);
    final acc = Ui.onTextAccent;
    final next = schedules.where((s) => !s.allDay && !s.done && s.start.isAfter(now)).firstOrNull;
    final openTask = dueTasks.where((t) => !t.done).firstOrNull;

    String overA, overB, big, bigSub, under;
    String? bigTime;
    if (next != null) {
      overA = '다음 일정 · ';
      overB = _until(next.start.difference(now));
      bigTime = _hm(next.start);
      big = next.title;
      bigSub = '';
      under = next.memo;
    } else if (openTask != null) {
      overA = '다음 일정 없음 · ';
      overB = '지금 할 일';
      big = openTask.title;
      bigSub = '';
      under = openTask.due!.isBefore(DateUtils.dateOnly(now))
          ? '${DateFormat('M/d').format(openTask.due!)}까지였어요'
          : '오늘까지';
    } else {
      overA = '남은 일정 없음';
      overB = '';
      big = '오늘은 여기까지';
      bigSub = '';
      final tmr = store.schedulesOn(now.add(const Duration(days: 1))).where((s) => !s.allDay).toList()
        ..sort((a, b) => a.start.compareTo(b.start));
      under = tmr.isEmpty ? '' : '내일 첫 일정 ${_hm(tmr.first.start)} ${tmr.first.title}';
    }

    final tomorrow = DateUtils.dateOnly(now).add(const Duration(days: 1));
    final dueToday = dueTasks.where((t) => !t.done).length;
    final dueTomorrow = store.tasks.where((t) => !t.done && t.due != null && DateUtils.isSameDay(t.due, tomorrow)).length;
    int? bossLeft;
    if (!store.hideGames) {
      final g = store.crystalGame();
      final boss = g?.chores.where((c) => c.isBoss && !g.isMonthly(c)).toList() ?? [];
      if (boss.isNotEmpty) bossLeft = boss.where((c) => !g!.isChoreDone(c, now)).length;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        decoration: BoxDecoration(color: Ui.text, borderRadius: BorderRadius.circular(24)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(children: [
                TextSpan(text: overA),
                TextSpan(text: overB, style: TextStyle(color: acc, fontWeight: FontWeight.w700)),
              ]),
              style: TextStyle(fontSize: 13, color: sub, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(children: [
                if (bigTime != null)
                  TextSpan(
                      text: '$bigTime ',
                      style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.9)),
                TextSpan(text: big + bigSub),
              ]),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: bigTime != null ? 22 : 24, fontWeight: FontWeight.w700, color: fg, fontFeatures: Ui.tabular),
            ),
            if (under.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(under, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: sub)),
              ),
            const SizedBox(height: 14),
            _DayBar(now: now, schedules: schedules),
            const SizedBox(height: 14),
            Row(children: [
              MiniStat(
                  value: '$dueToday', label: '오늘 마감', onTap: () => onGo(2), bg: fg.withValues(alpha: 0.1), fg: fg, sub: sub),
              const SizedBox(width: 8),
              MiniStat(
                  value: '$dueTomorrow',
                  label: '내일 마감',
                  onTap: () => onGo(2),
                  bg: fg.withValues(alpha: 0.1),
                  fg: fg,
                  sub: sub),
              if (bossLeft != null) ...[
                const SizedBox(width: 8),
                MiniStat(
                    value: '$bossLeft',
                    label: '남은 보스',
                    onTap: () => onGo(3),
                    bg: fg.withValues(alpha: 0.1),
                    fg: fg,
                    sub: sub),
              ],
            ]),
          ],
        ),
      ),
    );
  }
}

/// 하루 막대: 8시~24시, 일정 칸(1시간으로 봄), 지난 부분은 옅게, 지금 세로선
class _DayBar extends StatelessWidget {
  const _DayBar({required this.now, required this.schedules});

  final DateTime now;
  final List<Schedule> schedules;

  static const _from = 8 * 60, _to = 24 * 60;

  @override
  Widget build(BuildContext context) {
    final fg = Ui.onText;
    double pos(int m) => ((m - _from) / (_to - _from)).clamp(0.0, 1.0);
    final nowM = now.hour * 60 + now.minute;
    return Column(
      children: [
        LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth;
          return SizedBox(
            height: 14,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      decoration: BoxDecoration(color: fg.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(3))),
                ),
                Positioned(
                  left: 0,
                  width: w * pos(nowM),
                  top: 4,
                  bottom: 4,
                  child: Container(
                      decoration: BoxDecoration(color: fg.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(3))),
                ),
                for (final s in schedules.where((s) => !s.allDay))
                  if (s.start.hour * 60 + s.start.minute < _to && s.start.hour * 60 + s.start.minute + 60 > _from)
                    Positioned(
                      left: w * pos(s.start.hour * 60 + s.start.minute),
                      width: (w * (pos(s.start.hour * 60 + s.start.minute + 60) - pos(s.start.hour * 60 + s.start.minute)))
                          .clamp(4.0, w),
                      top: 3,
                      bottom: 3,
                      child: Opacity(
                        opacity: s.start.hour * 60 + s.start.minute + 60 < nowM ? 0.4 : 1,
                        child: Container(
                          decoration: BoxDecoration(
                              color: s.gameId != null ? Ui.questViolet : fg, borderRadius: BorderRadius.circular(3)),
                        ),
                      ),
                    ),
                if (nowM >= _from && nowM <= _to)
                  Positioned(
                    left: w * pos(nowM) - 1,
                    top: -2,
                    bottom: -2,
                    child: Container(width: 2, color: Ui.onTextAccent),
                  ),
              ],
            ),
          );
        }),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final h in const ['8시', '12', '16', '20', '24시'])
              Text(h, style: TextStyle(fontSize: 11, color: fg.withValues(alpha: 0.55), fontFeatures: Ui.tabular)),
          ],
        ),
      ],
    );
  }
}

/// 비서 한 줄 힌트: 오늘 계획 첫 줄, 없으면 계획 짜기 권유. 누르면 비서
class _AssistantHint extends StatelessWidget {
  const _AssistantHint({required this.store});

  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final plan = store.notes.where((n) => n.type == 'plan' && n.date == todayKey()).firstOrNull;
    final line = plan?.body.split('\n').firstWhere((l) => l.trim().isNotEmpty, orElse: () => '').trim() ?? '';
    final text = line.isEmpty ? '오늘 할 일 순서를 같이 정해볼까요?' : line;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Material(
        color: Ui.card,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => AiScreen(initialTab: plan == null ? 0 : 1))),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: Ui.accentSoft, borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.auto_awesome, size: 17, color: Ui.accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(text, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500, height: 1.45)),
                      const SizedBox(height: 2),
                      Text(plan == null ? '비서에게 오늘 계획 받기' : '비서의 오늘 계획 보기',
                          style: TextStyle(fontSize: 12.5, color: Ui.subtext, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 오늘 타임라인 (캘린더 고른 날에도 씀): 시각 | 색 세로선 + 제목·보조 | 체크. 지금 위치에 accent 가로선
class TodayTimeline extends StatelessWidget {
  const TodayTimeline({super.key, required this.now, required this.schedules, required this.tasks, this.showNow = true});

  final DateTime now;
  final List<Schedule> schedules;
  final List<Task> tasks;
  final bool showNow;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final rows = <Widget>[];
    var nowShown = !showNow;
    Widget nowLine() => Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
          child: Row(children: [
            Text(_hm(now),
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Ui.accent, fontFeatures: Ui.tabular)),
            const SizedBox(width: 6),
            Container(width: 7, height: 7, decoration: BoxDecoration(color: Ui.accent, shape: BoxShape.circle)),
            Expanded(child: Container(height: 2, color: Ui.accent)),
          ]),
        );
    final allDay = schedules.where((s) => s.allDay).toList();
    final timed = schedules.where((s) => !s.allDay).toList();
    for (final s in allDay) {
      rows.add(_TimelineRow.schedule(s, store, past: false));
    }
    for (final s in timed) {
      if (!nowShown && s.start.isAfter(now)) {
        rows.add(nowLine());
        nowShown = true;
      }
      rows.add(_TimelineRow.schedule(s, store, past: s.start.add(const Duration(hours: 1)).isBefore(now)));
    }
    if (!nowShown && tasks.isNotEmpty) {
      rows.add(nowLine());
      nowShown = true;
    }
    for (final t in tasks) {
      rows.add(_TimelineRow.task(t, store));
    }
    if (!nowShown) rows.add(nowLine());
    return Column(children: rows);
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.time,
    required this.title,
    required this.sub,
    required this.bar,
    required this.done,
    required this.onCheck,
    required this.onTap,
    this.tags = const [],
    this.past = false,
    this.timeColor,
  });

  factory _TimelineRow.schedule(Schedule s, AppStore store, {required bool past}) {
    final game = store.gameById(s.gameId);
    return _TimelineRow(
      time: s.allDay ? '종일' : _hm(s.start),
      title: s.title,
      tags: [Tag(game != null ? '게임' : '일정', kind: game != null ? TagKind.game : TagKind.schedule)],
      sub: [if (s.isRepeat) s.repeat!.label(s.root.start), if (s.memo.isNotEmpty) s.memo].join(' · '),
      bar: game != null ? Ui.purple : Ui.blue,
      done: s.done,
      past: past,
      onCheck: (v) => checkWithUndo(store, s.title, v, () => store.setScheduleDone(s, v)),
      onTap: (ctx) => showScheduleEditor(ctx, existing: s),
    );
  }

  factory _TimelineRow.task(Task t, AppStore store) {
    final today = DateUtils.dateOnly(DateTime.now());
    final overdue = !t.done && t.due!.isBefore(today);
    return _TimelineRow(
      time: overdue ? '지남' : (DateUtils.isSameDay(t.due, today) ? '오늘' : '마감'),
      timeColor: overdue ? Ui.red : Ui.accent,
      title: t.title,
      tags: [Tag(t.category.label)],
      sub: [
        if (overdue) '${DateFormat('M/d').format(t.due!)}까지',
        if (t.repeat != null) '반복',
        if (t.steps.isNotEmpty) '단계 ${t.stepsDone}/${t.steps.length}',
      ].join(' · '),
      bar: Ui.line,
      done: t.done,
      onCheck: (v) => checkWithUndo(store, t.title, v, () => store.setTaskDone(t, v)),
      onTap: (ctx) => showTaskEditor(ctx, t.category, existing: t),
    );
  }

  final String time;
  final Color? timeColor;
  final String title;
  final List<Widget> tags;
  final String sub;
  final Color bar;
  final bool done;
  final bool past;
  final ValueChanged<bool> onCheck;
  final void Function(BuildContext) onTap;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: done || past ? 0.48 : 1,
        child: InkWell(
          onTap: () => onTap(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 46,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(time,
                          style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: timeColor ?? Ui.text,
                              fontFeatures: Ui.tabular)),
                    ),
                  ),
                  Container(width: 3, margin: const EdgeInsets.only(right: 10), decoration: BoxDecoration(color: bar, borderRadius: BorderRadius.circular(2))),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.15,
                              decoration: done ? TextDecoration.lineThrough : null,
                            )),
                        const SizedBox(height: 3),
                        Row(children: [
                          ...tags,
                          if (sub.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(sub,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12.5, color: Ui.subtext)),
                            ),
                          ],
                        ]),
                      ],
                    ),
                  ),
                  CheckCircle(value: done, onChanged: onCheck),
                ],
              ),
            ),
          ),
        ),
      );
}

/// 퀘스트 판: 일일·주간 숙제·보스 게이지 + 이번 주 결정석 (금색)
class _QuestBoard extends StatelessWidget {
  const _QuestBoard({required this.now, required this.onTap});

  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final g = store.findMapleGame() ?? store.crystalGame();
    if (g == null) return const SizedBox.shrink();
    // 메이플 탭의 표와 같은 칸 ('꼭' 하는 것만)
    final cells = choreCells(g, store.characters);
    List<ChoreCell> of(ChorePeriod p) => cells.where((c) => c.period == p).toList();
    final daily = of(ChorePeriod.daily), weekly = of(ChorePeriod.weekly);
    final boss = g.chores.where((c) => c.isBoss && !g.isMonthly(c)).toList();
    if (daily.isEmpty && weekly.isEmpty && boss.isEmpty) return const SizedBox.shrink();
    int cellsDone(List<ChoreCell> l) => l.where((c) => c.done(g, now)).length;
    final earned = boss.where((c) => g.isChoreDone(c, now)).fold<int>(0, (a, c) => a + g.bossIncome(c));
    final expected = boss.fold<int>(0, (a, c) => a + g.bossIncome(c));
    Widget row(String label, int done, int all, Color color) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(children: [
            SizedBox(width: 64, child: Text(label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
            Expanded(child: QuestGauge(value: all == 0 ? 0 : done / all, color: color)),
            SizedBox(
              width: 44,
              child: Text('$done/$all',
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Ui.questSub, fontFeatures: Ui.tabular)),
            ),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: QuestCard(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.local_fire_department, size: 18, color: Ui.questGold),
              const SizedBox(width: 6),
              const Expanded(child: Text('오늘의 퀘스트', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
              Text('${g.name} · 매일 ${g.resetHour}시 초기화', style: const TextStyle(fontSize: 12, color: Ui.questSub)),
            ]),
            if (daily.isNotEmpty) row('일일 숙제', cellsDone(daily), daily.length, Ui.questGold),
            if (weekly.isNotEmpty) row('주간 숙제', cellsDone(weekly), weekly.length, Ui.questGold),
            if (boss.isNotEmpty) row('보스', boss.where((c) => g.isChoreDone(c, now)).length, boss.length, Ui.questViolet),
            if (boss.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(height: 1, color: Ui.questLine),
              const SizedBox(height: 10),
              Row(children: [
                const Expanded(child: Text('이번 주 결정석', style: TextStyle(fontSize: 13, color: Ui.questSub))),
                Text(koreanNumber(earned),
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800, color: Ui.questGold, fontFeatures: Ui.tabular)),
                Text(' / ${koreanNumber(expected)}',
                    style: const TextStyle(fontSize: 12.5, color: Ui.questSub, fontFeatures: Ui.tabular)),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}
