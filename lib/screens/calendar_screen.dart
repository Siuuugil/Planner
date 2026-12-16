import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/app_store.dart' show AppStore;
import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../models/schedule.dart';
import '../ui/kit.dart';
import '../widgets/schedule_widgets.dart';
import '../widgets/app_chrome.dart';
import 'today_screen.dart' show TodayTimeline;

/// 캘린더: 일정 + 마감일 있는 할 일
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  DateTime _focused = DateTime.now();
  DateTime _selected = DateTime.now();
  CalendarFormat _format = CalendarFormat.month;

  List<Object> _events(AppStore store, MapleService? maple, DateTime day) => [
        ...store.schedulesOn(day).where((s) => !store.hideGames || s.gameId == null),
        ...store.tasks.where((t) => t.due != null && isSameDay(t.due, day)),
        if (!store.hideGames && maple != null) ...maple.othersEndingOn(day),
      ];

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final maple = MapleScope.of(context);
    final mapleEvents = store.hideGames || maple == null ? <NexonEvent>[] : maple.othersEndingOn(_selected);
    final schedules = store.schedulesOn(_selected).where((s) => !store.hideGames || s.gameId == null).toList()
      ..sort((a, b) => a.allDay == b.allDay ? a.start.compareTo(b.start) : (a.allDay ? -1 : 1));
    final tasks = store.tasks.where((t) => t.due != null && isSameDay(t.due, _selected)).toList();
    final now = DateTime.now();
    final isToday = isSameDay(_selected, now);
    final dayStart = DateUtils.dateOnly(_selected);
    final ref = isToday ? now : (dayStart.isBefore(now) ? dayStart.add(const Duration(days: 1)) : dayStart);

    Widget cell(DateTime d, {bool today = false, bool selected = false, bool outside = false}) {
      final sunday = d.weekday == DateTime.sunday;
      return Center(
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? Ui.text : null,
            border: today && !selected ? Border.all(color: Ui.accent, width: 2) : null,
          ),
          child: Text('${d.day}',
              style: TextStyle(
                fontSize: 15,
                fontWeight: today || selected ? FontWeight.w800 : FontWeight.w500,
                color: selected
                    ? Ui.onText
                    : outside
                        ? Ui.ring
                        : sunday
                            ? Ui.red
                            : Ui.text,
                fontFeatures: Ui.tabular,
              )),
        ),
      );
    }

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
                  title: '${_focused.month}월',
                  after: '${_focused.year}',
                  actions: [
                    IconButton(
                      tooltip: '이전',
                      icon: const Icon(Icons.chevron_left),
                      onPressed: () => setState(() => _focused = _format == CalendarFormat.month
                          ? DateTime(_focused.year, _focused.month - 1, 1)
                          : _focused.subtract(const Duration(days: 14))),
                    ),
                    IconButton(
                      tooltip: '다음',
                      icon: const Icon(Icons.chevron_right),
                      onPressed: () => setState(() => _focused = _format == CalendarFormat.month
                          ? DateTime(_focused.year, _focused.month + 1, 1)
                          : _focused.add(const Duration(days: 14))),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: SegTabs<CalendarFormat>(
                    items: const [(CalendarFormat.month, '한 달'), (CalendarFormat.twoWeeks, '2주')],
                    value: _format == CalendarFormat.week ? CalendarFormat.twoWeeks : _format,
                    onChanged: (f) => setState(() => _format = f),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: TableCalendar<Object>(
                    locale: 'ko_KR',
                    firstDay: DateTime(2000),
                    lastDay: DateTime(2100),
                    focusedDay: _focused,
                    calendarFormat: _format,
                    headerVisible: false,
                    rowHeight: 56,
                    daysOfWeekHeight: 26,
                    weekendDays: const [DateTime.sunday],
                    availableCalendarFormats: const {CalendarFormat.month: '한 달', CalendarFormat.twoWeeks: '2주'},
                    selectedDayPredicate: (d) => isSameDay(d, _selected),
                    eventLoader: (d) => _events(store, maple, d),
                    onDaySelected: (selected, focused) => setState(() {
                      _selected = selected;
                      _focused = focused;
                    }),
                    onFormatChanged: (f) => setState(() => _format = f),
                    onPageChanged: (f) => setState(() => _focused = f),
                    daysOfWeekStyle: DaysOfWeekStyle(
                      weekdayStyle: TextStyle(fontSize: 12, color: Ui.subtext, fontWeight: FontWeight.w600),
                      weekendStyle: TextStyle(fontSize: 12, color: Ui.red, fontWeight: FontWeight.w600),
                    ),
                    calendarBuilders: CalendarBuilders<Object>(
                      defaultBuilder: (_, d, _) => cell(d),
                      outsideBuilder: (_, d, _) => cell(d, outside: true),
                      todayBuilder: (_, d, _) => cell(d, today: true, selected: isSameDay(d, _selected)),
                      selectedBuilder: (_, d, _) => cell(d, selected: true, today: isSameDay(d, now)),
                      // 날짜 아래 짧은 막대 최대 3개: 일정 blue, 할 일 text, 게임 purple, 메이플 이벤트 maple
                      markerBuilder: (context, day, events) {
                        if (events.isEmpty) return null;
                        final bars = events.take(3).map((e) => e is NexonEvent
                            ? Ui.maple
                            : e is Schedule
                                ? (e.gameId != null ? Ui.purple : Ui.blue)
                                : Ui.text);
                        return Positioned(
                          bottom: 4,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final c in bars)
                                Container(
                                  width: 8,
                                  height: 3,
                                  margin: const EdgeInsets.symmetric(horizontal: 1),
                                  decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2)),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
                  child: Wrap(spacing: 14, children: [
                    for (final (c, l) in [
                      (Ui.blue, '일정'),
                      (Ui.text, '할 일 마감'),
                      if (!store.hideGames) (Ui.purple, '게임'),
                    ])
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                            width: 12, height: 3, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
                        const SizedBox(width: 5),
                        Text(l, style: TextStyle(fontSize: 12, color: Ui.subtext)),
                      ]),
                  ]),
                ),
                AppSection(
                  title: DateFormat('M월 d일 EEEE', 'ko_KR').format(_selected),
                  trailing: SectionLink('+ 일정', onTap: () => showScheduleEditor(context, day: _selected)),
                  padding: const EdgeInsets.fromLTRB(0, 4, 0, 8),
                  child: schedules.isEmpty && tasks.isEmpty
                      ? const EmptyHint('일정이 없어요')
                      : TodayTimeline(now: ref, schedules: schedules, tasks: tasks, showNow: isToday),
                ),
                if (mapleEvents.isNotEmpty)
                  AppSection(
                    title: '메이플 이벤트 · 이날 끝나요',
                    accent: Ui.maple,
                    child: Column(children: [
                      for (final e in mapleEvents)
                        ListTile(
                          dense: true,
                          leading: Icon(Icons.celebration_outlined, color: Ui.maple),
                          title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: e.end == null ? null : Text('${DateFormat('HH:mm').format(e.end!)} 종료'),
                          trailing: Icon(Icons.open_in_new, size: 18, color: Ui.subtext),
                          onTap: e.url.isEmpty
                              ? null
                              : () => launchUrl(Uri.parse(e.url), mode: LaunchMode.externalApplication),
                        ),
                    ]),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
