import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';

import 'app_store.dart';

/// 안드로이드 홈 화면 위젯에 오늘 요약을 보낸다 (바뀔 때마다, 1초 모아서).
class HomeWidgetSync {
  HomeWidgetSync._(this.store);

  final AppStore store;
  Timer? _debounce;

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static HomeWidgetSync? start(AppStore store) {
    if (!supported) return null;
    final s = HomeWidgetSync._(store);
    store.addListener(s._schedule);
    s.push();
    return s;
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 1), push);
  }

  Future<void> push() async {
    try {
      final (title, body) = widgetSummary(store, DateTime.now());
      await HomeWidget.saveWidgetData<String>('w_title', title);
      await HomeWidget.saveWidgetData<String>('w_body', body);
      await HomeWidget.updateWidget(androidName: 'MyPlannerWidget');
    } catch (_) {}
  }
}

/// 위젯 글: 제목 한 줄 + 몇 줄 (일정 → 마감 할 일 → 남은 숙제)
(String, String) widgetSummary(AppStore store, DateTime now) {
  final hide = store.hideGames;
  final today = store.schedulesOn(now).where((s) => !s.done && (!hide || s.gameId == null)).toList()
    ..sort((a, b) => a.allDay == b.allDay ? a.start.compareTo(b.start) : (a.allDay ? -1 : 1));
  final due = store.tasks.where((t) => t.isDueBy(now)).toList();
  var chores = 0;
  if (!hide) {
    for (final g in store.games) {
      chores += g.chores.where((c) => !g.isMonthly(c) && !g.isChoreDone(c, now)).length;
    }
  }
  final title = [
    DateFormat('M/d (E)', 'ko_KR').format(now),
    if (today.isNotEmpty) '일정 ${today.length}',
    if (due.isNotEmpty) '할 일 ${due.length}',
    if (chores > 0) '숙제 $chores',
  ].join(' · ');
  final lines = <String>[
    for (final s in today.take(3)) '${s.allDay ? '종일' : DateFormat('HH:mm').format(s.start)}  ${s.title}',
    if (today.length > 3) '  … 일정 ${today.length - 3}개 더',
    for (final t in due.take(2)) '📜 ${t.title}',
    if (due.length > 2) '  … 할 일 ${due.length - 2}개 더',
  ];
  return (title, lines.isEmpty ? '오늘은 남은 일정이 없어요 🎉' : lines.join('\n'));
}
