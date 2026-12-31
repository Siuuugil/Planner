import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/maple_character.dart';
import 'item_maker.dart';
import 'nexon_api.dart';
import 'spec_up.dart';
import 'upgrade_log.dart';

/// 같은 직업 표본의 상태
class PeerState {
  PeerState({this.day = '', this.today = 0, this.turn = 0, this.band = '', this.first = 1, this.last = 0, this.bandDay = ''});

  /// 마지막으로 받은 날과 그날 받은 사람 수
  String day;
  int today;

  /// 몇 번째 쪽까지 봤는지 (이름을 저장하지 않으므로 이걸로 겹치지 않게 돌아가며 본다)
  int turn;

  /// 내 레벨대('280')가 있는 랭킹 쪽수
  String band;
  int first, last;
  String bandDay;

  Map<String, dynamic> toJson() =>
      {'day': day, 'today': today, 'turn': turn, 'band': band, 'first': first, 'last': last, 'bandDay': bandDay};

  factory PeerState.fromJson(Map<String, dynamic> j) => PeerState(
        day: '${j['day'] ?? ''}',
        today: (j['today'] as num? ?? 0).toInt(),
        turn: (j['turn'] as num? ?? 0).toInt(),
        band: '${j['band'] ?? ''}',
        first: (j['first'] as num? ?? 1).toInt(),
        last: (j['last'] as num? ?? 0).toInt(),
        bandDay: '${j['bandDay'] ?? ''}',
      );
}

/// 메이플 탭 고도화가 넥슨에서 더 받는 것: 내 강화 기록, 연무장 딜, 같은 직업 표본. **모두 이 기기에만 저장한다** (동기화 안 함).
///
/// 개발 단계 키는 하루 1,000번까지라, 숙제 갱신 몫을 남기려고 [budget]번을 넘으면 여기 것은 더 부르지 않는다.
class MapleExtra {
  MapleExtra(this._prefs, {required this.api, required this.clock, required this.changed}) {
    _load();
  }

  final SharedPreferences _prefs;
  final NexonApi Function() api;
  final DateTime Function() clock;
  final void Function() changed;

  /// 하루에 이만큼 부르면 그날은 멈춘다 (한도 1,000번)
  static const budget = 600;

  /// 하루에 새로 받는 표본, 그중 유니온·HEXA·무릉까지 받는 사람
  static const peersPerDay = 60, detailPerDay = 20;

  /// 직업 하나에 가지고 있는 표본, 지우기까지의 날
  static const peersKept = 900, peerDays = 30;

  /// 강화 기록을 보관하는 날
  static const logDays = 62;

  static const _callsKey = 'nx_calls', _logKey = 'nx_upgrade_log', _peerKey = 'nx_peers', _peerStateKey = 'nx_peer_state';
  static const _iconKey = 'nx_item_icons', _dpsKey = 'nx_practice_dps', _rebuyKey = 'nx_rebuy', _baseKey = 'nx_item_bases';

  /// 강화 기록에 남기는 것이 늘면 올린다. 옛 기록은 날마다 다시 받는다 (2 = 샤타포스 파괴 감소·미라클 타임)
  static const logVersion = 2;

  /// 부르는 간격 (개발 단계 1초 5번). 테스트에서 0으로
  Duration gap = const Duration(milliseconds: 260);

  DateTime get _kst => clock().toUtc().add(const Duration(hours: 9));
  String _date(int daysAgo) {
    final t = _kst;
    return DateFormat('yyyy-MM-dd').format(DateTime(t.year, t.month, t.day - daysAgo));
  }

  void _load() {
    Map<String, dynamic>? read(String key) {
      try {
        final raw = _prefs.getString(key);
        return raw == null ? null : (jsonDecode(raw) as Map).cast<String, dynamic>();
      } catch (_) {
        return null;
      }
    }

    try {
      final j = read(_logKey);
      if (j != null) {
        if (j['v'] == logVersion) logDaysDone.addAll((j['days'] as List).cast<String>());
        logs.addAll([for (final l in j['logs'] as List) UpgradeLog.fromJson(l as Map)]);
      }
    } catch (_) {
      logDaysDone.clear();
      logs.clear();
    }
    try {
      read(_peerKey)?.forEach((job, v) => peers[job] = peersFromJson((v as Map).cast<String, dynamic>()));
      read(_peerStateKey)?.forEach((job, v) => peerState[job] = PeerState.fromJson((v as Map).cast<String, dynamic>()));
    } catch (_) {
      peers.clear();
    }
    // 약관: 30일이 지난 표본은 지운다
    final old = _date(peerDays);
    for (final l in peers.values) {
      l.removeWhere((p) => p.date.compareTo(old) < 0);
    }
    read(_iconKey)?.forEach((k, v) => icons[k] = '$v');
    read(_rebuyKey)?.forEach((k, v) => rebuys[k] = (v as num).toInt());
    try {
      read(_baseKey)?.forEach((k, v) => bases[k] = ItemBase.fromJson(k, (v as Map).cast<String, dynamic>()));
    } catch (_) {
      bases.clear();
    }
    read(_dpsKey)?.forEach((k, v) {
      if (v is Map) _dps[k] = ('${v['d']}', (v['v'] as num?)?.toDouble());
    });
  }

  // ── 하루 호출 수 ──

  int get callsToday {
    final p = (_prefs.getString(_callsKey) ?? '').split(' ');
    return p.length == 2 && p[0] == _date(0) ? int.tryParse(p[1]) ?? 0 : 0;
  }

  void countCall() => _prefs.setString(_callsKey, '${_date(0)} ${callsToday + 1}');

  bool get _full => callsToday >= budget;

  Future<void> _wait() => Future<void>.delayed(gap);

  /// 키를 바꾸면 앞 계정의 강화 기록은 지운다
  void clearAccount() {
    logs.clear();
    logDaysDone.clear();
    logError = null;
    _logsAt = null;
    _dps.clear();
    rebuys.clear();
    for (final k in [_logKey, _dpsKey, _rebuyKey]) {
      _prefs.remove(k);
    }
  }

  // ── 내 강화 기록 ──

  final List<UpgradeLog> logs = [];

  /// 다 받은 날들
  final Set<String> logDaysDone = {};
  bool logsLoading = false;

  /// (받은 날, 받을 날)
  (int, int)? logProgress;
  String? logError;
  DateTime? _logsAt;

  bool get hasLogs => logDaysDone.isNotEmpty;

  /// 지난 30일(이번 달 전체)의 강화 기록을 하루씩 받는다. 받은 날은 다시 안 받고, 오늘과 어제만 새로 본다. 10분 캐시
  Future<void> loadLogs({bool force = false}) async {
    final now = clock();
    if (logsLoading || (!force && _logsAt != null && now.difference(_logsAt!) < const Duration(minutes: 10))) return;
    logsLoading = true;
    logError = null;
    changed();
    try {
      final dates = [
        for (var k = 0; k <= 30; k++)
          if (k <= 1 || !logDaysDone.contains(_date(k))) _date(k),
      ];
      var done = 0, failed = 0;
      for (final d in dates) {
        logProgress = (done++, dates.length);
        changed();
        if (_full) {
          logError = '오늘 넥슨에 물어볼 수 있는 만큼 다 물어봤어요. 나머지는 내일 이어서 받을게요.';
          break;
        }
        try {
          final list = await _day(d);
          logs
            ..removeWhere((l) => l.date == d)
            ..addAll(list);
          logDaysDone.add(d);
          failed = 0;
        } on NexonApiException catch (e) {
          if (e.code == 'OPENAPI00009') continue; // 아직 준비 안 된 날
          failed++;
          if (failed >= 2 || const {'OPENAPI00005', 'OPENAPI00006', 'OPENAPI00007', 'OPENAPI00010', 'OPENAPI00011'}.contains(e.code)) {
            logError = e.message;
            break;
          }
        }
      }
      final old = _date(logDays);
      logs
        ..removeWhere((l) => l.date.compareTo(old) < 0)
        ..sort((a, b) => a.at.compareTo(b.at));
      logDaysDone.removeWhere((d) => d.compareTo(old) < 0);
      _logsAt = now;
      _prefs.setString(_logKey, jsonEncode({'v': logVersion, 'days': logDaysDone.toList(), 'logs': [for (final l in logs) l.toJson()]}));
    } catch (_) {
      logError = '강화 기록을 읽지 못했어요.';
    } finally {
      logsLoading = false;
      logProgress = null;
      changed();
    }
  }

  Future<List<UpgradeLog>> _day(String date) async {
    final out = <String, UpgradeLog>{};
    Future<void> all(Future<Map<String, dynamic>> Function(String date, {String? cursor}) get, String field,
        UpgradeLog? Function(Map) parse) async {
      String? cursor;
      for (var page = 0; page < 10; page++) {
        final j = await get(date, cursor: cursor);
        await _wait();
        for (final m in (j[field] as List? ?? []).whereType<Map>()) {
          UpgradeLog? l;
          try {
            l = parse(m);
          } catch (_) {} // 모르는 모양의 줄은 건너뛴다
          if (l != null) out['${l.kind.index}${l.cube}${l.id2}'] = l;
        }
        cursor = '${j['next_cursor'] ?? ''}';
        if (cursor.isEmpty) return;
      }
    }

    final a = api();
    await all(a.starforceHistory, 'starforce_history', UpgradeLog.starforce);
    await all(a.potentialHistory, 'potential_history', UpgradeLog.potential);
    await all(a.cubeHistory, 'cube_history', (m) => UpgradeLog.potential(m, cube: true));
    return [for (final l in out.values) if (l.date == date) l];
  }

  // ── 터졌을 때 다시 산 값 (직접 적음) ──

  /// '2026-12|아이템' → 메소
  final Map<String, int> rebuys = {};

  static String rebuyKey(DateTime month, String item) => '${month.year}-${month.month.toString().padLeft(2, '0')}|$item';

  void setRebuy(DateTime month, String item, int meso) {
    meso > 0 ? rebuys[rebuyKey(month, item)] = meso : rebuys.remove(rebuyKey(month, item));
    _prefs.setString(_rebuyKey, jsonEncode(rebuys));
    changed();
  }

  // ── 아이템 메이커가 고를 장비 (내 장비와 표본에서 본 것) ──

  final Map<String, ItemBase> bases = {};

  /// 장비창 응답에서 기본 옵션을 모은다
  void learnBases(Iterable<Map> items, {bool save = true}) {
    for (final i in items) {
      final b = ItemBase.fromNexon(i.cast<String, dynamic>());
      if (b != null) bases[b.name] = b;
    }
    if (save) _saveBases();
  }

  void _saveBases() => _prefs.setString(_baseKey, jsonEncode({for (final b in bases.values) b.name: b.toJson()}));

  // ── 연무장 딜 ──

  final Map<String, (String, double?)> _dps = {};

  /// 1초에 넣은 대미지 (기록이 없으면 null)
  double? dpsOf(MapleCharacter c) => _dps[c.id]?.$2;

  /// 게임 연무장에 등록한 마지막 리플레이. 하루에 한 번
  Future<void> loadPractice(MapleCharacter c) async {
    if (_dps[c.id]?.$1 == _date(0) || _full) return;
    final had = _dps[c.id]?.$2;
    _dps[c.id] = (_date(0), had);
    double? v;
    try {
      final list = ((await api().replayIds(c.ocid))['replay_list'] as List? ?? []).whereType<Map>().toList()
        ..sort((a, b) => '${b['register_date'] ?? ''}'.compareTo('${a['register_date'] ?? ''}'));
      final id = '${list.firstOrNull?['replay_id'] ?? ''}';
      if (id.isNotEmpty) {
        final r = await api().replayResult(id);
        final damage = double.tryParse('${r['total_damage'] ?? ''}'), ms = double.tryParse('${r['total_play_time'] ?? ''}');
        if (damage != null && ms != null && ms > 0 && damage > 0) v = damage / (ms / 1000);
      }
    } catch (_) {
      v = had; // 기록이 없거나 못 읽음
    }
    _dps[c.id] = (_date(0), v);
    _prefs.setString(_dpsKey, jsonEncode({for (final e in _dps.entries) e.key: {'d': e.value.$1, 'v': e.value.$2}}));
    changed();
  }

  // ── 같은 직업 표본 ──

  final Map<String, List<Peer>> peers = {};
  final Map<String, PeerState> peerState = {};

  /// 아이템 이름 → 그림 (표본 장비에서 모은 것)
  final Map<String, String> icons = {};
  bool peersLoading = false;

  static int bandOf(int level) => level ~/ 10 * 10;

  /// 내 레벨대의 같은 직업 표본
  List<Peer> peersOf(MapleCharacter c) {
    final b = bandOf(c.level);
    return [for (final p in peers[c.job] ?? const <Peer>[]) if (bandOf(p.level) == b) p];
  }

  String? lastDay(MapleCharacter c) =>
      peersOf(c).map((p) => p.date).fold<String?>(null, (a, d) => a == null || d.compareTo(a) > 0 ? d : a);

  /// 하루에 한 번: 아직 [peersNeeded]명이 안 모인 직업부터 [peersPerDay]명 받는다.
  /// [cutOf]는 그 캐릭터의 다음 벽 전투력 (목표 구간에 든 사람은 유니온·HEXA·무릉도 받는다)
  Future<void> collectPeers(List<MapleCharacter> chars, {String? firstId, int? Function(MapleCharacter)? cutOf}) async {
    if (peersLoading || chars.isEmpty) return;
    final today = _date(0);
    final used = peerState.values.where((s) => s.day == today).fold(0, (a, s) => a + s.today);
    if (used >= peersPerDay) return;
    final list = [for (final c in chars) if (rankingClass(c.job) != null && c.level >= 200 && (c.combatPower ?? 0) > 0) c]
      ..sort((a, b) {
        int rank(MapleCharacter c) => (peersOf(c).length >= peersNeeded ? 2 : 0) + (c.id == firstId ? 0 : 1);
        return rank(a).compareTo(rank(b)); // 같으면 원래 순서 (병합 정렬이라 그대로)
      });
    if (list.isEmpty) return;
    peersLoading = true;
    try {
      _purge();
      await _sample(list.first, peersPerDay - used, cutOf?.call(list.first));
    } on NexonApiException {
      // 한도·점검 등: 다음에 이어서
    } catch (_) {
    } finally {
      peersLoading = false;
      _savePeers();
      changed();
    }
  }

  void _purge() {
    final old = _date(peerDays);
    for (final l in peers.values) {
      l.removeWhere((p) => p.date.compareTo(old) < 0);
      if (l.length > peersKept) l.removeRange(0, l.length - peersKept);
    }
  }

  void _savePeers() {
    final names = {for (final l in peers.values) for (final p in l) for (final g in p.gear) g.name};
    icons.removeWhere((k, _) => !names.contains(k));
    _prefs
      ..setString(_peerKey, jsonEncode({for (final e in peers.entries) if (e.value.isNotEmpty) e.key: peersToJson(e.value)}))
      ..setString(_peerStateKey, jsonEncode({for (final e in peerState.entries) e.key: e.value.toJson()}))
      ..setString(_iconKey, jsonEncode(icons));
    _saveBases();
  }

  Future<void> _sample(MapleCharacter c, int want, int? cut) async {
    final a = api(), job = rankingClass(c.job)!, band = bandOf(c.level);
    final s = peerState.putIfAbsent(c.job, PeerState.new);
    // 오늘 랭킹은 아침에 나와서 어제 것을 쓴다
    final rankDay = _date(1);
    final cache = <int, List<Map>>{};
    Future<List<Map>> page(int n) async {
      if (cache[n] case final l?) return l;
      final j = await a.ranking(rankDay, job: job, page: n);
      await _wait();
      return cache[n] = (j['ranking'] as List? ?? []).whereType<Map>().toList();
    }

    int level(Map m) => (m['character_level'] as num?)?.toInt() ?? 0;
    if (s.band != '$band' || s.bandDay.compareTo(_date(7)) < 0 || s.last < s.first) {
      // 레벨 높은 순이라, 내 레벨대가 시작하는 쪽과 끝나는 쪽을 반씩 좁혀 찾는다
      Future<int> find(bool Function(List<Map>) before) async {
        var lo = 1, hi = 1;
        while (before(await page(hi)) && hi < 4096) {
          lo = hi;
          hi *= 2;
        }
        while (lo < hi) {
          final mid = (lo + hi) ~/ 2;
          before(await page(mid)) ? lo = mid + 1 : hi = mid;
        }
        return lo;
      }

      s
        ..first = await find((l) => l.isNotEmpty && level(l.last) > band + 9)
        ..last = await find((l) => l.isNotEmpty && level(l.last) >= band)
        ..band = '$band'
        ..bandDay = _date(0);
    }
    final pages = math.max(1, s.last - s.first + 1);
    final list = peers.putIfAbsent(c.job, () => []);
    final range = targetRange(c.combatPower!, cut);
    var details = 0, misses = 0;
    if (s.day != _date(0)) {
      s
        ..day = _date(0)
        ..today = 0;
    }
    // 한 쪽에서 20명씩, 열 바퀴 돌 때까지 같은 사람이 겹치지 않게 (이름을 저장하지 않아서 자리로 나눈다)
    while (want > 0) {
      final t = s.turn++;
      final step = _coprime(pages);
      final rows = await page(s.first + (t * step) % pages);
      final offset = (t ~/ pages) % 10;
      var got = 0;
      for (var i = offset; i < rows.length && want > 0; i += 10) {
        if (bandOf(level(rows[i])) != band) continue;
        if (_full) return;
        final p = await _peer(a, rows[i], range, details < detailPerDay);
        if (p == null) continue;
        got++;
        want--;
        s.today++;
        if (p.hexa != null || p.union != null) details++;
        list.add(p);
      }
      _savePeers();
      changed();
      if (got == 0 && ++misses >= 3) return;
    }
  }

  static int _coprime(int n) {
    var k = (n * 0.62).round();
    while (k > 1 && k.gcd(n) != 1) {
      k--;
    }
    return math.max(1, k);
  }

  Future<Peer?> _peer(NexonApi a, Map row, (int, int) range, bool detail) async {
    Future<Map<String, dynamic>> get(Future<Map<String, dynamic>> f) async {
      try {
        return await f;
      } on NexonApiException catch (e) {
        if (e.code == 'OPENAPI00007' || e.code == 'OPENAPI00005' || e.code == null) rethrow;
        return const {};
      } finally {
        await _wait();
      }
    }

    String ocid;
    try {
      ocid = await a.ocid('${row['character_name']}');
    } on NexonApiException catch (e) {
      if (e.code == 'OPENAPI00007' || e.code == 'OPENAPI00005' || e.code == null) rethrow;
      return null;
    } finally {
      await _wait();
    }
    final power = NexonApi.combatPower(await get(a.stat(ocid))) ?? 0;
    if (power <= 0) return null; // 오래 접속하지 않은 캐릭터
    final gear = <PeerItem>[];
    final worn = ((await get(a.itemEquipment(ocid)))['item_equipment'] as List? ?? []).whereType<Map>().toList();
    learnBases(worn, save: false);
    for (final i in worn) {
      final g = GearItem.fromNexon(i.cast<String, dynamic>());
      gear.add(PeerItem(g.slot, g.name, g.star, gradeRank(g.grade)));
      if (g.icon.isNotEmpty) icons[g.name] = g.icon;
    }
    if (gear.isEmpty) return null;
    int? hexa, union, dojang;
    if (detail && power >= range.$1 && power <= range.$2) {
      final h = await get(a.hexaMatrix(ocid));
      hexa = hexaSum(h);
      union = ((await get(a.union(ocid)))['union_level'] as num?)?.toInt();
      dojang = ((await get(a.dojang(ocid)))['dojang_best_floor'] as num?)?.toInt();
    }
    return Peer(
      date: _date(0),
      level: (row['character_level'] as num).toInt(),
      power: power,
      gear: gear,
      hexa: hexa,
      union: union,
      dojang: dojang,
    );
  }

  static int? hexaSum(Map<String, dynamic> hexa) {
    final l = (hexa['character_hexa_core_equipment'] as List?)?.whereType<Map>();
    return l?.fold<int>(0, (a, h) => a + ((h['hexa_core_level'] as num?)?.toInt() ?? 0));
  }
}
