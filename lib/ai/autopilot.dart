import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_store.dart';
import '../maple/chore_rows.dart';
import '../models/ai_note.dart';
import '../models/game.dart' show ChorePeriod;
import '../widgets/maple_widgets.dart' show koreanNumber;
import 'ai_service.dart';
import 'claude_cli.dart';
import '../notify/reminders.dart' show weeklySettlement;

/// AI 자동 실행 (PC 앱, 트레이에 켜져 있을 때):
/// - 아침 브리핑: 정한 시각이 지나면 오늘 계획을 만들고 요약을 PC 마을 알림 허브(`event`)로 → 휴대폰 푸시·디스코드 DM
/// - 월요일 주간 리포트: 같은 시각에 지난주 리포트
/// 여러 PC가 켜져 있으면 한 대만: 그날 표시(`ai` 행 id `auto:<날짜>`)를 먼저 잡은 PC가 한다.
class Autopilot extends ChangeNotifier {
  Autopilot(this.store, this.ai, this._prefs, {DateTime Function()? clock, this.claimWait = const Duration(seconds: 3)})
      : _clock = clock ?? DateTime.now;

  final AppStore store;
  final AiService ai;
  final SharedPreferences _prefs;
  final DateTime Function() _clock;
  final Duration claimWait;
  Timer? _timer;
  bool _busy = false;

  /// 마지막 결과 한 줄 (설정 화면에 보여 줌)
  String? lastResult;

  static Future<Autopilot> open(AppStore store, AiService ai) async =>
      Autopilot(store, ai, await SharedPreferences.getInstance());

  bool get briefing => _prefs.getBool('auto_briefing') ?? false;
  set briefing(bool v) => _set('auto_briefing', v);

  /// 브리핑 시각 (분 단위, 기본 8:30)
  int get minuteOfDay => _prefs.getInt('auto_briefing_min') ?? 8 * 60 + 30;
  set minuteOfDay(int v) {
    _prefs.setInt('auto_briefing_min', v);
    notifyListeners();
  }

  bool get weekdaysOnly => _prefs.getBool('auto_weekdays') ?? true;
  set weekdaysOnly(bool v) => _set('auto_weekdays', v);

  bool get mondayReport => _prefs.getBool('auto_monday_report') ?? true;
  set mondayReport(bool v) => _set('auto_monday_report', v);

  /// PC 마을로 휴대폰·디스코드 알림 보내기
  bool get sendEvent => _prefs.getBool('auto_send_event') ?? true;
  set sendEvent(bool v) => _set('auto_send_event', v);

  /// 아침 브리핑을 따로 보내지 않고 PC 마을의 아침 칙서에 합치기:
  /// `ai` 행 `brief:<날짜>`(type auto, 화면엔 안 보임)로 남기면 칙서가 읽어 한 통으로 보낸다
  bool get mergeDecree => _prefs.getBool('auto_merge_decree') ?? false;
  set mergeDecree(bool v) => _set('auto_merge_decree', v);

  /// 주간 정산(초기화 전날 저녁 안 잡은 보스)을 PC 마을로 휴대폰·디스코드에도
  bool get settleEvent => _prefs.getBool('auto_settle_event') ?? true;
  set settleEvent(bool v) => _set('auto_settle_event', v);

  void _set(String k, bool v) {
    _prefs.setBool(k, v);
    notifyListeners();
  }

  String get timeLabel => '${minuteOfDay ~/ 60}:${(minuteOfDay % 60).toString().padLeft(2, '0')}';

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => tick());
    Timer(const Duration(seconds: 20), tick); // 켜자마자 한 번 (늦게 켠 날도)
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _dayId(DateTime d) => 'auto:${DateFormat('yyyy-MM-dd').format(d)}';

  /// 지금 할 차례인지 (정한 시각 ~ 오후 6시, 오늘 아직 안 했음)
  bool due(DateTime now) {
    if (!briefing || !ai.supported) return false;
    if (weekdaysOnly && now.weekday > DateTime.friday) return false;
    final m = now.hour * 60 + now.minute;
    if (m < minuteOfDay || now.hour >= 18) return false;
    return !store.notes.any((n) => n.id == _dayId(now));
  }

  Future<void> tick() async {
    final now = _clock();
    if (_busy) return;
    await settle(now);
    if (!due(now) || ai.running != null) return;
    _busy = true;
    try {
      // 오늘 표시를 잡고, 동기화 한 바퀴 뒤에도 내 것인지 확인 (다른 PC가 잡았으면 물러남)
      final id = _dayId(now);
      final me = ai.deviceId;
      store.saveNote(AiNote(id: id, type: 'auto', title: '자동 실행', body: '', createdAt: now, by: me, claimedAt: now));
      await Future<void>.delayed(claimWait);
      final mine = store.notes.where((n) => n.id == id).firstOrNull;
      if (mine == null || mine.by != me) return;
      await run(now);
    } finally {
      _busy = false;
    }
  }

  /// 주간 정산 알림 (AI 안 씀): 정산 시각 ~ 초기화 사이에 한 번, 여러 PC 중 한 대만
  Future<void> settle(DateTime now) async {
    if (!settleEvent || !sendEvent || !ai.supported) return;
    for (final g in store.games) {
      final s = weeklySettlement(g, now);
      if (s == null || now.isBefore(s.when) || now.difference(s.when) > const Duration(hours: 12)) continue;
      final id = 'settle:${g.id}:${g.weekKey(now)}';
      if (store.notes.any((n) => n.id == id)) continue;
      final me = ai.deviceId;
      store.saveNote(AiNote(id: id, type: 'auto', title: '주간 정산', body: '', createdAt: now, by: me, claimedAt: now));
      await Future<void>.delayed(claimWait);
      if (store.notes.where((n) => n.id == id).firstOrNull?.by != me) continue;
      store.addEvent(s.title, s.body, url: '/');
    }
  }

  /// 브리핑(+월요일 리포트) 실행. 설정 화면의 '지금 해 보기'도 이걸 부른다
  Future<String> run(DateTime now) async {
    final lines = <String>[];
    try {
      final plan = await ai.planToday();
      if (mergeDecree) {
        final day = DateFormat('yyyy-MM-dd').format(now);
        store.saveNote(AiNote(
            id: briefId(now), type: 'auto', title: '오늘 브리핑', body: briefingText(plan, store, now, full: true),
            createdAt: now, date: day, by: ai.deviceId));
        // 지난 브리핑은 일주일만 남긴다 (칙서가 최근 3일로 "요즘 오는지"를 봄)
        final old = now.subtract(const Duration(days: 7));
        for (final n in store.notes.where((n) => n.id.startsWith('brief:') && n.createdAt.isBefore(old)).toList()) {
          store.deleteNote(n);
        }
        lines.add('칙서에 넘김');
      } else {
        final brief = briefingText(plan, store, now);
        if (sendEvent) store.addEvent('오늘 브리핑', brief, url: '/');
        lines.add('브리핑 보냄');
      }
      if (mondayReport && now.weekday == DateTime.monday) {
        final r = await ai.weeklyReport();
        if (sendEvent) {
          store.addEvent('주간 리포트', [r.body, ...r.bullets.take(3).map((b) => '· $b')].join('\n'), url: '/');
        }
        lines.add('주간 리포트 보냄');
      }
    } on ClaudeCliException catch (e) {
      lines.add('실패: ${e.message}');
      if (sendEvent) store.addEvent('아침 브리핑 실패', 'PC의 Claude가 답하지 못했어요: ${e.message}');
    }
    lastResult = '${DateFormat('M/d HH:mm').format(now)} ${lines.join(' · ')}';
    final done = store.notes.where((n) => n.id == _dayId(now)).firstOrNull;
    if (done != null) {
      store.saveNote(AiNote(
          id: done.id, type: 'auto', title: '자동 실행', body: lastResult!, createdAt: done.createdAt,
          by: done.by, claimedAt: done.claimedAt));
    }
    notifyListeners();
    return lastResult!;
  }
}

/// 칙서에 합칠 브리핑 행 id (`ai` 행, PC 마을 `lib/planner.ts` `readBrief`가 읽음)
String briefId(DateTime d) => 'brief:${DateFormat('yyyy-MM-dd').format(d)}';

/// 브리핑 글: 계획 한 줄 + 첫 일정 + 마감 + 게임 + 시간표 앞부분.
/// [full]이면 칙서용으로 길게 (계획 전문·시간표 전부·하위 단계·요점)
String briefingText(AiNote plan, AppStore store, DateTime now, {bool full = false}) {
  final today = store.schedulesOn(now).where((s) => !s.done && (!store.hideGames || s.gameId == null)).toList();
  final due = store.tasks.where((t) => t.isDueBy(now)).toList();
  final b = StringBuffer();
  if (plan.body.isNotEmpty) b.writeln(full ? plan.body.trim() : plan.body.split('\n').first);
  if (today.isNotEmpty) {
    final f = today.first;
    b.writeln('일정 ${today.length}개 · 첫 일정 ${f.allDay ? '종일' : DateFormat('HH:mm').format(f.start)} ${f.title}');
  }
  if (due.isNotEmpty) {
    if (full) {
      b.writeln('오늘까지 ${due.length}개:');
      for (final t in due) {
        b.writeln('- ${t.title}${t.steps.isEmpty ? '' : ' (단계 ${t.stepsDone}/${t.steps.length}${t.steps.where((x) => !x.done).map((x) => ' · 다음: ${x.title}').take(1).join()})'}');
      }
    } else {
      b.writeln('오늘까지 ${due.length}개: ${due.take(3).map((t) => t.title).join(', ')}');
    }
  }
  if (!store.hideGames) {
    final g = gameBriefLine(store, now);
    if (g != null) b.writeln(g);
  }
  if (full && plan.blocks.isNotEmpty) b.writeln('비서가 짠 시간표:');
  for (final blk in full ? plan.blocks : plan.blocks.take(4)) {
    b.writeln(full ? '- ${blk.start}–${blk.end} ${blk.title}${blk.note.isEmpty ? '' : ' (${blk.note})'}' : '${blk.start} ${blk.title}');
  }
  if (full) {
    for (final t in plan.bullets) {
      b.writeln('· $t');
    }
  }
  return b.toString().trim();
}

/// 🎮 오늘 남은 일일 숙제 · 이번 주 남은 보스(수익). 없으면 null
String? gameBriefLine(AppStore store, DateTime now) {
  var daily = 0, bosses = 0, meso = 0;
  for (final g in store.games) {
    daily += choreCells(g, store.activeCharacters).where((c) => c.period == ChorePeriod.daily && !c.done(g, now)).length;
    for (final c in g.activeChores) {
      if (!c.isBoss || g.isMonthly(c) || g.isChoreDone(c, now)) continue;
      bosses++;
      meso += g.bossIncome(c);
    }
  }
  if (daily == 0 && bosses == 0) return null;
  return [
    if (daily > 0) '오늘 숙제 $daily개',
    if (bosses > 0) '이번 주 남은 보스 $bosses개 (약 ${koreanNumber(meso)} 메소)',
  ].join(' ');
}

class AutopilotScope extends InheritedNotifier<Autopilot> {
  const AutopilotScope({super.key, required Autopilot autopilot, required super.child}) : super(notifier: autopilot);

  static Autopilot? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AutopilotScope>()?.notifier;
}
