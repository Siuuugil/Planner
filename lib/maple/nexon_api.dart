import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:http/http.dart' as http;

class NexonApiException implements Exception {
  NexonApiException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// 중계 서버로 보내는 함수: (경로, 쿼리, API 키) → (상태 코드, 본문)
typedef NexonProxy = Future<(int, String)> Function(String path, Map<String, String> query, String key);

/// 넥슨 Open API (메이플스토리) 최소 클라이언트.
/// https://openapi.nexon.com — 헤더 `x-nxopen-api-key`
class NexonApi {
  NexonApi(this.apiKey, {http.Client? client, this.proxy, this.onCall}) : _client = client ?? http.Client();

  static const _base = 'https://open.api.nexon.com/maplestory/v1';
  final String apiKey;
  final http.Client _client;

  /// 있으면 넥슨 대신 중계 서버로 보낸다 (웹)
  final NexonProxy? proxy;

  /// 부를 때마다 (하루 호출 수 세기)
  final void Function()? onCall;

  Future<Map<String, dynamic>> _get(String path, Map<String, String> query) async {
    final int status;
    final String body;
    onCall?.call();
    try {
      if (proxy != null) {
        (status, body) = await proxy!('/maplestory/v1$path', query, apiKey);
      } else {
        final uri = Uri.parse('$_base$path').replace(queryParameters: query);
        final res = await _client.get(uri, headers: {'x-nxopen-api-key': apiKey});
        status = res.statusCode;
        body = utf8.decode(res.bodyBytes);
      }
    } catch (e) {
      throw NexonApiException('넥슨 API에 연결하지 못했어요. 인터넷 연결을 확인해 주세요.'
          '${kIsWeb && proxy == null ? ' (웹은 로그인해야 넥슨 API를 쓸 수 있어요)' : ''}');
    }
    if (status == 200) return jsonDecode(body) as Map<String, dynamic>;

    String? code;
    String? msg;
    try {
      final err = (jsonDecode(body) as Map<String, dynamic>)['error'] as Map<String, dynamic>;
      code = err['name'] as String?;
      msg = err['message'] as String?;
    } catch (_) {}
    throw NexonApiException(_friendly(code, status) ?? msg ?? '오류 ($status)', code: code);
  }

  static String? _friendly(String? code, int status) => switch (code) {
        'OPENAPI00001' => '넥슨 API 서버 오류예요. 잠시 후 다시 시도해 주세요.',
        'OPENAPI00002' => 'API 키 권한이 없어요. 메이플스토리 API가 허용된 키인지 확인해 주세요.',
        'OPENAPI00003' => '잘못된 캐릭터 정보예요.',
        'OPENAPI00004' => '캐릭터를 찾을 수 없어요. 닉네임을 확인해 주세요.',
        'OPENAPI00005' => 'API 키가 올바르지 않아요. 설정에서 키를 확인해 주세요.',
        'OPENAPI00006' => '사용할 수 없는 API예요.',
        'OPENAPI00007' => 'API 호출 한도를 넘었어요. 잠시 후 다시 시도해 주세요.',
        'OPENAPI00009' => '아직 준비되지 않은 데이터예요. 잠시 후 다시 시도해 주세요.',
        'OPENAPI00010' => '넥슨 API 점검 중이에요.',
        'OPENAPI00011' => '넥슨 API 점검 중이에요.',
        _ => status == 429 ? 'API 호출 한도를 넘었어요.' : null,
      };

  static Map<String, String> _date(String? date) => date == null ? {} : {'date': date};

  Future<String> ocid(String characterName) async =>
      (await _get('/id', {'character_name': characterName}))['ocid'] as String;

  Future<Map<String, dynamic>> basic(String ocid, {String? date}) =>
      _get('/character/basic', {'ocid': ocid, ..._date(date)});

  Future<Map<String, dynamic>> stat(String ocid, {String? date}) =>
      _get('/character/stat', {'ocid': ocid, ..._date(date)});

  Future<Map<String, dynamic>> itemEquipment(String ocid) =>
      _get('/character/item-equipment', {'ocid': ocid});

  /// 세트 효과 {set_effect: [{set_name, total_set_count, set_option_full: [{set_count, set_option}]}]}
  Future<Map<String, dynamic>> setEffect(String ocid) => _get('/character/set-effect', {'ocid': ocid});

  /// 장착 심볼 {symbol: [{symbol_name, symbol_level, symbol_growth_count, symbol_require_growth_count, ...}]}
  Future<Map<String, dynamic>> symbolEquipment(String ocid) =>
      _get('/character/symbol-equipment', {'ocid': ocid});

  Future<Map<String, dynamic>> union(String ocid) => _get('/user/union', {'ocid': ocid});

  Future<Map<String, dynamic>> hexaMatrix(String ocid) => _get('/character/hexamatrix', {'ocid': ocid});

  Future<Map<String, dynamic>> dojang(String ocid) => _get('/character/dojang', {'ocid': ocid});

  /// 이 API 키를 만든 넥슨 계정의 캐릭터 목록 {account_list: [{character_list: [{ocid, character_name, ...}]}]}
  Future<Map<String, dynamic>> characterList() => _get('/character/list', {});

  /// 게임 속 메이플 스케줄러 (내 계정 캐릭터만). 오늘은 date 를 빼야 받는다 (오늘 날짜를 넣으면 400)
  Future<Map<String, dynamic>> scheduler(String ocid, {String? date}) =>
      _get('/scheduler/character-state', {'ocid': ocid, ..._date(date)});

  /// 진행 중인 이벤트 공지 {event_notice: [{title, url, notice_id, date_event_start, date_event_end}]}
  Future<Map<String, dynamic>> noticeEvents() => _get('/notice-event', {});

  // ── 내 강화 기록 (이 키의 계정만, 하루씩, 최근 2년) ──

  Future<Map<String, dynamic>> _history(String kind, String date, String? cursor) =>
      _get('/history/$kind', {'count': '1000', if (cursor == null) 'date': date else 'cursor': cursor});

  /// {starforce_history: [...], next_cursor}
  Future<Map<String, dynamic>> starforceHistory(String date, {String? cursor}) => _history('starforce', date, cursor);

  /// {potential_history: [...], next_cursor}
  Future<Map<String, dynamic>> potentialHistory(String date, {String? cursor}) => _history('potential', date, cursor);

  /// {cube_history: [...], next_cursor}
  Future<Map<String, dynamic>> cubeHistory(String date, {String? cursor}) => _history('cube', date, cursor);

  // ── 연무장 (게임에서 리플레이를 등록한 캐릭터만) ──

  /// {replay_list: [{replay_id, register_date}]}
  Future<Map<String, dynamic>> replayIds(String ocid) => _get('/battle-practice/replay-id', {'ocid': ocid});

  /// {total_damage, total_play_time(ms)}
  Future<Map<String, dynamic>> replayResult(String replayId) => _get('/battle-practice/result', {'replay_id': replayId});

  /// 종합 랭킹 한 쪽(200명, 레벨 높은 순). [job]은 '마법사-비숍' 꼴
  Future<Map<String, dynamic>> ranking(String date, {required String job, int page = 1}) =>
      _get('/ranking/overall', {'date': date, 'class': job, 'page': '$page'});

  /// final_stat 목록에서 '전투력'
  static int? combatPower(Map<String, dynamic> stat) {
    for (final s in (stat['final_stat'] as List? ?? [])) {
      final m = s as Map<String, dynamic>;
      if (m['stat_name'] == '전투력') {
        return int.tryParse('${m['stat_value']}'.split('.').first);
      }
    }
    return null;
  }

  static double expRate(Map<String, dynamic> basic) =>
      double.tryParse('${basic['character_exp_rate']}') ?? 0;
}
