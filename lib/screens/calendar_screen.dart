import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../data/app_store.dart' show AppStore;
import '../data/store_scope.dart';
import '../maple/event_groups.dart';
import '../maple/maple_service.dart';
import '../models/schedule.dart';
import '../ui/kit.dart';
import '../ui/maple_kit.dart';
import '../widgets/app_chrome.dart';
import '../widgets/game_widgets.dart' show showPartyTimeDialog;
import '../widgets/schedule_widgets.dart';
import 'maple_day.dart';
import 'today_screen.dart' show TodayTimeline;

const _w5 = FontWeight.w500, _w6 = FontWeight.w600, _w7 = FontWeight.w700;

/// 캘린더에 보일 메이플 일정인지 (파티 시간·썬데이는 메이플 일정 칸의 스위치를 따른다)
bool _shows(MapleService? m, Schedule s) {
  final party = s.id.startsWith('party-'), sunday = s.id.startsWith('nx-evt-');
  if (!party && !sunday) return true;
  if (m == null) return true;
  if (m.calendarMode == CalendarMaple.off) return false;
  return party ? m.calendarParty : m.autoEventSchedules;
}

/// 그날의 일정 (회사 모드·메이플 숨김을 뺀 것)
List<Schedule> calendarSchedules(AppStore store, MapleService? m, DateTime day) => [
      for (final s in store.schedulesOn(day))
        if (store.hideGames ? s.gameId == null : _shows(m, s)) s,
    ];

/// 그날 끝나는 이벤트 제목: '챙기는 것만'이면 별을 켠 것, '메이플 전부'면 모두
List<String> calendarEnding(AppStore store, MapleService? m, DateTime day) {
  final mode = m?.calendarMode ?? CalendarMaple.mine;
  if (store.hideGames || mode == CalendarMaple.off) return const [];
  final stars = m?.calendarEnds ?? true ? starsEndingOn(store.findMapleGame(), day) : const <(String, dynamic)>[];
  return {
    for (final (id, s) in stars) id: s.title as String,
    if (mode == CalendarMaple.all)
      for (final e in m!.othersEndingOn(day)) e.id: e.title,
  }.values.toList();
}

/// 캘린더: 일정 + 마감일 있는 할 일 + 고른 메이플 일정. 모양의 정본은 메이플 시안(2026-12-30)의 캘린더 화면.
/// 넓은 화면(1080 이상)은 두 단: 왼쪽 달력, 오른쪽 고른 날과 '캘린더에 넣을 것'
class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  DateTime _focused = DateTime.now();
  DateTime _selected = DateTime.now();
  CalendarFormat _format = CalendarFormat.month;

  /// 날짜 아래 짧은 막대 색: 일정 · 할 일 · 파티(게임) · 이벤트 끝, 셋까지
  List<Color> _marks(AppStore store, MapleService? m, DateTime day) {
    final l = calendarSchedules(store, m, day);
    bool sunday(Schedule s) => s.id.startsWith('nx-evt-');
    return [
      for (final s in l) if (s.gameId == null) Ui.blue,
      for (final t in store.tasks) if (t.due != null && isSameDay(t.due, day)) Ui.text,
      for (final s in l) if (s.gameId != null && !sunday(s)) Ui.purple,
      if (l.any(sunday) || calendarEnding(store, m, day).isNotEmpty) Ui.maple,
    ].take(3).toList();
  }

  void _move(int way) => setState(() => _focused = _format == CalendarFormat.month
      ? DateTime(_focused.year, _focused.month + way, 1)
      : _focused.add(Duration(days: 14 * way)));

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final maple = MapleScope.of(context);
    final actions = [
      IconButton(
        tooltip: _format == CalendarFormat.month ? '2주만 보기' : '한 달 보기',
        icon: Icon(_format == CalendarFormat.month ? Icons.unfold_less : Icons.unfold_more, color: Ui.subtext),
        onPressed: () =>
            setState(() => _format = _format == CalendarFormat.month ? CalendarFormat.twoWeeks : CalendarFormat.month),
      ),
      IconButton(tooltip: '이전', icon: const Icon(Icons.chevron_left), onPressed: () => _move(-1)),
      IconButton(tooltip: '다음', icon: const Icon(Icons.chevron_right), onPressed: () => _move(1)),
    ];
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(builder: (context, box) {
          if (box.maxWidth >= 1080) {
            Widget column(List<Widget> children) =>
                ListView(primary: false, padding: const EdgeInsets.only(bottom: 28), children: children);
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 22, 28, 14),
                child: Row(children: [
                  Text('${_focused.month}월 ${_focused.year}', style: mapleText(28, FontWeight.w800, Ui.text, spacing: -0.8)),
                  const Spacer(),
                  ...actions,
                  const SizedBox(width: 14),
                  const MeButton(),
                ]),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 24, children: [
                    Expanded(child: column(_month(context, store, maple))),
                    SizedBox(
                      width: 420,
                      child: column([
                        ..._day(context, store, maple),
                        if (!store.hideGames) const CalendarOptions(),
                      ]),
                    ),
                  ]),
                ),
              ),
            ]);
          }
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
                ScreenHeader(title: '${_focused.month}월', after: '${_focused.year}', actions: actions),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [..._month(context, store, maple), ..._day(context, store, maple)],
                  ),
                ),
              ]),
            ),
          );
        }),
      ),
    );
  }

  /// 메이플 고르기 · 달력 · 색 설명
  List<Widget> _month(BuildContext context, AppStore store, MapleService? maple) {
    final now = DateTime.now();
    Widget cell(DateTime d, {bool outside = false}) {
      final on = !outside && isSameDay(d, _selected), today = isSameDay(d, now);
      final marks = outside ? const <Color>[] : _marks(store, maple, d);
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(spacing: 5, children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? Ui.text : null,
              border: today && !on ? Border.all(color: Ui.accent, width: 2) : null,
            ),
            child: Text('${d.day}',
                style: mapleText(
                    15,
                    _w6,
                    on
                        ? Ui.onText
                        : outside
                            ? Ui.ring
                            : today
                                ? Ui.accent
                                : d.weekday == DateTime.sunday
                                    ? Ui.red
                                    : Ui.text)),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 2, children: [
            for (final c in marks)
              Container(width: 6, height: 4, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
          ]),
        ]),
      );
    }

    TextStyle dow(Color c) => mapleText(12, _w7, c, spacing: -0.15);
    final showMaple = !store.hideGames && maple?.calendarMode != CalendarMaple.off;
    return [
      if (!store.hideGames && maple != null)
        SegTabs<CalendarMaple>(
          height: 44,
          items: const [(CalendarMaple.mine, '챙기는 것만'), (CalendarMaple.all, '메이플 전부'), (CalendarMaple.off, '메이플 숨김')],
          value: maple.calendarMode,
          onChanged: (v) => maple.calendarMode = v,
        ),
      const SizedBox(height: 8),
      TableCalendar<Object>(
        locale: 'ko_KR',
        firstDay: DateTime(2000),
        lastDay: DateTime(2100),
        focusedDay: _focused,
        calendarFormat: _format,
        headerVisible: false,
        rowHeight: 58,
        daysOfWeekHeight: 20,
        weekendDays: const [DateTime.sunday],
        availableCalendarFormats: const {CalendarFormat.month: '한 달', CalendarFormat.twoWeeks: '2주'},
        selectedDayPredicate: (d) => isSameDay(d, _selected),
        onDaySelected: (selected, focused) => setState(() {
          _selected = selected;
          _focused = focused;
        }),
        onFormatChanged: (f) => setState(() => _format = f),
        onPageChanged: (f) => setState(() => _focused = f),
        daysOfWeekStyle: DaysOfWeekStyle(weekdayStyle: dow(Ui.subtext), weekendStyle: dow(Ui.red)),
        calendarBuilders: CalendarBuilders<Object>(prioritizedBuilder: (_, d, focused) => cell(d, outside: d.month != focused.month && _format == CalendarFormat.month)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Wrap(spacing: 14, runSpacing: 4, children: [
          for (final (c, l) in [
            (Ui.blue, '일정'),
            (Ui.text, '할 일'),
            if (showMaple) (Ui.purple, '파티'),
            if (showMaple) (Ui.maple, '이벤트 끝'),
          ])
            Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [
              Container(width: 10, height: 4, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(2))),
              Text(l, style: mapleText(12, _w6, Ui.subtext)),
            ]),
        ]),
      ),
    ];
  }

  /// 고른 날: 파티 · 끝나는 이벤트 한 줄 · 일정과 할 일
  List<Widget> _day(BuildContext context, AppStore store, MapleService? maple) {
    final now = DateTime.now();
    final all = calendarSchedules(store, maple, _selected)
      ..sort((a, b) => a.allDay == b.allDay ? a.start.compareTo(b.start) : (a.allDay ? -1 : 1));
    final parties = [for (final s in all) if (partyChore(store, s) != null) s];
    final schedules = [for (final s in all) if (!parties.contains(s)) s];
    final tasks = store.tasks.where((t) => t.due != null && isSameDay(t.due, _selected)).toList();
    final ending = calendarEnding(store, maple, _selected);
    final isToday = isSameDay(_selected, now);
    final dayStart = DateUtils.dateOnly(_selected);
    final ref = isToday ? now : (dayStart.isBefore(now) ? dayStart.add(const Duration(days: 1)) : dayStart);

    Widget line(String title, String sub, {Widget? tag, VoidCallback? onTap}) => InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(spacing: 12, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: mapleText(14.5, _w6, Ui.text, height: 1.3)),
                  KeepWords(sub, style: mapleText(13, _w5, Ui.subtext)),
                ]),
              ),
              ?tag,
            ]),
          ),
        );
    final rows = [
      if (schedules.isNotEmpty || tasks.isNotEmpty)
        TodayTimeline(now: ref, schedules: schedules, tasks: tasks, showNow: isToday && schedules.isNotEmpty),
      for (final s in parties)
        line(partyTitle(store, s), [DateFormat('HH:mm').format(s.start), ?partyChore(store, s)!.$2.charName].join(' · '),
            tag: const Tag('게임', kind: TagKind.game), onTap: () {
          final (g, c) = partyChore(store, s)!;
          showPartyTimeDialog(context, g, c);
        }),
      if (ending.isNotEmpty) line('메이플 이벤트 ${ending.length}개가 끝나요', ending.join(', ')),
    ];
    return [
      const SizedBox(height: 20),
      SectionHead(DateFormat('M월 d일').format(_selected),
          action: '+ 일정', onAction: () => showScheduleEditor(context, day: _selected)),
      Material(
        color: Ui.card,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: rows.isEmpty
            ? const Padding(padding: EdgeInsets.all(16), child: EmptyText('이날은 비어 있어요.'))
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final (i, w) in rows.indexed) ...[
                    if (i > 0) Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 16), color: Ui.line),
                    w,
                  ],
                ]),
              ),
      ),
    ];
  }
}
