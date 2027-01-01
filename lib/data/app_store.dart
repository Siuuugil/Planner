import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/ai_note.dart';
import '../models/capture.dart';
import '../models/game.dart';
import '../models/maple_character.dart';
import '../models/schedule.dart';
import '../models/task.dart';
import '../models/village_ask.dart';
import 'focus.dart';
import 'sync_row.dart';

final _rand = Random();
var _seq = 0;

/// 고유 id: 시각 + 순번 + 난수.
/// (웹은 시각 정밀도가 밀리초라 반복문에서 시각만 쓰면 id가 겹친다)
String newId() =>
    '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
    '${(_seq++ % 1296).toRadixString(36).padLeft(2, '0')}'
    '${_rand.nextInt(1 << 30).toRadixString(36)}';

bool isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// 앱 전체 상태. 기기 로컬(SharedPreferences)에 JSON으로 저장하고,
/// 바뀐 레코드는 [pending]에 쌓아 두었다가 동기화 시 서버로 올린다.
class AppStore extends ChangeNotifier {
  AppStore(this._prefs, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now {
    _load();
  }

  static const _key = 'app_data_v1';
  static const _syncKey = 'sync_state_v1';
  final SharedPreferences _prefs;
  final DateTime Function() _clock;

  final List<Schedule> schedules = [];
  final List<Game> games = [];
  final List<Task> tasks = [];
  final List<MapleCharacter> characters = [];

  /// 숙제·보스 완료 체크 (id → 기록)
  final Map<String, DoneMark> marks = {};

  /// 📥 최근 수집 (id → 수집). 보여주기용이라 [_known]에 넣지 않고 따로 저장한다.
  final Map<String, Capture> captures = {};

  /// 앱에 남겨 둘 최근 수집 개수
  static const maxCaptures = 50;

  /// 🏘 마을에 묻기 (id → 질문·답). [captures]처럼 [_known]에 넣지 않는다 (답은 PC 마을이 채움)
  final Map<String, VillageAsk> asks = {};

  /// 앱에 남겨 둘 최근 묻기 개수
  static const maxAsks = 30;

  /// PC 마을이 알려 준 주민 (마을 id → 주민들)
  final Map<String, List<VillageResident>> villageDirectory = {};

  /// AI가 만든 계획·리포트·답변 (최근 것이 앞)
  final List<AiNote> notes = [];

  /// id → 마지막으로 반영된 상태({'kind', 'data'}를 JSON 인코딩한 것). 변경 감지용.
  final Map<String, String> _known = {};

  /// id → 그 레코드가 마지막으로 바뀐 시각(UTC). 기기 간 병합 시 최신 우선.
  final Map<String, DateTime> _stamps = {};

  /// 아직 서버에 올리지 못한 변경.
  final Map<String, SyncRow> pending = {};

  /// 데이터 소유 계정. 다른 계정으로 로그인하면 로컬 데이터를 비운다.
  String? ownerId;

  /// 게임 숨기기 (회사 모드). 기기별 설정이라 동기화하지 않는다.
  bool get hideGames => _prefs.getBool('hide_games') ?? false;

  set hideGames(bool v) {
    _prefs.setBool('hide_games', v);
    notifyListeners();
  }

  static const _focusKey = 'focus_v1';

  /// ⏱ 지금 재고 있는 집중 (이 기기에만). 쌓인 시간만 할 일에 적혀 동기화된다
  FocusSession? get focus => _focus;
  late FocusSession? _focus = _readFocus();

  FocusSession? _readFocus() {
    try {
      return FocusSession.fromJson(jsonDecode(_prefs.getString(_focusKey) ?? 'null'));
    } on FormatException {
      return null;
    }
  }

  void _setFocus(FocusSession? f) {
    _focus = f;
    f == null ? _prefs.remove(_focusKey) : _prefs.setString(_focusKey, jsonEncode(f.toJson()));
  }

  /// 재던 것을 접고 [minutes]분을 그 할 일에 적는다 (할 일이 지워졌으면 버림)
  void _closeFocus(FocusSession f, DateTime day, int minutes) {
    _setFocus(null);
    if (f.rest) return;
    tasks.where((t) => t.id == f.taskId).firstOrNull?.addFocus(day, minutes);
  }

  void startFocus(Task t, int minutes, {bool rest = false}) {
    final now = _clock();
    if (_focus != null) _closeFocus(_focus!, now, _focus!.spent(now));
    _setFocus(FocusSession(taskId: t.id, minutes: minutes, endsAt: now.add(Duration(minutes: minutes)), rest: rest));
    commit();
  }

  /// 멈춤 ↔ 이어서
  void toggleFocus() {
    final f = _focus;
    if (f == null) return;
    _setFocus(f.paused ? f.resume(_clock()) : f.pause(_clock()));
    notifyListeners();
  }

  /// 중간에 그만: 지금까지 채운 분만 적는다
  void stopFocus() {
    final f = _focus;
    if (f == null) return;
    _closeFocus(f, _clock(), f.spent(_clock()));
    commit();
  }

  /// 시간이 다 됐으면 적고 그 집중을 돌려준다 (아니면 null). 앱이 꺼진 동안 끝났으면 끝난 날에 적는다
  FocusSession? settleFocus() {
    final f = _focus;
    if (f == null || !f.isOver(_clock())) return null;
    _closeFocus(f, f.endsAt!, f.minutes);
    commit();
    return f;
  }

  /// 사용자가 로컬에서 무언가를 바꿨을 때 호출 (동기화 예약용).
  VoidCallback? onLocalChange;

  static Future<AppStore> open() async =>
      AppStore(await SharedPreferences.getInstance());

  void _load() {
    final raw = _prefs.getString(_key);
    if (raw != null) {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      schedules.addAll((j['schedules'] as List? ?? [])
          .map((e) => Schedule.fromJson(e as Map<String, dynamic>)));
      games.addAll((j['games'] as List? ?? [])
          .map((e) => Game.fromJson(e as Map<String, dynamic>)));
      tasks.addAll((j['tasks'] as List? ?? [])
          .map((e) => Task.fromJson(e as Map<String, dynamic>)));
      characters.addAll((j['characters'] as List? ?? [])
          .map((e) => MapleCharacter.fromJson(e as Map<String, dynamic>)));
      notes.addAll((j['notes'] as List? ?? []).map((e) => AiNote.fromJson(e as Map<String, dynamic>)));
      for (final e in (j['captures'] as List? ?? [])) {
        final c = Capture.fromJson(e as Map<String, dynamic>);
        captures[c.id] = c;
      }
      for (final e in (j['marks'] as List? ?? [])) {
        final m = DoneMark.fromJson(e as Map<String, dynamic>);
        marks[m.id] = m;
      }
      for (final e in (j['asks'] as List? ?? [])) {
        final a = VillageAsk.fromJson(e as Map<String, dynamic>);
        asks[a.id] = a;
      }
      for (final e in ((j['villageDirectory'] as Map?) ?? {}).entries) {
        villageDirectory['${e.key}'] = [
          for (final x in (e.value as List? ?? [])) ?VillageResident.fromJson(x),
        ];
      }
    }
    _migrateLegacyChecks();
    final sync = _prefs.getString(_syncKey);
    if (sync != null) {
      final j = jsonDecode(sync) as Map<String, dynamic>;
      _known.addAll((j['known'] as Map).cast<String, String>());
      (j['stamps'] as Map).forEach(
          (k, v) => _stamps[k as String] = DateTime.parse(v as String));
      for (final r in j['pending'] as List) {
        final row = SyncRow.fromJson(r as Map<String, dynamic>);
        pending[row.id] = row;
      }
      ownerId = j['ownerId'] as String?;
    } else if (_diff()) {
      // 동기화 도입 전 데이터: 전부 올릴 대상으로 표시.
      _save();
    }
    // 예전 버전(웹)에서 겹친 id로 만들어진 가격표 정리
    var fixed = false;
    for (final g in games) {
      fixed |= g.fixDuplicateIds(newId);
    }
    if (fixed && _diff()) _save();
    _hydrate();
  }

  /// 예전 버전: 게임 레코드 안 lastDone → 완료 기록으로 옮긴다
  void _migrateLegacyChecks() {
    for (final g in games) {
      for (final c in g.chores) {
        final at = c.lastDone;
        if (at == null || marks.values.any((m) => m.choreId == c.id)) continue;
        final week = g.markKey(c, at);
        final id = DoneMark.idFor(c, week);
        marks[id] = DoneMark(
          id: id,
          gameId: g.id,
          choreId: c.id,
          at: at,
          week: c.isBoss ? week : null,
          income: c.isBoss ? g.bossIncome(c) : null,
        );
      }
    }
  }

  /// 예전 기본 에오스 비율(×0.55)로 적힌 에오스 보스 기록을 지금 비율(메포 시세)로 맞춘다.
  /// 메포 시세가 아직 없는 게임만 (예전 버전 앱이 저장하면 시세가 빠져서 다시 돌지만, 이미 맞춘 기록은 값이 달라 건너뜀)
  void _fixOldEosIncome() {
    const oldDefault = 0.55;
    for (final g in games) {
      if (g.mainMesoPrice != null || !g.charWorlds.containsValue('eos')) continue;
      if (g.eosRate == oldDefault) continue; // 사용자가 일부러 0.55로 정한 경우
      final byId = {for (final c in g.chores) c.id: c};
      for (final e in marks.entries.toList()) {
        final m = e.value;
        final c = byId[m.choreId];
        if (m.gameId != g.id || m.income == null || c == null || !g.isEos(c.charName)) continue;
        if (m.income != (g.bossIncomeRaw(c) * oldDefault).round()) continue;
        marks[e.key] = m.withIncome(g.bossIncome(c));
      }
      if (g.eosRate == defaultEosRate) g.setMesoPrices(defaultMainMesoPrice, defaultEosMesoPrice);
    }
  }

  /// 완료 기록 → 숙제 완료 상태·결정석 수익·결정석 목표 현재값
  void _hydrate() {
    _sortCharacters();
    _fixOldEosIncome();
    final now = _clock();
    // 이름이 같은 캐릭터가 하나라도 켜져 있으면 그 이름의 숙제는 남긴다
    final on = {for (final c in activeCharacters) c.name};
    final offNames = {for (final c in characters) if (c.isOff && !on.contains(c.name)) c.name};
    for (final g in games) {
      g.offNames
        ..clear()
        ..addAll(offNames);
      final latest = <String, DateTime>{};
      g.crystalLive.clear();
      g.crystalMonthly.clear();
      final byId = {for (final c in g.chores) c.id: c};
      for (final m in marks.values) {
        if (m.gameId != g.id) continue;
        final prev = latest[m.choreId];
        if (prev == null || m.at.isAfter(prev)) latest[m.choreId] = m.at;
        if (m.week != null && m.income != null) {
          // 월간 보스는 따로 (예전에 주간으로 기록된 검은 마법사도 그 달로 옮겨 센다)
          final chore = byId[m.choreId];
          if (m.week!.startsWith('M') || (chore != null && g.isMonthly(chore))) {
            final k = g.monthKey(m.at);
            g.crystalMonthly[k] = (g.crystalMonthly[k] ?? 0) + m.income!;
          } else {
            g.crystalLive[m.week!] = (g.crystalLive[m.week!] ?? 0) + m.income!;
          }
        }
      }
      for (final c in g.chores) {
        c.lastDone = latest[c.id];
      }
      // 넥슨에서 불러온 캐릭터의 월드가 에오스면 자동으로 에오스(메포 환산) 캐릭터로
      for (final ch in characters) {
        if (ch.world.contains('에오스') && !g.charWorlds.containsKey(ch.name) &&
            g.chores.any((c) => c.isBoss && c.charName == ch.name)) {
          g.charWorlds[ch.name] = 'eos';
        }
      }
      g.recomputeCrystals(now);
    }
  }

  /// 정해 둔 순서대로 (순서가 없는 새 캐릭터는 맨 뒤, 지금 자리 유지)
  void _sortCharacters() {
    if (characters.every((c) => c.order == null)) return;
    final at = {for (final (i, c) in characters.indexed) c.id: i};
    int key(MapleCharacter c) => c.order ?? 1 << 30;
    characters.sort((a, b) => key(a) != key(b) ? key(a).compareTo(key(b)) : at[a.id]!.compareTo(at[b.id]!));
  }

  Map<String, (String, Map<String, dynamic>)> _snapshot() => {
        for (final s in schedules) s.id: ('schedule', s.toJson()),
        for (final g in games) g.id: ('game', g.toJson()),
        for (final t in tasks) t.id: ('task', t.toJson()),
        for (final c in characters) c.id: ('maple', c.toJson()),
        for (final m in marks.values) m.id: ('mark', m.toJson()),
        for (final n in notes) n.id: ('ai', n.toJson()),
      };

  static String _encode(String kind, Map<String, dynamic>? data) =>
      jsonEncode({'kind': kind, 'data': data});

  /// 마지막 반영 이후 바뀐/삭제된 레코드를 [pending]에 기록한다.
  bool _diff() {
    final now = _clock().toUtc();
    final current = _snapshot();
    var changed = false;
    current.forEach((id, item) {
      final (kind, data) = item;
      final enc = _encode(kind, data);
      if (_known[id] == enc) return;
      _known[id] = enc;
      _stamps[id] = now;
      pending[id] = SyncRow(
          id: id, kind: kind, data: data, deleted: false, updatedAt: now);
      changed = true;
    });
    for (final id in _known.keys.toList()) {
      if (current.containsKey(id)) continue;
      final kind = (jsonDecode(_known.remove(id)!) as Map)['kind'] as String;
      _stamps[id] = now;
      pending[id] = SyncRow(
          id: id, kind: kind, data: null, deleted: true, updatedAt: now);
      changed = true;
    }
    return changed;
  }

  void _save() {
    _prefs.setString(
      _key,
      jsonEncode({
        'schedules': schedules.map((s) => s.toJson()).toList(),
        'games': games.map((g) => g.toJson()).toList(),
        'tasks': tasks.map((t) => t.toJson()).toList(),
        'characters': characters.map((c) => c.toJson()).toList(),
        'marks': marks.values.map((m) => m.toJson()).toList(),
        'notes': notes.map((n) => n.toJson()).toList(),
        'captures': captures.values.map((c) => c.toJson()).toList(),
        'asks': asks.values.map((a) => a.toJson()).toList(),
        'villageDirectory': villageDirectory.map((k, v) => MapEntry(k, v.map((r) => r.toJson()).toList())),
      }),
    );
    _prefs.setString(
      _syncKey,
      jsonEncode({
        'known': _known,
        'stamps': _stamps.map((k, v) => MapEntry(k, v.toIso8601String())),
        'pending': pending.values.map((r) => r.toJson()).toList(),
        'ownerId': ownerId,
      }),
    );
  }

  /// 변경 후 호출: 저장하고 화면 갱신.
  void commit() {
    _hydrate();
    final changed = _diff();
    _save();
    notifyListeners();
    if (changed) onLocalChange?.call();
  }

  /// 서버에서 받은 행들을 반영한다. 로컬이 더 최신이면 무시.
  void applyRemote(Iterable<SyncRow> rows) {
    var changed = false;
    for (final r in rows) {
      if (r.kind == 'inbox') {
        changed |= _applyCapture(r);
        continue;
      }
      if (r.kind == 'ask') {
        changed |= _applyAsk(r);
        continue;
      }
      // 이 버전이 모르는 종류(event 등 다른 앱이 쓰는 행)는 건드리지 않는다.
      if (!const {'schedule', 'game', 'task', 'maple', 'mark', 'ai'}.contains(r.kind)) continue;
      final local = _stamps[r.id];
      if (local != null && !r.updatedAt.isAfter(local)) continue;
      _stamps[r.id] = r.updatedAt;
      pending.remove(r.id);
      final si = schedules.indexWhere((x) => x.id == r.id);
      final gi = games.indexWhere((x) => x.id == r.id);
      final ti = tasks.indexWhere((x) => x.id == r.id);
      final ci = characters.indexWhere((x) => x.id == r.id);
      if (r.kind == 'ai') {
        notes.removeWhere((n) => n.id == r.id);
        if (r.deleted || r.data == null) {
          _known.remove(r.id);
        } else {
          final n = AiNote.fromJson(r.data!);
          notes.add(n);
          _known[r.id] = _encode(r.kind, n.toJson());
        }
        notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        changed = true;
        continue;
      }
      if (r.kind == 'mark') {
        if (r.deleted || r.data == null) {
          marks.remove(r.id);
          _known.remove(r.id);
        } else {
          final m = DoneMark.fromJson(r.data!);
          marks[m.id] = m;
          _known[r.id] = _encode(r.kind, m.toJson());
        }
        changed = true;
        continue;
      }
      if (r.deleted || r.data == null) {
        if (si >= 0) schedules.removeAt(si);
        if (gi >= 0) games.removeAt(gi);
        if (ti >= 0) tasks.removeAt(ti);
        if (ci >= 0) characters.removeAt(ci);
        _known.remove(r.id);
      } else {
        // 서버(jsonb)는 키 순서를 바꾸므로 모델로 다시 인코딩한 값을 기준으로 삼는다.
        final Map<String, dynamic> data;
        switch (r.kind) {
          case 'schedule':
            final x = Schedule.fromJson(r.data!);
            si >= 0 ? schedules[si] = x : schedules.add(x);
            data = x.toJson();
          case 'game':
            final x = Game.fromJson(r.data!);
            data = x.toJson();
            // 옛 버전이 저장한 행이면 그 버전이 모르는 값을 이어받는다 (다음 commit 때 다시 올라간다)
            if (gi >= 0) x.inheritFrom(games[gi], r.data!);
            gi >= 0 ? games[gi] = x : games.add(x);
          case 'maple':
            final x = MapleCharacter.fromJson(r.data!);
            data = x.toJson();
            if (ci >= 0) x.inheritGear(characters[ci]);
            ci >= 0 ? characters[ci] = x : characters.add(x);
          default:
            final x = Task.fromJson(r.data!);
            ti >= 0 ? tasks[ti] = x : tasks.add(x);
            data = x.toJson();
        }
        _known[r.id] = _encode(r.kind, data);
      }
      changed = true;
    }
    if (changed) {
      _hydrate();
      _save();
      notifyListeners();
    }
  }

  /// 서버의 `inbox` 행 → 최근 수집 목록 (PC 마을이 처리하면 done). 바뀌었으면 true.
  bool _applyCapture(SyncRow r) {
    final old = captures[r.id];
    if (old != null && !r.updatedAt.isAfter(old.updatedAt)) return false;
    final d = r.data;
    final text = d?['text'] is String ? d!['text'] as String : old?.text;
    if (text == null) return false; // 내용 없는 처리 표시만 온 경우 (모르는 수집)
    final at = DateTime.tryParse(d?['at'] as String? ?? '')?.toUtc() ?? old?.at ?? r.updatedAt;
    // 목록이 꽉 찼고 가장 오래된 것보다도 오래됐으면 넣지 않는다 (매 동기화마다 넣었다 빼기 방지)
    if (old == null && captures.length >= maxCaptures && !captures.values.any((c) => c.at.isBefore(at))) {
      return false;
    }
    captures[r.id] = Capture(
      id: r.id,
      text: text,
      source: d?['source'] as String? ?? old?.source ?? '',
      at: at,
      done: r.deleted,
      updatedAt: r.updatedAt,
    );
    _trimCaptures();
    return true;
  }

  /// 서버의 `ask` 행 → 묻기 목록 / 주민 목록(`ask:directory:<마을>`). 바뀌었으면 true
  bool _applyAsk(SyncRow r) {
    if (r.id.startsWith('ask:directory:')) {
      final village = r.id.substring('ask:directory:'.length);
      final list = r.deleted ? null : r.data?['residents'];
      if (list is! List) return villageDirectory.remove(village) != null;
      villageDirectory[village] = [for (final x in list) ?VillageResident.fromJson(x)];
      return true;
    }
    final old = asks[r.id];
    if (old != null && !r.updatedAt.isAfter(old.updatedAt)) return false;
    if (r.deleted || r.data == null) return asks.remove(r.id) != null;
    final a = VillageAsk.fromRow(r.id, r.data!, r.updatedAt);
    if (a == null) return false;
    if (old == null && asks.length >= maxAsks && !asks.values.any((x) => x.at.isBefore(a.at))) return false;
    asks[r.id] = a;
    _trimAsks();
    return true;
  }

  void _trimAsks() {
    if (asks.length <= maxAsks) return;
    recentAsks.skip(maxAsks).map((a) => a.id).toList().forEach(asks.remove);
  }

  /// 최근 묻기 (최근 것이 앞)
  List<VillageAsk> get recentAsks => asks.values.toList()..sort((a, b) => b.at.compareTo(a.at));

  /// 마을 주민들 (대리인 먼저, 그다음 이름 순)
  List<VillageResident> get villageResidents => [
        for (final l in villageDirectory.values) ...l,
      ]..sort((a, b) => a.leader != b.leader ? (a.leader ? -1 : 1) : a.name.compareTo(b.name));

  /// 🏘 마을 주민에게 묻기: `ask` 행을 올린다. [to]가 빈 값이면 마을 대리인(교황)이 답한다.
  /// 앱은 쓰기만 하고, 답(status·answer)은 PC 마을이 같은 행에 채운다. 비어 있으면 null
  VillageAsk? addAsk(String text, {String to = '', String toName = ''}) {
    final t = text.trim();
    if (t.isEmpty) return null;
    final now = _clock().toUtc();
    final body = t.length > 4000 ? t.substring(0, 4000) : t;
    final row = SyncRow(
      id: newId(),
      kind: 'ask',
      data: {'to': to, if (toName.isNotEmpty) 'toName': toName, 'text': body, 'source': 'planner', 'at': now.toIso8601String()},
      deleted: false,
      updatedAt: now,
    );
    pending[row.id] = row;
    final a = VillageAsk.fromRow(row.id, row.data!, now)!;
    asks[a.id] = a;
    _trimAsks();
    _save();
    notifyListeners();
    onLocalChange?.call();
    return a;
  }

  void _trimCaptures() {
    if (captures.length <= maxCaptures) return;
    final old = recentCaptures.skip(maxCaptures).map((c) => c.id).toList();
    old.forEach(captures.remove);
  }

  /// 최근 수집 (최근 것이 앞)
  List<Capture> get recentCaptures => captures.values.toList()..sort((a, b) => b.at.compareTo(a.at));

  /// 아직 서버에 못 올린 수집인지
  bool isCaptureUploading(Capture c) => pending.containsKey(c.id);

  /// 📥 수집: 떠오른 생각·공유받은 링크를 `inbox` 행으로 올린다.
  /// 처리는 PC 마을(디스코드 DM)이나 이 앱([resolveCapture])에서 한다.
  /// 비어 있으면 null.
  /// 🔔 PC 마을 알림 허브로 알림 한 건 보내기 (`event` 행). PC 마을이 휴대폰 푸시 + 디스코드 DM으로 보내고 지운다.
  /// 앱은 쓰기만 한다 (`_known`에 안 넣어서 `_diff`가 삭제로 오해하지 않음, applyRemote 는 event 를 무시).
  SyncRow? addEvent(String title, String body, {String url = '/', String source = 'planner'}) {
    final t = title.trim();
    if (t.isEmpty) return null;
    final now = _clock().toUtc();
    final row = SyncRow(
      id: newId(),
      kind: 'event',
      data: {
        'title': t.length > 120 ? t.substring(0, 120) : t,
        'body': body.length > 1000 ? body.substring(0, 1000) : body,
        'url': url,
        'source': source,
        'at': now.toIso8601String(),
      },
      deleted: false,
      updatedAt: now,
    );
    pending[row.id] = row;
    _save();
    notifyListeners();
    onLocalChange?.call();
    return row;
  }

  /// 수집 한 건을 앱에서 정리한다: [toTask]면 할 일로 옮기고, 아니면 버린다. 이미 정리됐으면 false.
  bool resolveCapture(String id, {required bool toTask}) {
    final c = captures[id];
    if (c == null || c.done) return false;
    final now = _clock().toUtc();
    // announced: 마을이 정리된 것을 다시 묻지 않게
    pending[id] = SyncRow(
      id: id,
      kind: 'inbox',
      data: {'text': c.text, 'source': c.source, 'at': c.at.toIso8601String(), 'announced': true},
      deleted: true,
      updatedAt: now,
    );
    captures[id] = Capture(id: id, text: c.text, source: c.source, at: c.at, done: true, updatedAt: now);
    if (toTask) {
      final line = c.text.split('\n').first;
      final title = line.characters.take(80).toString();
      tasks.add(Task(id: newId(), title: title, category: TaskCategory.etc, memo: title == c.text ? '' : c.text));
    }
    commit();
    if (!toTask) onLocalChange?.call(); // 할 일이 안 바뀌면 commit이 올리기를 부르지 않는다
    return true;
  }

  SyncRow? addCapture(String text, {String source = 'planner'}) {
    final t = text.trim();
    if (t.isEmpty) return null;
    final now = _clock().toUtc();
    final row = SyncRow(
      id: newId(),
      kind: 'inbox',
      data: {'text': t, 'source': source, 'at': now.toIso8601String()},
      deleted: false,
      updatedAt: now,
    );
    // _known/_stamps에는 넣지 않는다: 로컬 상태가 아니라서 _diff가 삭제로 오해하면 안 됨
    pending[row.id] = row;
    captures[row.id] = Capture(id: row.id, text: t, source: source, at: now, done: false, updatedAt: now);
    _trimCaptures();
    _save();
    notifyListeners();
    onLocalChange?.call();
    return row;
  }

  /// 서버에 올라간 행을 대기열에서 뺀다 (그 사이 또 바뀐 건 남긴다).
  void markPushed(Iterable<SyncRow> rows) {
    for (final r in rows) {
      if (pending[r.id]?.updatedAt == r.updatedAt) pending.remove(r.id);
    }
    _save();
  }

  void setOwner(String? id) {
    ownerId = id;
    _save();
  }

  /// 로그아웃/계정 변경 시 이 기기의 데이터를 모두 지운다.
  // ── 백업 ──

  /// 백업 JSON (일정·게임·할 일·캐릭터·완료 기록·AI 노트). 동기화 상태·수집함은 빼고
  Map<String, dynamic> exportData() => {
        'app': 'myplanner',
        'version': 1,
        'exportedAt': _clock().toUtc().toIso8601String(),
        'data': {
          'schedules': schedules.map((s) => s.toJson()).toList(),
          'games': games.map((g) => g.toJson()).toList(),
          'tasks': tasks.map((t) => t.toJson()).toList(),
          'characters': characters.map((c) => c.toJson()).toList(),
          'marks': marks.values.map((m) => m.toJson()).toList(),
          'notes': notes.map((n) => n.toJson()).toList(),
        },
      };

  /// 백업 되돌리기. [replace]면 백업에 없는 항목은 지운다(모든 기기에서). 아니면 백업 항목만 덮어쓰고 나머지는 둔다.
  /// 바뀐 항목은 평소처럼 동기화로 올라간다. 반환: (덮어쓴/추가한 수, 지운 수)
  (int, int) importData(Map<String, dynamic> backup, {bool replace = false}) {
    if (backup['app'] != 'myplanner' || backup['data'] is! Map) {
      throw const FormatException('마이플래너 백업 파일이 아니에요');
    }
    final d = (backup['data'] as Map).cast<String, dynamic>();
    List<T> read<T>(String k, T Function(Map<String, dynamic>) f) =>
        [for (final e in (d[k] as List? ?? [])) if (e is Map) f(e.cast<String, dynamic>())];
    final s = read('schedules', Schedule.fromJson);
    final g = read('games', Game.fromJson);
    final t = read('tasks', Task.fromJson);
    final c = read('characters', MapleCharacter.fromJson);
    final m = read('marks', DoneMark.fromJson);
    final n = read('notes', AiNote.fromJson);
    var removed = 0;
    void put<T>(List<T> into, List<T> from, String Function(T) id) {
      if (replace) {
        removed += into.where((x) => !from.any((y) => id(y) == id(x))).length;
        into
          ..clear()
          ..addAll(from);
        return;
      }
      for (final x in from) {
        final i = into.indexWhere((y) => id(y) == id(x));
        i < 0 ? into.add(x) : into[i] = x;
      }
    }

    put<Schedule>(schedules, s, (x) => x.id);
    put<Game>(games, g, (x) => x.id);
    put<Task>(tasks, t, (x) => x.id);
    put<MapleCharacter>(characters, c, (x) => x.id);
    put<AiNote>(notes, n, (x) => x.id);
    if (replace) {
      removed += marks.keys.where((k) => !m.any((x) => x.id == k)).length;
      marks.clear();
    }
    for (final x in m) {
      marks[x.id] = x;
    }
    commit();
    return (s.length + g.length + t.length + c.length + m.length + n.length, removed);
  }

  void clearAll() {
    _setFocus(null);
    schedules.clear();
    games.clear();
    tasks.clear();
    characters.clear();
    marks.clear();
    notes.clear();
    captures.clear();
    asks.clear();
    villageDirectory.clear();
    _known.clear();
    _stamps.clear();
    pending.clear();
    ownerId = null;
    _save();
    notifyListeners();
  }

  Game? gameById(String? id) {
    for (final g in games) {
      if (g.id == id) return g;
    }
    return null;
  }

  /// 비활성화한 캐릭터의 보스 파티 일정인지
  bool isOffParty(Schedule s) =>
      s.id.startsWith('party-') &&
      games.any((g) => g.offNames.isNotEmpty && g.chores.any((c) => s.id == 'party-${c.id}' && g.offNames.contains(c.charName)));

  /// [day]의 일정 (반복 일정은 그날 회차로 펼침)
  List<Schedule> schedulesOn(DateTime day) =>
      [for (final s in schedules) if (s.occursOn(day) && !isOffParty(s)) s.occurrence(day)]
        ..sort((a, b) => a.start.compareTo(b.start));

  /// 앞으로 [days]일 동안의 일정 (반복 펼침, 시간순)
  List<Schedule> schedulesBetween(DateTime from, int days) => [
        for (var i = 0; i < days; i++) ...schedulesOn(DateTime(from.year, from.month, from.day + i)),
      ];

  // ---------------------------------------------------------------- 되돌리기

  /// [action]을 실행하고, 그 때문에 바뀐 레코드(일정·할 일·게임·캐릭터·숙제 기록)만 원래대로 돌리는 함수를 돌려준다.
  /// 그 사이 다른 기기에서 바뀐 다른 레코드는 건드리지 않는다.
  void Function() undoable(void Function() action) {
    final before = _undoSnapshot();
    action();
    final after = _undoSnapshot();
    final touched = {
      for (final k in {...before.keys, ...after.keys})
        if (before[k]?.$1 != after[k]?.$1) k,
    };
    return () {
      if (touched.isEmpty) return;
      for (final k in touched) {
        final id = k.substring(2);
        final old = before[k];
        final j = old == null ? null : jsonDecode(old.$1) as Map<String, dynamic>;
        switch (k[0]) {
          case 's':
            _undoPut(schedules, (e) => e.id == id, j == null ? null : Schedule.fromJson(j), old?.$2);
          case 't':
            _undoPut(tasks, (e) => e.id == id, j == null ? null : Task.fromJson(j), old?.$2);
          case 'g':
            _undoPut(games, (e) => e.id == id, j == null ? null : Game.fromJson(j), old?.$2);
          case 'c':
            _undoPut(characters, (e) => e.id == id, j == null ? null : MapleCharacter.fromJson(j), old?.$2);
          case 'm':
            j == null ? marks.remove(id) : marks[id] = DoneMark.fromJson(j);
        }
      }
      commit();
    };
  }

  Map<String, (String, int)> _undoSnapshot() => {
        for (final (i, x) in schedules.indexed) 's:${x.id}': (jsonEncode(x.toJson()), i),
        for (final (i, x) in tasks.indexed) 't:${x.id}': (jsonEncode(x.toJson()), i),
        for (final (i, x) in games.indexed) 'g:${x.id}': (jsonEncode(x.toJson()), i),
        for (final (i, x) in characters.indexed) 'c:${x.id}': (jsonEncode(x.toJson()), i),
        for (final x in marks.values) 'm:${x.id}': (jsonEncode(x.toJson()), 0),
      };

  static void _undoPut<T>(List<T> list, bool Function(T) same, T? value, int? at) {
    final i = list.indexWhere(same);
    if (value == null) {
      if (i >= 0) list.removeAt(i);
    } else if (i >= 0) {
      list[i] = value;
    } else {
      list.insert((at ?? list.length).clamp(0, list.length), value);
    }
  }

  void upsertSchedule(Schedule s) {
    final i = schedules.indexWhere((e) => e.id == s.id);
    i < 0 ? schedules.add(s) : schedules[i] = s;
    commit();
  }

  /// 일정 완료 표시 (반복이면 그날 회차만)
  void setScheduleDone(Schedule s, bool v) {
    s.setDone(v);
    commit();
  }

  /// 할 일 완료 (반복이면 마감이 다음 회차로)
  void setTaskDone(Task t, bool v) {
    t.complete(v, today: _clock());
    commit();
  }

  void deleteSchedule(Schedule s) {
    schedules.removeWhere((e) => e.id == s.id);
    commit();
  }

  void upsertGame(Game g) {
    final i = games.indexWhere((e) => e.id == g.id);
    i < 0 ? games.add(g) : games[i] = g;
    commit();
  }

  void deleteGame(Game g) {
    games.removeWhere((e) => e.id == g.id);
    for (final s in schedules) {
      if (s.gameId == g.id) s.gameId = null;
    }
    commit();
  }

  List<Task> tasksIn(TaskCategory c) =>
      tasks.where((t) => t.category == c).toList();

  void upsertTask(Task t) {
    final i = tasks.indexWhere((e) => e.id == t.id);
    i < 0 ? tasks.add(t) : tasks[i] = t;
    commit();
  }

  void deleteTask(Task t) {
    tasks.removeWhere((e) => e.id == t.id);
    commit();
  }

  /// 비활성화하지 않은 캐릭터
  List<MapleCharacter> get activeCharacters => [for (final c in characters) if (!c.isOff) c];

  /// 캐릭터를 잠시 끄거나 다시 켠다. 숙제·보스·기록은 지우지 않고 통계·숙제·알림에서만 뺀다
  void setCharacterOff(String id, bool v) {
    characterById(id)?.off = v;
    commit();
  }

  MapleCharacter? characterById(String? id) {
    for (final c in characters) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// 캐릭터를 추가/갱신하고, 연결된 목표의 현재값을 맞춘다.
  void upsertCharacter(MapleCharacter c) {
    final i = characters.indexWhere((e) => e.id == c.id);
    if (i >= 0) _renameCharacter(characters[i].name, c.name, c.id);
    i < 0 ? characters.add(c) : characters[i] = c;
    for (final g in games) {
      for (final goal in g.goals) {
        if (goal.autoCharId != c.id) continue;
        if (goal.autoMetric == 'combat' && c.combatPower != null) {
          goal.current = c.combatPower!.toDouble();
        } else if (goal.autoMetric == 'level') {
          goal.current = double.parse(c.levelProgress.toStringAsFixed(2));
        }
      }
    }
    commit();
  }

  /// 닉네임이 바뀌면 그 이름으로 묶인 숙제·보스도 따라간다 (같은 이름이 또 있으면 그대로)
  void _renameCharacter(String from, String to, String id) {
    if (from == to || to.isEmpty || characters.any((x) => x.id != id && x.name == from)) return;
    for (final g in games) {
      for (final c in g.chores) {
        if (c.charName == from) c.charName = to;
      }
      final w = g.charWorlds.remove(from);
      if (w != null) g.charWorlds[to] = w;
    }
  }

  /// 캐릭터 순서 바꾸기: [from]번째를 [to]번째 자리로
  void moveCharacter(int from, int to) {
    if (from == to || from < 0 || from >= characters.length) return;
    final c = characters.removeAt(from);
    characters.insert(to.clamp(0, characters.length), c);
    for (final (i, x) in characters.indexed) {
      x.order = i;
    }
    commit();
  }

  /// 캐릭터를 지운다. 그 캐릭터의 숙제·보스·파티 일정도 같이 (같은 이름의 캐릭터가 남아 있으면 그대로 둔다)
  void deleteCharacter(MapleCharacter c) {
    characters.removeWhere((e) => e.id == c.id);
    final shared = characters.any((e) => e.name == c.name);
    for (final g in games) {
      final gone = {
        for (final x in g.chores)
          if (x.id == 'sym-${c.id}' || x.id.startsWith('sym-${c.id}-') || (!shared && x.charName == c.name)) x.id,
      };
      _removeChores(g, gone);
      g.wishes.removeWhere((id, w) {
        if (w['char'] != c.id) return false;
        g.goals.removeWhere((x) => x.id == 'wish-$id');
        return true;
      });
      for (final goal in g.goals) {
        if (goal.autoCharId == c.id) goal.autoCharId = null;
      }
    }
    commit();
  }

  /// 숙제와 거기 딸린 파티 일정을 같이 지운다
  void _removeChores(Game g, Set<String> ids) {
    g.chores.removeWhere((x) => ids.contains(x.id));
    schedules.removeWhere((s) => s.id.startsWith('party-') && ids.contains(s.id.substring(6)));
  }

  /// 메이플 탭 캐릭터 목록에 없는 이름으로 남은 보스 (예전에 지운 캐릭터, 바뀌기 전 닉네임). 등록한 캐릭터가 없으면 빈 목록
  List<Chore> lostBosses(Game g) {
    if (characters.isEmpty) return [];
    final names = {for (final c in characters) c.name};
    return g.chores.where((c) => c.isBoss && !names.contains(c.charName)).toList();
  }

  void deleteBosses(Game g, Iterable<Chore> list) {
    _removeChores(g, {for (final c in list) if (c.isBoss) c.id});
    commit();
  }

  /// AI 결과 저장 (같은 id면 바꾸고, 최근 것이 앞). 오래된 대화·코치 답변은 50개까지만.
  void saveNote(AiNote n) {
    notes.removeWhere((x) => x.id == n.id);
    notes.insert(0, n);
    final old = notes.where((x) => x.type == 'chat' || x.type == 'coach').skip(50).toList();
    notes.removeWhere(old.contains);
    commit();
  }

  void deleteNote(AiNote n) {
    notes.removeWhere((x) => x.id == n.id);
    commit();
  }

  /// 숙제 체크/해제: 게임 레코드는 그대로 두고 완료 기록만 바꾼다
  void toggleChore(Game g, Chore c) {
    final now = _clock();
    if (g.isChoreDone(c, now)) {
      final start = g.periodStartOf(c, now);
      marks.removeWhere((_, m) => m.choreId == c.id && !m.at.isBefore(start));
    } else {
      _mark(g, c, now);
    }
    commit();
  }

  void _mark(Game g, Chore c, DateTime now) {
    final week = g.markKey(c, now);
    final id = DoneMark.idFor(c, week);
    marks[id] = DoneMark(
      id: id,
      gameId: g.id,
      choreId: c.id,
      at: now,
      week: c.isBoss ? week : null,
      income: c.isBoss ? g.bossIncome(c) : null,
      who: c.isBoss ? c.charName : null,
      boss: c.isBoss ? g.bossById(c.bossId)?.name : null,
      power: c.isBoss ? characters.where((x) => x.name == c.charName).firstOrNull?.combatPower : null,
    );
  }

  /// 아직 안 끝낸 숙제만 끝냄으로 (게임 스케줄러 자동 체크). 체크한 개수
  int markDone(Game g, Iterable<Chore> list) {
    final now = _clock();
    final open = list.where((c) => !g.isChoreDone(c, now)).toList();
    for (final c in open) {
      _mark(g, c, now);
    }
    if (open.isNotEmpty) commit();
    return open.length;
  }

  /// 에오스 환산 비율이 [from] → [to]로 바뀌면, 에오스 캐릭터 보스의 완료 기록 수익을 새 비율로 다시 환산 (지난 주 포함).
  /// commit은 부르는 쪽에서.
  void rescaleEosIncome(Game g, double from, double to) {
    if (from <= 0 || from == to) return;
    final byId = {for (final c in g.chores) c.id: c};
    for (final e in marks.entries.toList()) {
      final m = e.value;
      final c = byId[m.choreId];
      if (m.gameId != g.id || m.income == null || c == null || !g.isEos(c.charName)) continue;
      marks[e.key] = m.withIncome((m.income! * to / from).round());
    }
  }

  /// '메이플'이 들어간 게임 (없으면 null)
  Game? findMapleGame() {
    for (final g in games) {
      if (g.name.contains('메이플')) return g;
    }
    return null;
  }

  /// '메이플'이 들어간 게임 (없으면 만들어서 추가)
  static const mapleGameId = 'maple-game';

  Game mapleGame() {
    for (final g in games) {
      if (g.name.contains('메이플')) return g;
    }
    // 모든 기기가 같은 id로 만들어야 동기화 전에 PC·폰이 각자 만들어도 하나로 합쳐진다 (예전엔 기기마다 따로 생겨 중복됐음)
    final g = Game(
      id: mapleGameId,
      name: '메이플스토리',
      colorValue: 0xFFF39B1E,
      resetHour: 0,
      weeklyResetWeekday: DateTime.thursday,
    );
    games.add(g);
    return g;
  }

  /// 결정석을 쓰는 게임 (보스 가격표나 보스 숙제가 있는 게임)
  Game? crystalGame() {
    for (final g in games) {
      if (g.bosses.isNotEmpty || g.chores.any((c) => c.isBoss)) return g;
    }
    return null;
  }
}
