import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_store.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../models/schedule.dart';
import 'nexon_api.dart';
import 'scheduler.dart';

/// 검색 결과 미리보기 (아직 저장 안 함)
class MapleLookup {
  MapleLookup(this.character, this.stat);

  final MapleCharacter character;
  final Map<String, dynamic> stat;
}

/// 넥슨 API 키 관리 + 캐릭터 검색·갱신·과거 기록 불러오기.
/// API 키는 이 기기에만 저장한다 (동기화 안 함).
class MapleService extends ChangeNotifier {
  MapleService(this.store, this._prefs, {this.proxy}) {
    _key = _prefs.getString(_prefKey) ?? '';
    // 지난번에 받은 이벤트 공지 (캘린더가 바로 보여 줄 수 있게)
    try {
      final raw = _prefs.getString('nx_events_cache');
      if (raw != null) {
        events = [for (final e in jsonDecode(raw) as List) NexonEvent.fromJson((e as Map).cast<String, dynamic>())];
      }
    } catch (_) {}
  }

  static const _prefKey = 'nexon_api_key';

  /// 웹: 로그인 상태면 중계 서버를 돌려준다 (아니면 null → 넥슨 직접 호출)
  final NexonProxy? Function()? proxy;
  final AppStore store;
  final SharedPreferences _prefs;
  late String _key;

  /// 캐릭터별 진행 중 작업 (중복 갱신 방지·로딩 표시)
  final Set<String> busy = {};

  /// 장비는 크고 자주 안 바뀌므로 저장하지 않고 화면에서만 캐시
  final Map<String, Map<String, dynamic>> equipmentCache = {};
  final Map<String, Map<String, dynamic>> statCache = {};

  bool get hasKey => _key.isNotEmpty;
  String get key => _key;

  static Future<MapleService> open(AppStore store, {NexonProxy? Function()? proxy}) async =>
      MapleService(store, await SharedPreferences.getInstance(), proxy: proxy);

  void setKey(String k) {
    _key = k.trim();
    _prefs.setString(_prefKey, _key);
    notifyListeners();
  }

  NexonApi _api() {
    if (!hasKey) throw NexonApiException('설정에서 넥슨 Open API 키를 먼저 입력해 주세요.');
    return NexonApi(_key, proxy: proxy?.call());
  }

  /// 한국 시간 기준 날짜 'yyyy-MM-dd'
  static String kstDate(DateTime t) =>
      DateFormat('yyyy-MM-dd').format(t.toUtc().add(const Duration(hours: 9)));

  MapleCharacter _fromBasic(String id, String ocid, Map<String, dynamic> b, int? combat) =>
      MapleCharacter(
        id: id,
        name: b['character_name'] as String? ?? '',
        ocid: ocid,
        world: b['world_name'] as String? ?? '',
        job: b['character_class'] as String? ?? '',
        level: (b['character_level'] as num?)?.toInt() ?? 0,
        expRate: NexonApi.expRate(b),
        combatPower: combat,
        image: b['character_image'] as String? ?? '',
        guild: b['character_guild_name'] as String?,
        updatedAt: DateTime.now(),
      );

  /// 닉네임으로 찾기 (저장 안 함)
  Future<MapleLookup> search(String name) async => lookup(await _api().ocid(name.trim()));

  /// 이 API 키 계정의 캐릭터 (레벨 높은 순)
  Future<List<AccountCharacter>> accountCharacters() async {
    final j = await _api().characterList();
    return [
      for (final a in (j['account_list'] as List? ?? []).whereType<Map>())
        for (final c in (a['character_list'] as List? ?? []).whereType<Map>())
          (
            ocid: '${c['ocid'] ?? ''}',
            name: '${c['character_name'] ?? ''}',
            world: '${c['world_name'] ?? ''}',
            job: '${c['character_class'] ?? ''}',
            level: (c['character_level'] as num?)?.toInt() ?? 0,
          ),
    ]..sort((a, b) => b.level.compareTo(a.level));
  }

  Future<MapleLookup> lookup(String ocid) async {
    final api = _api();
    final results = await Future.wait([api.basic(ocid), api.stat(ocid)]);
    final c = _fromBasic(newId(), ocid, results[0], NexonApi.combatPower(results[1]));
    c.putSnapshot(MapleSnapshot(
      date: kstDate(DateTime.now()),
      level: c.level,
      expRate: c.expRate,
      combatPower: c.combatPower,
    ));
    return MapleLookup(c, results[1]);
  }

  void add(MapleLookup l) {
    statCache[l.character.id] = l.stat;
    store.upsertCharacter(l.character);
  }

  /// 최신 정보로 갱신하고 오늘 기록을 남긴다.
  Future<void> refresh(MapleCharacter c) async {
    if (busy.contains(c.id)) return;
    busy.add(c.id);
    notifyListeners();
    try {
      final api = _api();
      final results = await Future.wait([api.basic(c.ocid), api.stat(c.ocid)]);
      statCache[c.id] = results[1];
      final fresh = _fromBasic(c.id, c.ocid, results[0], NexonApi.combatPower(results[1]));
      // 기다리는 사이 지웠으면 되살리지 않고, 순서·장비 등은 지금 값을 이어받는다
      final cur = store.characterById(c.id);
      if (cur == null) return;
      fresh
        ..order = cur.order
        ..history.addAll(cur.history)
        ..gear.addAll(cur.gear);
      // 심볼 (실패해도 갱신은 계속, 이전 값 유지)
      try {
        final sym = await api.symbolEquipment(c.ocid);
        fresh.symbols.addAll([
          for (final s in (sym['symbol'] as List? ?? [])) if (s is Map) MapleSymbol.fromNexon(s.cast<String, dynamic>()),
        ]);
      } catch (_) {
        fresh.symbols.addAll(cur.symbols);
      }
      final latest = store.characterById(c.id);
      if (latest == null) return;
      fresh.order = cur.order;
      fresh.scores.addAll(latest.scores); // 갱신을 기다리는 사이 적은 환산도 남게 마지막에 이어받는다
      fresh.putSnapshot(MapleSnapshot(
        date: kstDate(DateTime.now()),
        level: fresh.level,
        expRate: fresh.expRate,
        combatPower: fresh.combatPower,
      ));
      store.upsertCharacter(fresh);
      syncSymbolChore(fresh);
    } finally {
      busy.remove(c.id);
      notifyListeners();
    }
    await loadScheduler(c, force: true);
  }

  // ── 게임 스케줄러 (숙제·보스 자동 체크) ──

  final Map<String, SchedulerState> schedulerCache = {};
  final Map<String, DateTime> _schedulerAt = {};

  /// 못 불러온 까닭 (캐릭터 id → 글)
  final Map<String, String> schedulerError = {};

  bool get autoScheduler => _prefs.getBool('auto_scheduler') ?? true;
  set autoScheduler(bool v) {
    _prefs.setBool('auto_scheduler', v);
    notifyListeners();
  }

  /// 게임에서 끝낸 숙제·보스를 읽어 체크한다 (체크를 풀지는 않는다). 오류는 [schedulerError]에만 남긴다. 10분 캐시
  Future<void> loadScheduler(MapleCharacter c, {bool force = false}) async {
    final at = _schedulerAt[c.id];
    if (!hasKey || (!force && at != null && DateTime.now().difference(at) < const Duration(minutes: 10))) return;
    _schedulerAt[c.id] = DateTime.now();
    try {
      final s = SchedulerState.fromNexon(await _api().scheduler(c.ocid));
      schedulerCache[c.id] = s;
      schedulerError.remove(c.id);
      final now = store.characterById(c.id);
      if (autoScheduler && now != null) checkFromScheduler(now, s);
    } on NexonApiException catch (e) {
      schedulerError[c.id] = switch (e.code) {
        'OPENAPI00002' || 'OPENAPI00003' || 'OPENAPI00004' =>
          'API 키를 만든 넥슨 계정의 캐릭터만 볼 수 있어요. 내 캐릭터라면 오늘 한 번 접속한 뒤 다시 불러오세요.',
        _ => e.message,
      };
    } catch (_) {
      schedulerError[c.id] = '게임 스케줄러를 읽지 못했어요.';
    }
    notifyListeners();
  }

  /// 스케줄러에서 끝난 것을 앱에도 체크. 새로 체크한 개수
  int checkFromScheduler(MapleCharacter c, SchedulerState s) {
    final g = store.findMapleGame() ?? store.crystalGame();
    return g == null ? 0 : store.markDone(g, s.doneChores(g, c.name, DateTime.now()));
  }

  // ── 스펙 (유니온·HEXA·무릉) ──

  final Map<String, MapleSpec> specCache = {};

  /// 스탯·유니온·HEXA·무릉을 한꺼번에. 하나가 실패해도 나머지는 보여 준다 (전부 실패하면 오류)
  Future<void> loadSpec(MapleCharacter c, {bool force = false}) async {
    if (!force && specCache[c.id] != null) return;
    final api = _api();
    Object? error;
    var ok = 0;
    Future<Map<String, dynamic>> get(Future<Map<String, dynamic>> f) async {
      try {
        final r = await f;
        ok++;
        return r;
      } catch (e) {
        error = e;
        return {};
      }
    }

    final r = await Future.wait([
      get(stat(c, force: force)),
      get(api.union(c.ocid)),
      get(api.hexaMatrix(c.ocid)),
      get(api.dojang(c.ocid)),
    ]);
    if (ok == 0) throw error!;
    specCache[c.id] = MapleSpec.fromNexon(r[0], r[1], r[2], r[3]);
    notifyListeners();
  }

  // ── 심볼 ──

  /// 심볼 일일 퀘스트를 숙제로 자동 관리 (만렙 아닌 심볼이 있으면 숙제를 두고, 다 만렙이면 뺌)
  bool get autoSymbolChore => _prefs.getBool('auto_symbol_chore') ?? true;
  set autoSymbolChore(bool v) {
    _prefs.setBool('auto_symbol_chore', v);
    notifyListeners();
  }

  /// 하루에 모으는 심볼 개수 (지역 하나당, 기본: 아케인 20 · 어센틱 10 · 그랜드 어센틱 10)
  int dailyGain(MapleSymbol s) =>
      _prefs.getInt(s.isArcane ? 'sym_daily_arcane' : s.isGrand ? 'sym_daily_grand' : 'sym_daily_auth') ??
      (s.isArcane ? 20 : 10);
  void setDailyGain(String kind, int v) {
    _prefs.setInt('sym_daily_$kind', v);
    notifyListeners();
  }

  /// 만렙까지 남은 날 (공식을 모르면 null)
  int? daysToMax(MapleSymbol s) {
    final left = s.toMax;
    if (left == null) return null;
    final g = dailyGain(s);
    return g <= 0 ? null : (left / g).ceil();
  }

  /// 캐릭터의 '심볼 일일 퀘스트' 숙제 맞추기 (id 가 정해져 있어 여러 기기에서 겹치지 않음)
  void syncSymbolChore(MapleCharacter c) {
    if (!autoSymbolChore || c.symbols.isEmpty) return;
    final g = store.mapleGame();
    final id = 'sym-${c.id}';
    final open = c.symbols.where((s) => !s.isMax).toList();
    final i = g.chores.indexWhere((x) => x.id == id);
    if (open.isEmpty) {
      if (i >= 0) {
        g.chores.removeAt(i);
        store.commit();
      }
      return;
    }
    final arc = open.where((s) => s.isArcane).length, auth = open.length - arc;
    final title = '심볼 일일 · ${c.name} (${[if (arc > 0) '아케인 $arc', if (auth > 0) '어센틱 $auth'].join(' · ')})';
    if (i >= 0) {
      if (g.chores[i].title == title) return;
      g.chores[i].title = title;
    } else {
      g.chores.add(Chore(id: id, title: title, period: ChorePeriod.daily, charName: c.name));
    }
    store.commit();
  }

  // ── 썬데이 메이플 (이벤트 공지 중 이것만) ──

  /// 썬데이 메이플 공지 (매주 금요일 오전 10시에 올라옴)
  static bool isSundayMaple(String title) {
    final t = title.replaceAll(' ', '');
    return t.contains('썬데이메이플') || t.contains('선데이메이플');
  }

  /// 진행 중인 이벤트 공지 전부 (끝나는 날 순). 썬데이 메이플은 [sundays], 나머지는 [others]
  List<NexonEvent> events = [];
  DateTime? _eventsAt;

  List<NexonEvent> get sundays => events.where((e) => isSundayMaple(e.title)).toList();

  /// 썬데이 메이플이 아닌 이벤트 — 일정으로 저장하지 않고 '메이플 이벤트' 칸과 캘린더에만 보여 준다
  List<NexonEvent> get others => events.where((e) => !isSundayMaple(e.title)).toList();

  /// [day]에 끝나는 이벤트 (캘린더용, 썬데이 메이플 제외)
  List<NexonEvent> othersEndingOn(DateTime day) => [
        for (final e in others)
          if (e.end != null && e.end!.year == day.year && e.end!.month == day.month && e.end!.day == day.day) e,
      ];

  /// 썬데이 메이플 날을 캘린더에 자동으로 넣기
  bool get autoEventSchedules => _prefs.getBool('auto_event_schedules') ?? true;
  set autoEventSchedules(bool v) {
    _prefs.setBool('auto_event_schedules', v);
    notifyListeners();
  }

  /// 공지를 불러온다 (썬데이 메이플은 그날 일정으로, 나머지는 보여 주기만). 금~일은 1시간, 그 밖엔 6시간 캐시
  Future<List<NexonEvent>> loadEvents({bool force = false}) async {
    final now = DateTime.now();
    final ttl = now.weekday >= DateTime.friday ? const Duration(hours: 1) : const Duration(hours: 6);
    if (!force && _eventsAt != null && now.difference(_eventsAt!) < ttl) return events;
    final j = await _api().noticeEvents();
    events = [
      for (final e in (j['event_notice'] as List? ?? [])) if (e is Map) NexonEvent.fromJson(e.cast<String, dynamic>()),
    ]..sort((a, b) => (a.end ?? DateTime(2100)).compareTo(b.end ?? DateTime(2100)));
    _eventsAt = now;
    _prefs.setString('nx_events_cache', jsonEncode(events.map((e) => e.toJson()).toList()));
    cleanupEventSchedules();
    if (autoEventSchedules) addEventSchedules();
    notifyListeners();
    return events;
  }

  /// 예전 버전이 넣은 다른 이벤트 일정(id `nx-evt-…`, 썬데이 메이플 아님)을 지운다. 지운 개수
  int cleanupEventSchedules() {
    final before = store.schedules.length;
    store.schedules.removeWhere((s) => s.id.startsWith('nx-evt-') && !isSundayMaple(s.title));
    final removed = before - store.schedules.length;
    if (removed > 0) store.commit();
    return removed;
  }

  /// 썬데이 메이플 날(일요일)에 종일 일정 '☀️ 썬데이 메이플' (id 가 공지 번호로 정해져 있어 여러 기기에서도 하나).
  /// 한 번 넣은 공지는 다시 넣지 않는다 (지운 일정이 되살아나지 않게). 넣은 개수
  int addEventSchedules() {
    final seen = (_prefs.getStringList('nx_event_seen') ?? []).toSet();
    final today = DateTime.now();
    final t0 = DateTime(today.year, today.month, today.day);
    var added = 0;
    for (final e in sundays) {
      final day = e.day;
      if (day == null || day.isBefore(t0) || day.isAfter(t0.add(const Duration(days: 30)))) continue;
      final id = 'nx-evt-${e.id}';
      // 예전 버전이 '⏰ 이벤트 끝: 썬데이…'으로 넣은 건 새 모양으로 고친다
      final old = store.schedules.where((s) => s.id == id).firstOrNull;
      if (old != null) {
        if (old.title != '☀️ 썬데이 메이플') {
          old
            ..title = '☀️ 썬데이 메이플'
            ..start = day;
          added++;
        }
        seen.add(id);
        continue;
      }
      if (seen.contains(id)) continue;
      seen.add(id);
      store.schedules.add(Schedule(
        id: id,
        title: '☀️ 썬데이 메이플',
        start: day,
        allDay: true,
        memo: e.url,
        gameId: store.mapleGame().id,
      ));
      added++;
    }
    _prefs.setStringList('nx_event_seen', seen.toList());
    if (added > 0) store.commit();
    return added;
  }

  /// 앱 시작 시: 1시간 넘게 안 갱신한 캐릭터만 조용히 갱신
  Future<void> refreshStale() async {
    if (!hasKey) return;
    for (final c in List.of(store.characters)) {
      final t = c.updatedAt;
      if (t != null && DateTime.now().difference(t) < const Duration(hours: 1)) continue;
      try {
        await refresh(c);
      } catch (_) {}
    }
  }

  /// 지난 [days]일 기록 불러오기 (하루당 API 2회). 이미 있는 날짜는 건너뜀.
  Future<int> backfill(MapleCharacter c, {int days = 14, void Function(int done, int total)? onProgress}) async {
    if (busy.contains(c.id)) return 0;
    busy.add(c.id);
    notifyListeners();
    var added = 0;
    try {
      final api = _api();
      final have = c.history.map((h) => h.date).toSet();
      final today = DateTime.now().toUtc().add(const Duration(hours: 9));
      for (var k = 1; k <= days; k++) {
        onProgress?.call(k - 1, days);
        final date = DateFormat('yyyy-MM-dd').format(today.subtract(Duration(days: k)));
        if (have.contains(date)) continue;
        try {
          final r = await Future.wait([api.basic(c.ocid, date: date), api.stat(c.ocid, date: date)]);
          final lv = (r[0]['character_level'] as num?)?.toInt();
          if (lv == null) continue; // 캐릭터 생성 전 등
          c.putSnapshot(MapleSnapshot(
            date: date,
            level: lv,
            expRate: NexonApi.expRate(r[0]),
            combatPower: NexonApi.combatPower(r[1]),
          ));
          added++;
        } on NexonApiException catch (e) {
          if (e.code == 'OPENAPI00007' || e.code == 'OPENAPI00005') rethrow;
        }
      }
      onProgress?.call(days, days);
      if (added > 0) store.upsertCharacter(c);
      return added;
    } finally {
      busy.remove(c.id);
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> equipment(MapleCharacter c, {bool force = false}) async {
    if (!force && equipmentCache[c.id] != null) return equipmentCache[c.id]!;
    final e = await _api().itemEquipment(c.ocid);
    equipmentCache[c.id] = e;
    // 장비 요약을 캐릭터에 저장 (스펙업 체크·AI 코치용, 동기화됨)
    final items = (e['item_equipment'] as List? ?? []).whereType<Map>();
    final saved = store.characterById(c.id);
    if (saved != null && items.isNotEmpty) {
      saved.gear
        ..clear()
        ..addAll(items.map((i) => GearItem.fromNexon(i.cast<String, dynamic>())));
      store.commit();
    }
    notifyListeners();
    return e;
  }

  Future<Map<String, dynamic>> stat(MapleCharacter c, {bool force = false}) async {
    if (!force && statCache[c.id] != null) return statCache[c.id]!;
    final s = await _api().stat(c.ocid);
    statCache[c.id] = s;
    notifyListeners();
    return s;
  }
}

typedef AccountCharacter = ({String ocid, String name, String world, String job, int level});

/// 스펙 요약 (저장하지 않고 화면에서만)
class MapleSpec {
  MapleSpec({required this.stats, this.unionLevel, this.artifactLevel, this.dojangFloor, this.hexa = const []});

  /// 스탯 이름 → 값 (넥슨 final_stat 그대로)
  final Map<String, String> stats;
  final int? unionLevel, artifactLevel, dojangFloor;
  final List<({String name, String type, int level})> hexa;

  factory MapleSpec.fromNexon(Map<String, dynamic> stat, Map<String, dynamic> union, Map<String, dynamic> hexa,
      Map<String, dynamic> dojang) {
    int? i(Object? v) => (v as num?)?.toInt();
    return MapleSpec(
      stats: {
        for (final s in (stat['final_stat'] as List? ?? []).whereType<Map>()) '${s['stat_name']}': '${s['stat_value'] ?? ''}',
      },
      unionLevel: i(union['union_level']),
      artifactLevel: i(union['union_artifact_level']),
      dojangFloor: i(dojang['dojang_best_floor']),
      hexa: [
        for (final h in (hexa['character_hexa_core_equipment'] as List? ?? []).whereType<Map>())
          (name: '${h['hexa_core_name'] ?? ''}', type: '${h['hexa_core_type'] ?? ''}', level: i(h['hexa_core_level']) ?? 0),
      ]..sort((a, b) => b.level.compareTo(a.level)),
    );
  }
}

/// 넥슨 이벤트 공지 하나
class NexonEvent {
  NexonEvent({required this.id, required this.title, required this.url, this.start, this.end, this.thumbnail = ''});

  final String id;
  final String title;
  final String url;
  final DateTime? start;
  final DateTime? end;
  final String thumbnail;

  /// 이벤트 날 (썬데이 메이플은 시작일 = 일요일)
  DateTime? get day {
    final d = start ?? end;
    return d == null ? null : DateTime(d.year, d.month, d.day);
  }

  Map<String, dynamic> toJson() => {
        'notice_id': id,
        'title': title,
        'url': url,
        if (start != null) 'date_event_start': start!.toIso8601String(),
        if (end != null) 'date_event_end': end!.toIso8601String(),
        'thumbnail_url': thumbnail,
      };

  factory NexonEvent.fromJson(Map<String, dynamic> j) => NexonEvent(
        id: '${j['notice_id'] ?? ''}',
        title: '${j['title'] ?? ''}',
        url: '${j['url'] ?? ''}',
        start: DateTime.tryParse('${j['date_event_start'] ?? ''}')?.toLocal(),
        end: DateTime.tryParse('${j['date_event_end'] ?? ''}')?.toLocal(),
        thumbnail: '${j['thumbnail_url'] ?? ''}',
      );
}

class MapleScope extends InheritedNotifier<MapleService> {
  const MapleScope({super.key, required MapleService maple, required super.child})
      : super(notifier: maple);

  static MapleService? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MapleScope>()?.notifier;
}
