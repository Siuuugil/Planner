import '../data/app_store.dart';
import '../maple/chore_rows.dart';
import '../maple/season.dart';
import '../models/game.dart';
import '../models/repeat.dart';
import '../widgets/maple_widgets.dart' show koreanNumber;

/// 알림 설정 (기기별, 동기화 안 함).
class NotifySettings {
  const NotifySettings({
    this.enabled = true,
    this.scheduleLeadMinutes = 10,
    this.taskHour = 9,
    this.choreHoursBefore = 2,
  });

  final bool enabled;

  /// 일정 시작 몇 분 전에 알릴지. 0이면 일정 알림 끔.
  final int scheduleLeadMinutes;

  /// 마감일 당일·종일 일정은 이 시각에 알림.
  final int taskHour;

  /// 숙제 초기화 몇 시간 전에 남은 숙제를 알릴지. 0이면 끔.
  final int choreHoursBefore;

  NotifySettings copyWith({
    bool? enabled,
    int? scheduleLeadMinutes,
    int? taskHour,
    int? choreHoursBefore,
  }) =>
      NotifySettings(
        enabled: enabled ?? this.enabled,
        scheduleLeadMinutes: scheduleLeadMinutes ?? this.scheduleLeadMinutes,
        taskHour: taskHour ?? this.taskHour,
        choreHoursBefore: choreHoursBefore ?? this.choreHoursBefore,
      );

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'scheduleLeadMinutes': scheduleLeadMinutes,
        'taskHour': taskHour,
        'choreHoursBefore': choreHoursBefore,
      };

  factory NotifySettings.fromJson(Map<String, dynamic> j) => NotifySettings(
        enabled: j['enabled'] as bool? ?? true,
        scheduleLeadMinutes: j['scheduleLeadMinutes'] as int? ?? 10,
        taskHour: j['taskHour'] as int? ?? 9,
        choreHoursBefore: j['choreHoursBefore'] as int? ?? 2,
      );
}

class Reminder {
  Reminder(this.key, this.when, this.title, this.body);

  /// 같은 대상이면 같은 키 → 같은 알림 id
  final String key;
  final DateTime when;
  final String title;
  final String body;

  int get id => key.hashCode & 0x7fffffff;

  @override
  String toString() => '$when $title / $body';
}

/// [now]부터 [days]일 안에 울릴 알림 목록 (시간순, 최대 [limit]개).
List<Reminder> planReminders(
  AppStore store,
  NotifySettings s,
  DateTime now, {
  int days = 7,
  int limit = 60,

  /// 파티 시간도 알릴지 (메이플 일정 칸의 스위치)
  bool parties = true,
}) {
  if (!s.enabled) return [];
  final end = now.add(Duration(days: days));
  final out = <Reminder>[];
  void add(Reminder r) {
    if (r.when.isAfter(now) && r.when.isBefore(end)) out.add(r);
  }

  // ⏱ 집중이 끝나는 시각 (폰·PC는 앱이 꺼져 있어도)
  final f = store.focus;
  if (f != null && !f.paused) {
    final t = store.tasks.where((t) => t.id == f.taskId).firstOrNull;
    add(Reminder('focus', f.endsAt!, f.rest ? '쉬는 시간 끝' : '${f.minutes}분 집중 끝', t?.title ?? ''));
  }

  DateTime atHour(DateTime d) => DateTime(d.year, d.month, d.day, s.taskHour);

  if (s.scheduleLeadMinutes > 0) {
    // 반복 일정은 날짜마다 펼쳐서 (회차마다 알림 키가 다름)
    for (final e in store.schedulesBetween(now, days + 1)) {
      if (e.done || (!parties && e.id.startsWith('party-'))) continue;
      final kind = e.gameId == null ? '일정' : '게임 일정';
      final key = e.isRepeat ? 's:${e.id}:${dayKey(e.start)}' : 's:${e.id}';
      if (e.allDay) {
        add(Reminder(key, atHour(e.start), '$kind · 오늘', e.title));
      } else {
        final lead = e.remindMinutes ?? s.scheduleLeadMinutes;
        add(Reminder(
          key,
          e.start.subtract(Duration(minutes: lead)),
          '$kind · $lead분 뒤',
          e.title,
        ));
      }
    }
  }

  // 챌린저스 시즌: 종료 리프가 열려 있는 동안 날마다
  final season = seasonAt(now) ?? seasonAt(end);
  if (season != null && store.activeCharacters.any((c) => c.world.contains('챌린저스'))) {
    final (from, to, _) = season.moves.last;
    for (var d = from; !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1)) {
      add(Reminder('season:${dayKey(d)}', atHour(d), '챌린저스 리프가 ${to.month}월 ${to.day}일에 끝나요',
          '그때까지 안 옮기면 캐릭터와 아이템이 사라져요'));
    }
  }

  for (final t in store.tasks) {
    if (t.done || t.due == null) continue;
    add(Reminder('t:${t.id}', atHour(t.due!), '오늘 마감 (${t.category.label})', t.title));
  }

  if (s.choreHoursBefore > 0) {
    final before = Duration(hours: s.choreHoursBefore);
    for (final g in store.games) {
      // 메이플 숙제는 표의 한 칸을 하나로 세고 '꼭' 하는 것만 알린다
      final cells = choreCells(g, store.activeCharacters);
      final daily = cells.where((c) => c.period == ChorePeriod.daily).toList();
      // 월간 보스는 주간 초기화와 상관없어서 뺀다
      final weekly = [
        ...cells.where((c) => c.period == ChorePeriod.weekly),
        for (final c in g.activeChores)
          if (c.isBoss && !g.isMonthly(c)) (name: c.title, charName: c.charName, period: c.period, chores: [c]),
      ];

      if (daily.isNotEmpty) {
        final start = g.periodStart(ChorePeriod.daily, now);
        for (var k = 1; k <= days; k++) {
          final reset = DateTime(start.year, start.month, start.day + k, g.resetHour);
          // 지금 기간은 남은 개수가 확정, 이후 기간은 초기화되어 전부 남는다.
          final left = k == 1
              ? daily.where((c) => !c.done(g, now)).length
              : daily.length;
          if (left == 0) continue;
          add(Reminder(
            'cd:${g.id}:$k',
            reset.subtract(before),
            '${g.name} 일일 숙제 $left개 남음',
            '${s.choreHoursBefore}시간 뒤 초기화돼요',
          ));
        }
      }

      // 주간 정산: 초기화 전날 저녁 8시에 안 잡은 보스·놓칠 메소·메소 목표 지연
      final settle = weeklySettlement(g, now);
      if (settle != null) add(Reminder('settle:${g.id}:${g.weekKey(now)}', settle.when, settle.title, settle.body));

      if (weekly.isNotEmpty) {
        final start = g.periodStart(ChorePeriod.weekly, now);
        final reset = DateTime(start.year, start.month, start.day + 7, g.resetHour);
        final undone = weekly.where((c) => !c.done(g, now)).toList();
        final left = undone.length;
        final meso = undone.expand((c) => c.chores).fold<int>(0, (a, c) => a + g.bossIncome(c));
        if (left > 0) {
          add(Reminder(
            'cw:${g.id}',
            reset.subtract(before),
            '${g.name} 주간 숙제 $left개 남음',
            meso > 0
                ? '결정석 ${koreanNumber(meso)} 메소가 남았어요 · ${s.choreHoursBefore}시간 뒤 초기화'
                : '${s.choreHoursBefore}시간 뒤 주간 초기화돼요',
          ));
        }
      }
    }
  }

  out.sort((a, b) => a.when.compareTo(b.when));
  return out.take(limit).toList();
}

/// 주간 정산 알림 내용 (안 잡은 주간 보스가 없으면 null). 초기화 전날 저녁 8시.
({DateTime when, String title, String body})? weeklySettlement(Game g, DateTime now) {
  final boss = g.activeChores.where((c) => c.isBoss && !g.isMonthly(c)).toList();
  final undone = boss.where((c) => !g.isChoreDone(c, now)).toList();
  if (undone.isEmpty) return null;
  final start = g.periodStart(ChorePeriod.weekly, now);
  final reset = DateTime(start.year, start.month, start.day + 7, g.resetHour);
  final when = DateTime(reset.year, reset.month, reset.day - 1, 20);
  final missed = undone.fold<int>(0, (a, c) => a + g.bossIncome(c));
  final names = undone.map((c) => c.title).toList();
  final b = StringBuffer(names.take(4).join(', '));
  if (names.length > 4) b.write(' 외 ${names.length - 4}개');
  if (missed > 0) {
    b.write('\n놓치면 ${koreanNumber(missed)} 메소');
    // 한 주 속도 (주간 + 월간을 주 단위로)
    final weekly = g.activeChores
        .where((c) => c.isBoss)
        .fold<int>(0, (a, c) => a + (g.isMonthly(c) ? g.bossIncome(c) * 12 ~/ 52 : g.bossIncome(c)));
    final goal = g.crystalGoals.where((x) => !x.achieved).firstOrNull;
    if (goal != null && weekly > 0) {
      final days = (missed / weekly * 7).ceil();
      if (days > 0) b.write(' · ${goal.title} 약 $days일 밀려요');
    }
  }
  return (when: when, title: '주간 정산 · 안 잡은 보스 ${undone.length}개', body: b.toString());
}
