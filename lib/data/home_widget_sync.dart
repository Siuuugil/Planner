import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';

import '../maple/chore_rows.dart';
import '../models/game.dart';
import '../models/task.dart';
import 'app_store.dart';

const _portName = 'myplanner_widget_check';
const _queueKey = 'w_queue';
const _itemsKey = 'w_items';

/// 안드로이드 홈 화면 위젯에 오늘 요약을 보낸다 (바뀔 때마다, 1초 모아서).
/// 위젯의 동그라미(할 일·숙제)를 누르면 앱을 열지 않고 끝낸다:
/// 앱이 켜져 있으면 바로 반영, 꺼져 있으면 줄에 쌓아 두고 다음에 켤 때 반영한다 ([widgetCheckCallback]).
class HomeWidgetSync {
  HomeWidgetSync._(this.store);

  final AppStore store;
  Timer? _debounce;
  final _port = ReceivePort();

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static HomeWidgetSync? start(AppStore store) {
    if (!supported) return null;
    final s = HomeWidgetSync._(store);
    IsolateNameServer.removePortNameMapping(_portName);
    IsolateNameServer.registerPortWithName(s._port.sendPort, _portName);
    s._port.listen((msg) {
      if (msg is String) {
        applyWidgetCheck(store, msg, DateTime.now());
        s.push();
      }
    });
    unawaited(HomeWidget.registerInteractivityCallback(widgetCheckCallback).catchError((_) => null));
    AppLifecycleListener(onResume: s.push);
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
      // 앱이 꺼져 있을 때 위젯에서 끝낸 것 먼저 반영
      final queued = await HomeWidget.getWidgetData<String>(_queueKey);
      if (queued != null && queued != '[]') {
        await HomeWidget.saveWidgetData<String>(_queueKey, '[]');
        final now = DateTime.now();
        for (final id in (jsonDecode(queued) as List).whereType<String>()) {
          applyWidgetCheck(store, id, now);
        }
      }
      final now = DateTime.now();
      final (title, body) = widgetSummary(store, now);
      await HomeWidget.saveWidgetData<String>('w_title', title);
      await HomeWidget.saveWidgetData<String>('w_body', body);
      await HomeWidget.saveWidgetData<String>(_itemsKey, jsonEncode(widgetItems(store, now)));
      await HomeWidget.updateWidget(androidName: 'MyPlannerWidget');
    } catch (_) {}
  }
}

/// 위젯 동그라미를 눌렀을 때 (백그라운드 isolate). 앱이 켜져 있으면 넘기고, 아니면 줄에 쌓고 그 줄을 위젯에서 뺀다.
@pragma('vm:entry-point')
Future<void> widgetCheckCallback(Uri? uri) async {
  final id = uri?.queryParameters['i'];
  if (uri?.host != 'check' || id == null || id.isEmpty) return;
  final port = IsolateNameServer.lookupPortByName(_portName);
  if (port != null) {
    port.send(id);
    return;
  }
  final queue = [
    ...((jsonDecode(await HomeWidget.getWidgetData<String>(_queueKey) ?? '[]') as List).whereType<String>()),
    id,
  ];
  await HomeWidget.saveWidgetData<String>(_queueKey, jsonEncode(queue.toSet().toList()));
  final items = [
    for (final x in (jsonDecode(await HomeWidget.getWidgetData<String>(_itemsKey) ?? '[]') as List))
      if (x is Map && x['i'] != id) x,
  ];
  await HomeWidget.saveWidgetData<String>(_itemsKey, jsonEncode(items));
  await HomeWidget.updateWidget(androidName: 'MyPlannerWidget');
}

/// 위젯 줄 id 하나 반영: `t|할 일 id` 또는 `c|게임 id|숙제 id`. 이미 끝났으면 그대로 (되풀이 눌러도 풀리지 않게)
bool applyWidgetCheck(AppStore store, String id, DateTime now) {
  final p = id.split('|');
  if (p.length == 2 && p[0] == 't') {
    for (final t in store.tasks) {
      if (t.id == p[1]) {
        if (!t.isDueBy(now)) return false;
        store.setTaskDone(t, true);
        return true;
      }
    }
  } else if (p.length == 3 && p[0] == 'c') {
    final g = store.gameById(p[1]);
    if (g == null) return false;
    // 묶음 한 줄은 숙제 id가 쉼표로 이어져 온다
    final ids = p[2].split(',').toSet();
    return store.markDone(g, g.chores.where((c) => ids.contains(c.id)).toList()) > 0;
  }
  return false;
}

/// 위젯에서 바로 끝낼 줄 (마감 할 일 → 남은 일일·주간 숙제, 4개까지)
List<Map<String, String>> widgetItems(AppStore store, DateTime now, {int max = 4}) {
  final out = <Map<String, String>>[
    for (final Task t in store.tasks.where((t) => t.isDueBy(now))) {'i': 't|${t.id}', 't': t.title},
  ];
  if (!store.hideGames) {
    for (final Game g in store.games) {
      for (final c in choreCells(g, store.activeCharacters)) {
        final left = c.left(g, now).toList();
        if (left.isEmpty) continue;
        out.add({
          'i': 'c|${g.id}|${left.map((x) => x.id).join(',')}',
          't': c.charName == null ? c.name : '${c.name} · ${c.charName}',
        });
      }
    }
  }
  return out.take(max).toList();
}

/// 위젯 글: 제목 한 줄 + 일정 몇 줄 (할 일·숙제는 [widgetItems]의 체크 줄로)
(String, String) widgetSummary(AppStore store, DateTime now) {
  final hide = store.hideGames;
  final today = store.schedulesOn(now).where((s) => !s.done && (!hide || s.gameId == null)).toList()
    ..sort((a, b) => a.allDay == b.allDay ? a.start.compareTo(b.start) : (a.allDay ? -1 : 1));
  final due = store.tasks.where((t) => t.isDueBy(now)).toList();
  var chores = 0;
  if (!hide) {
    for (final g in store.games) {
      chores += choreCells(g, store.activeCharacters).where((c) => !c.done(g, now)).length +
          g.activeChores.where((c) => c.isBoss && !g.isMonthly(c) && !g.isChoreDone(c, now)).length;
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
  ];
  final empty = today.isEmpty && due.isEmpty && chores == 0;
  return (title, empty ? '오늘은 남은 일이 없어요' : lines.join('\n'));
}
