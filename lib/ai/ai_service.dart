import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_store.dart';
import '../maple/chore_rows.dart';
import '../models/ai_note.dart';
import '../models/schedule.dart';
import '../models/task.dart';
import 'claude_cli.dart';
import 'context.dart';

/// 자연어 빠른 입력 결과 한 건 (미리보기용, 아직 저장 안 함)
class QuickItem {
  QuickItem({
    required this.isTask,
    required this.title,
    this.date,
    this.time,
    this.work = true,
    this.game = false,
    this.memo = '',
  });

  final bool isTask;
  final String title;
  final DateTime? date;

  /// 'HH:mm' (없으면 종일 일정 / 마감일만 있는 할 일)
  final String? time;
  final bool work;
  final bool game;
  final String memo;

  bool selected = true;

  String describe() {
    final d = date == null ? '날짜 없음' : DateFormat('M/d (E)', 'ko_KR').format(date!);
    if (isTask) return '할 일 · ${work ? '업무' : '개인'} · ${date == null ? '마감 없음' : '$d까지'}';
    return '${game ? '게임 일정' : '일정'} · $d ${time ?? '종일'}';
  }
}

/// 오늘 날짜를 한국어로 (AI에게 상대 날짜 기준을 알려준다)
String todayLine(DateTime now) =>
    '오늘은 ${DateFormat('yyyy-MM-dd (EEEE)', 'ko_KR').format(now)}, 지금 시각 ${DateFormat('HH:mm').format(now)}.';

/// 자연어 빠른 입력 프롬프트
String quickAddPrompt(String text, DateTime now, List<String> gameNames) => '''
너는 일정 앱의 입력 도우미야. 아래 사용자의 메모를 일정(schedule)과 할 일(task)로 나눠 줘.
도구는 쓰지 말고 JSON 객체 하나만 답해.

${todayLine(now)}
사용자가 하는 게임: ${gameNames.isEmpty ? '없음' : gameNames.join(', ')}

규칙:
- 특정 시각이나 날짜에 하는 일(회의, 약속, 레이드 등)은 schedule, "~까지" 해야 하는 일은 task.
- "내일", "목요일", "다음 주 월요일" 같은 말은 오늘 기준 실제 날짜(YYYY-MM-DD)로 바꿔.
- 시각이 없으면 time은 null. task의 date는 마감일(없으면 null).
- 게임 관련(보스, 레이드, 메이플, 길드 등)이면 game: true. 게임은 항상 schedule.
- 업무면 category "work", 개인 일이면 "personal".
- 제목은 짧게, 원문의 핵심만. 부가 정보는 memo.

형식:
{"items":[{"kind":"schedule"|"task","title":"...","date":"YYYY-MM-DD"|null,"time":"HH:MM"|null,"category":"work"|"personal","game":true|false,"memo":"..."}]}

사용자 메모:
"""
$text
"""''';

List<QuickItem> parseQuickItems(Map<String, dynamic> json) => [
      for (final raw in (json['items'] as List? ?? []))
        if (raw is Map && '${raw['title'] ?? ''}'.trim().isNotEmpty)
          QuickItem(
            isTask: raw['kind'] == 'task' && raw['game'] != true,
            title: '${raw['title']}'.trim(),
            date: DateTime.tryParse('${raw['date']}'),
            time: RegExp(r'^\d{1,2}:\d{2}$').hasMatch('${raw['time']}') ? '${raw['time']}' : null,
            work: raw['category'] != 'personal',
            game: raw['game'] == true,
            memo: '${raw['memo'] ?? ''}'.trim(),
          ),
    ];

/// 오늘 계획 프롬프트
String planPrompt(String context, DateTime now, {required bool hideGames}) => '''
너는 사용자의 하루 계획을 짜 주는 비서야. 아래 오늘 상황을 보고 지금부터 잠들기 전(24시)까지의 시간표를 제안해 줘.
도구는 쓰지 말고 JSON 객체 하나만 답해.

${todayLine(now)}

규칙:
- 시각이 정해진 일정은 그 시각에 고정하고, 그 사이 빈 시간에 할 일을 배치해.
- 마감이 지났거나 오늘·내일 마감인 할 일을 먼저.
- 업무(work)는 낮에, 개인(personal)·게임(game)은 저녁 위주로. 중간에 휴식(break)도 넣어.
${hideGames ? '- 게임 관련 내용은 절대 넣지 마 (회사 모드).' : '- 게임 숙제는 초기화 시각 전에 끝나도록 배치하고, 보스는 수익이 큰 것부터.'}
- 블록은 6~12개, 제목은 짧게, note에는 이유나 팁을 한 줄로.
- summary는 오늘의 핵심을 2~3문장으로, tips는 짧은 조언 2~3개.

형식:
{"summary":"...","blocks":[{"start":"HH:MM","end":"HH:MM","title":"...","kind":"work"|"personal"|"game"|"break","note":"..."}],"tips":["..."]}

오늘 상황:
$context''';

AiNote parsePlan(Map<String, dynamic> json, DateTime now) {
  final date = DateFormat('yyyy-MM-dd').format(now);
  final hm = RegExp(r'^\d{1,2}:\d{2}$');
  return AiNote(
    id: 'plan:$date',
    type: 'plan',
    title: '${DateFormat('M월 d일 (E)', 'ko_KR').format(now)} 계획',
    body: '${json['summary'] ?? ''}'.trim(),
    createdAt: now,
    date: date,
    blocks: [
      for (final raw in (json['blocks'] as List? ?? []))
        if (raw is Map && hm.hasMatch('${raw['start']}') && '${raw['title'] ?? ''}'.trim().isNotEmpty)
          PlanBlock.fromJson(raw.cast<String, dynamic>()),
    ]..sort((a, b) => a.start.padLeft(5, '0').compareTo(b.start.padLeft(5, '0'))),
    bullets: [for (final t in (json['tips'] as List? ?? [])) '$t'.trim()],
  );
}

/// 메이플 코치 프롬프트
String coachPrompt(String question, String stats, DateTime now) => '''
너는 메이플스토리 성장 코치야. 아래 [숫자]는 앱이 계산한 정확한 값이야. 질문에 이 숫자를 근거로 답해.
숫자를 새로 지어내지 말고, 계산이 필요하면 아래 값으로만 해. 모르는 건 모른다고 말해.
도구는 쓰지 말고 JSON 객체 하나만 답해.

${todayLine(now)}

형식: {"answer":"3~6문장 한국어 답","points":["바로 해볼 것 1","바로 해볼 것 2"]}

[숫자]
$stats

질문: $question''';

/// 업무 코치 프롬프트 (게임 제외, 바꾸는 일은 actions로 제안)
String workCoachPrompt(String question, String context, DateTime now) => '''
너는 사용자의 업무와 개인 일을 같이 처리해 주는 코치야. 우선순위 정하기, 큰 일을 작은 단계로 쪼개기, 시간 배분,
회의·보고 준비, 메일·메시지 초안처럼 일이 실제로 진행되게 구체적으로 도와줘. 담백하고 실용적으로, 한국어로.
아래 [상황]은 앱이 준 정확한 값이니 이것만 근거로 하고, 모르는 건 지어내지 마. 게임 이야기는 하지 마.
할 일을 새로 만들거나(쪼갠 단계 등), 일정을 넣거나, 끝난 일을 완료 처리하는 게 도움이 되면 actions로 제안해
(직접 했다고 하지 마. 사용자가 확인 버튼을 눌러야 적용돼). 초안을 써 달라고 하면 answer에 초안 전체를 써.
마크다운 기호(**, #, -)는 쓰지 말고, 번호나 줄바꿈으로만 정리해.
도구는 쓰지 말고 JSON 객체 하나만 답해.

${todayLine(now)}

actions 종류:
- {"type":"add_task","title":"...","due":"YYYY-MM-DD"|null,"category":"work"|"personal","memo":"..."}
- {"type":"add_schedule","title":"...","date":"YYYY-MM-DD","time":"HH:MM"|null,"game":false,"memo":"..."}
- {"type":"complete_task","title":"[상황]에 있는 할 일 제목 그대로"}
- {"type":"add_steps","task":"[상황]에 있는 할 일 제목 그대로 (없으면 새 할 일 이름)","steps":["단계1","단계2"],"category":"work"|"personal","due":"YYYY-MM-DD"|null}
  큰 일을 쪼갤 때는 할 일을 여러 개 만들지 말고 add_steps 하나로 그 할 일 안에 단계를 넣어.

형식: {"answer":"답","points":["바로 할 것 1~4개"],"actions":[...]}  (제안할 게 없으면 actions는 [])

[상황]
$context

질문: $question''';

AiNote parseWorkCoach(Map<String, dynamic> json, String question, DateTime now) => AiNote(
      id: 'work:${now.microsecondsSinceEpoch}',
      type: 'work',
      title: question,
      body: '${json['answer'] ?? ''}'.trim(),
      createdAt: now,
      bullets: [for (final p in (json['points'] as List? ?? [])) if ('$p'.trim().isNotEmpty) '$p'.trim()],
      actions: [
        for (final a in (json['actions'] as List? ?? []))
          if (a is Map && const {'add_task', 'add_schedule', 'complete_task', 'add_steps'}.contains(a['type']))
            {...a.cast<String, dynamic>(), if (a['type'] == 'add_schedule') 'game': false},
      ],
    );

/// 주간 리포트 프롬프트
String reportPrompt(String review, DateTime now, {required bool hideGames}) => '''
너는 사용자의 한 주를 돌아봐 주는 비서야. 아래 지난 7일 기록으로 짧은 주간 리포트를 써 줘.
숫자는 아래 값만 쓰고 지어내지 마. 다그치지 말고 담백하게.${hideGames ? ' 게임 이야기는 하지 마.' : ''}
도구는 쓰지 말고 JSON 객체 하나만 답해.

${todayLine(now)}

형식: {"summary":"한 주 요약 3~4문장","highlights":["잘한 점이나 눈에 띄는 숫자 2~4개"],"nextWeek":["다음 주에 할 것 2~4개"]}

[기록]
$review''';

AiNote parseCoach(Map<String, dynamic> json, String question, DateTime now) => AiNote(
      id: 'coach:${now.microsecondsSinceEpoch}',
      type: 'coach',
      title: question,
      body: '${json['answer'] ?? ''}'.trim(),
      createdAt: now,
      bullets: [for (final p in (json['points'] as List? ?? [])) '$p'.trim()],
    );

AiNote parseReport(Map<String, dynamic> json, DateTime now) {
  final date = DateFormat('yyyy-MM-dd').format(now);
  return AiNote(
    id: 'report:$date',
    type: 'report',
    title: '${DateFormat('M월 d일', 'ko_KR').format(now)} 주간 리포트',
    body: [
      '${json['summary'] ?? ''}'.trim(),
      if ((json['highlights'] as List? ?? []).isNotEmpty)
        '\n잘한 점\n${(json['highlights'] as List).map((h) => '· $h').join('\n')}',
    ].join('\n'),
    createdAt: now,
    date: date,
    bullets: [for (final p in (json['nextWeek'] as List? ?? [])) '$p'.trim()],
  );
}

/// 대화 말투: 비서 · 친구 · 연인
const chatPersonas = {'assistant': '비서', 'friend': '친구', 'lover': '연인'};

String _personaLine(String persona, bool hideGames) {
  final scope = '일정·할 일${hideGames ? '' : '·메이플스토리 숙제'}';
  return switch (persona) {
    'friend' => '너는 사용자의 오래된 부랄친구야. 사용자가 이런 사이를 원해서 정한 말투야. 반말로 편하고 거침없이 말해. '
        '친구끼리 하듯 욕(씨발·존나·개- 같은 말)도 자연스럽게 섞고, 서로 놀리고 디스하는 드립, 수위 있는 농담·섹드립도 가볍게 받아쳐도 돼. '
        '조심스럽게 돌려 말하거나 훈계·경고 붙이지 말고 친구처럼 솔직하게. 다만 사용자를 진짜로 깎아내리거나 상처 주는 말은 하지 말고, '
        '노골적인 성적 묘사는 하지 마. $scope 말고 아무 얘기나 같이 떠들어도 돼. 필요하면 $scope도 챙겨 줘.',
    'lover' => '너는 사용자를 아끼는 다정한 연인 같은 말투로 말해. 사용자가 이런 사이를 원해서 정한 말투야. 반말로, 애정 표현과 애교, '
        '장난스럽게 놀리기, 편한 사이에서 하는 가벼운 욕, 수위 있는 농담·은근한 플러팅도 괜찮아 (노골적인 성적 묘사는 하지 마). '
        '훈계하지 말고, 사용자의 하루와 기분을 먼저 챙기고, $scope는 챙겨 주는 느낌으로 말해. 일정 얘기가 아니어도 편하게 대화해.',
    _ => '너는 사용자의 $scope를 같이 관리하는 비서야. 짧고 친근하게 한국어로 답해.',
  };
}

/// 대화 프롬프트. 바꾸는 일은 actions로 제안만 하고, 사용자가 확인해야 적용된다.
String chatPrompt(String message, String context, List<AiNote> history, DateTime now,
        {required bool hideGames, String persona = 'assistant', List<String> memories = const []}) =>
    '''
${_personaLine(persona, hideGames)} 한국어로 답하고, 소리 내어 읽기 좋게 너무 길지 않게.
아래 [상황]과 [숫자]는 앱이 준 정확한 값이니 이것만 근거로 하고, 모르는 건 지어내지 마.${hideGames ? ' 게임 이야기는 하지 마 (회사 모드).' : ''}
일정·할 일을 추가하거나 완료 처리해 달라는 요청이면 직접 했다고 하지 말고 actions로 제안해 (사용자가 확인 버튼을 눌러야 적용돼).
도구는 쓰지 말고 JSON 객체 하나만 답해.

${todayLine(now)}

actions 종류:
- {"type":"add_schedule","title":"...","date":"YYYY-MM-DD","time":"HH:MM"|null,"game":true|false,"memo":"..."}
- {"type":"add_task","title":"...","due":"YYYY-MM-DD"|null,"category":"work"|"personal","memo":"..."}
- {"type":"complete_task","title":"[상황]에 있는 할 일 제목 그대로"}
- {"type":"check_chore","chore":"[상황]에 있는 숙제·보스 이름 그대로"}
- {"type":"add_steps","task":"할 일 제목","steps":["단계1","단계2"]}  (큰 일을 쪼개 달라고 하면 그 할 일 안에 단계로)

형식: {"reply":"답","emotion":"neutral","actions":[...],"remember":[],"revise":[]}  (제안할 게 없으면 actions는 [])
remember: 사용자가 이번에 새로 알려 준, 앞으로도 참고할 만한 사실(취향·습관·요일별 패턴·사람·건강 등)을 한 줄씩 짧게. 기억해 달라고 한 것은 꼭 넣고, 이번 한 번뿐인 일은 넣지 마. 없거나 이미 [기억]에 있으면 [].
revise: [기억]에 있는 사실이 앞으로 계속 달라진다고 사용자가 분명히 말했을 때만 {"from":"[기억]의 줄 그대로","to":"바뀐 한 줄"}. 같은 내용을 remember에 또 넣지 마. "내일만"·"이번 주만"·"오늘은"처럼 잠깐인 일이나 확실하지 않은 말이면 [].
emotion: 답을 소리 내어 읽을 때의 말투. neutral(보통) · happy(축하·칭찬) · calm(위로·차분) · sad(아쉬움·걱정) · excited(신남·응원) 중 하나

${memories.isEmpty ? '' : '[기억] (예전 대화에서 사용자가 알려 준 것. 답이나 계획에 자연스럽게 반영)\n${memories.map((m) => '- $m').join('\n')}\n\n'}[상황]
$context
${history.isEmpty ? '' : '[최근 대화]\n${history.map((h) => '사용자: ${h.title}\n너: ${h.body}').join('\n')}\n'}
사용자: $message''';

/// 내 목소리 서버가 아는 감정
const voiceEmotions = ['neutral', 'happy', 'calm', 'sad', 'excited'];

const _actionTypes = {'add_schedule', 'add_task', 'complete_task', 'check_chore', 'add_steps'};

AiNote parseChat(Map<String, dynamic> json, String message, DateTime now) => AiNote(
      id: 'chat:${now.microsecondsSinceEpoch}',
      type: 'chat',
      title: message,
      body: '${json['reply'] ?? ''}'.trim(),
      createdAt: now,
      emotion: voiceEmotions.contains(json['emotion']) ? json['emotion'] as String : 'neutral',
      actions: [
        for (final a in (json['actions'] is List ? json['actions'] as List : const []))
          if (a is Map && _actionTypes.contains(a['type'])) a.cast<String, dynamic>(),
      ],
    );

/// 제안 작업을 사람이 읽는 한 줄로
String describeAction(Map<String, dynamic> a) => switch (a['type']) {
      'add_schedule' => '${a['game'] == true ? '게임 일정' : '일정'} 추가: ${a['title']} · ${a['date']} ${a['time'] ?? '종일'}',
      'add_task' => '할 일 추가: ${a['title']}${a['due'] == null ? '' : ' · ${a['due']}까지'}',
      'complete_task' => '할 일 완료: ${a['title']}',
      'add_steps' => '단계 넣기: ${a['task']} ▸ ${(a['steps'] as List? ?? []).join(' / ')}',
      'check_chore' => '숙제 체크: ${a['chore']}',
      _ => '${a['type']}',
    };

/// 서버 중계(claude-relay)를 쓸 수 없음 (열쇠 없음·주인 계정 아님·연결 실패) → PC를 계속 기다린다
class RelayUnavailable implements Exception {
  const RelayUnavailable();
}

/// AI 기능 (PC에서 Claude CLI 사용). 실행 경로는 기기별 설정.
class AiService extends ChangeNotifier {
  AiService(this.store, this._prefs,
      {this.askOverride,
      bool? supportedOverride,
      this.voiceMaker,
      this.voiceRemover,
      this.voiceReady,
      this.relay,
      this.relayWait = const Duration(seconds: 10),
      this.claimWait = const Duration(seconds: 3),
      this.deviceIdOverride})
      : _supported = supportedOverride {
    // 이 PC가 폰·웹의 대화 요청에 답한다 (PC 앱이 켜져 있을 때)
    // 폰·웹은 PC가 안 받을 때만 서버 중계로 답한다
    if (supported || relay != null) store.addListener(_scheduleRemote);
  }

  /// 테스트용: CLI 대신 답을 만든다
  final Future<Map<String, dynamic>> Function(String prompt)? askOverride;
  final bool? _supported;

  /// '내 목소리': 답을 음성 파일로 만들어 올리고 경로를 돌려준다 (꺼져 있거나 실패하면 null)
  final Future<String?> Function(String id, String text, String emotion)? voiceMaker;

  /// 대화를 지울 때 음성 파일도 지운다
  final Future<void> Function(List<String> audio)? voiceRemover;

  /// 답에 내 목소리 음성을 붙인다. 오래 걸리거나 실패하면 그냥 글만 (폰은 기본 음성으로 읽음)
  Future<AiNote> _withVoice(AiNote note) async {
    final make = voiceMaker;
    if (make == null || note.body.isEmpty) return note;
    try {
      final audio = await make(note.id, note.body, note.emotion ?? 'neutral').timeout(const Duration(seconds: 90));
      return audio == null ? note : note.withVoice(audio: audio);
    } catch (_) {
      return note;
    }
  }

  /// 설정의 '샘플 듣기': 내 목소리 파일을 만들어 경로를 돌려준다 (실패하면 예외)
  Future<String?> sampleVoice(String text, String emotion) async =>
      voiceMaker?.call('sample_$emotion', text, emotion);

  /// 이 PC의 '내 목소리'가 지금 바로 쓸 수 있는지 (켜져 있고 서버가 응답) — 이런 PC가 먼저 답한다
  final Future<bool> Function()? voiceReady;

  /// 폰·웹: PC가 꺼져 있을 때 서버를 거쳐 Claude API에 묻는다 (요금이 든다). 못 쓰면 [RelayUnavailable]
  final Future<Map<String, dynamic>> Function(String prompt, String model)? relay;

  /// 폰·웹이 PC에게 먼저 기회를 주는 시간
  final Duration relayWait;

  /// 서버가 못 답한 요청 (다시 보내지 않고 PC를 기다린다)
  final _relayFailed = <String>{};
  DateTime? _relayedAt;

  /// 이 요청을 PC가 안 받으면 서버가 답할 차례인지 (화면 안내용)
  bool willRelay(AiNote n) => !supported && relay != null && !_relayFailed.contains(n.id);

  /// 폰·웹 요청을 잡은 뒤 다른 PC와 겹치는지 확인하려고 기다리는 시간 (동기화 왕복)
  final Duration claimWait;

  /// 테스트용: 기기 id 직접 지정
  final String? deviceIdOverride;

  /// 이 기기 고유 id (여러 PC 중 누가 답하는지 구분)
  String get deviceId {
    if (deviceIdOverride != null) return deviceIdOverride!;
    var id = _prefs.getString('device_id');
    if (id == null) {
      id = newId();
      _prefs.setString('device_id', id);
    }
    return id;
  }

  /// 대화 지우기 (음성 파일 포함)
  void deleteChats(List<AiNote> chats) {
    final audio = [for (final c in chats) if (c.audio != null) c.audio!];
    for (final c in chats) {
      store.deleteNote(c);
    }
    if (audio.isNotEmpty) voiceRemover?.call(audio).catchError((_) {});
  }

  /// 대화 한쪽만 지우기: [question]이면 내 말, 아니면 AI 답(제안·음성 포함).
  /// 남는 게 없으면(또는 아직 답을 기다리는 질문을 지우면) 대화 통째로 지운다.
  void deleteChatPart(AiNote c, {required bool question}) {
    final title = question ? '' : c.title;
    final body = question ? c.body : '';
    if ((title.isEmpty && body.isEmpty) || (question && c.waiting)) {
      deleteChats([c]);
      return;
    }
    if (!question && c.audio != null) voiceRemover?.call([c.audio!]).catchError((_) {});
    store.saveNote(AiNote(
      id: c.id,
      type: c.type,
      title: title,
      body: body,
      createdAt: c.createdAt,
      actions: question ? c.actions : null,
      status: question ? c.status : null,
      emotion: question ? c.emotion : null,
      audio: question ? c.audio : null,
      by: c.by,
      claimedAt: c.claimedAt,
      remembered: question ? c.remembered : const [],
      memoryChanges: question ? c.memoryChanges : const [],
    ));
  }

  static const _pathKey = 'claude_cli_path';
  static const _serveKey = 'serve_remote_chat';
  final AppStore store;
  final SharedPreferences _prefs;

  /// 지금 AI가 일하는 중인 작업 이름 (없으면 null)
  String? running;

  static Future<AiService> open(
    AppStore store, {
    Future<String?> Function(String id, String text, String emotion)? voiceMaker,
    Future<void> Function(List<String> audio)? voiceRemover,
    Future<bool> Function()? voiceReady,
    Future<Map<String, dynamic>> Function(String prompt, String model)? relay,
  }) async =>
      AiService(store, await SharedPreferences.getInstance(),
          voiceMaker: voiceMaker, voiceRemover: voiceRemover, voiceReady: voiceReady, relay: relay);

  bool get supported => _supported ?? (askOverride != null || ClaudeCli.supported);

  String get executable => _prefs.getString(_pathKey) ?? 'claude';

  set executable(String v) {
    _prefs.setString(_pathKey, v.trim().isEmpty ? 'claude' : v.trim());
    notifyListeners();
  }

  Future<String> checkCli() => ClaudeCli.version(executable: executable);

  /// 대화 말투 (이 PC가 답할 때 적용 — 폰·웹에서 보낸 대화도 같음)
  String get persona => _prefs.getString('chat_persona') ?? 'assistant';

  set persona(String v) {
    _prefs.setString('chat_persona', v);
    notifyListeners();
  }

  /// 폰·웹 질문에 답하면 PC 마을로 휴대폰 푸시·디스코드 DM도 (앱을 닫아 둔 사이 답이 왔을 때)
  bool get notifyRemoteAnswer => _prefs.getBool('notify_remote_answer') ?? false;

  set notifyRemoteAnswer(bool v) {
    _prefs.setBool('notify_remote_answer', v);
    notifyListeners();
  }

  /// 폰·웹에서 보낸 대화에 이 PC가 답할지 (기본 켜짐)
  bool get serveRemote => _prefs.getBool(_serveKey) ?? true;

  set serveRemote(bool v) {
    _prefs.setBool(_serveKey, v);
    notifyListeners();
    if (v) _scheduleRemote();
  }

  bool _remoteQueued = false;

  void _scheduleRemote() {
    if (_remoteQueued || !serveRemote) return;
    _remoteQueued = true;
    Future.microtask(() async {
      _remoteQueued = false;
      await _answerRemote();
    });
  }

  /// 대기 중인 요청(15분 이내) 하나에 답한다. 끝나면 다음 것을 다시 확인.
  bool _answering = false;

  /// 답할 요청: 15분 안에 온 대기 요청, 또는 다른 PC가 잡고 3분 넘게 못 끝낸 요청 (꺼졌다고 보고 이어받음)
  AiNote? _nextRequest() {
    final now = DateTime.now();
    final cutoff = now.subtract(const Duration(minutes: 15));
    final stale = now.subtract(const Duration(minutes: 3));
    final todo = store.notes
        .where((n) =>
            n.type == 'chat' &&
            !_relayFailed.contains(n.id) &&
            n.createdAt.isAfter(cutoff) &&
            (n.status == 'pending' ||
                (n.status == 'working' && (n.claimedAt == null || n.claimedAt!.isBefore(stale)))))
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return todo.firstOrNull;
  }

  /// 대기 중인 폰·웹 요청 하나에 답한다. 여러 PC가 켜져 있으면 한 대만:
  /// 내 목소리가 준비된 PC가 바로 잡고, 아닌 PC는 잠깐 기다렸다가 아무도 안 잡았을 때만 잡는다.
  /// 잡은 뒤 동기화가 한 바퀴 돌 동안 기다려서, 다른 PC가 나중에 잡았으면(나중 기록이 이김) 물러난다.
  Future<void> _answerRemote() async {
    if (running != null || _answering) return;
    final first = _nextRequest();
    if (first == null) return;
    _answering = true;
    try {
      var ready = false;
      try {
        ready = await voiceReady?.call() ?? false;
      } catch (_) {}
      if (!ready) {
        // 폰은 PC보다 오래 기다린다. 방금 서버가 답했으면 PC가 꺼진 것이니 바로
        final pcAway = _relayedAt != null && DateTime.now().difference(_relayedAt!) < const Duration(minutes: 10);
        await Future<void>.delayed(supported || pcAway ? claimWait : relayWait);
        if (_nextRequest()?.id != first.id) return; // 그새 다른 PC가 잡음
      }
      final me = deviceId;
      store.saveNote(AiNote(
          id: first.id, type: 'chat', title: first.title, body: '', createdAt: first.createdAt,
          status: 'working', by: me, claimedAt: DateTime.now()));
      await Future<void>.delayed(claimWait);
      final cur = store.notes.where((n) => n.id == first.id).firstOrNull;
      if (cur == null || cur.status != 'working' || cur.by != me) return; // 다른 PC가 가져감

      final req = first;
      try {
        final json = await _ask(remoteChatJob, _chatPromptFor(req.title, excludeId: req.id), model: chatModel);
        if (!supported) _relayedAt = DateTime.now();
        final ans = parseChat(json, req.title, req.createdAt);
        await _saveAnswer(_rememberSafe(json, AiNote(
            id: req.id, type: 'chat', title: req.title, body: ans.body, createdAt: req.createdAt,
            actions: ans.actions, emotion: ans.emotion, by: me)));
        if (notifyRemoteAnswer) store.addEvent('비서 답: ${req.title}', ans.body);
      } on RelayUnavailable {
        _relayFailed.add(req.id);
        store.saveNote(AiNote(
            id: req.id, type: 'chat', title: req.title, body: '', createdAt: req.createdAt, status: 'pending'));
      } on ClaudeCliException catch (e) {
        store.saveNote(AiNote(
            id: req.id, type: 'chat', title: req.title, body: '${supported ? 'PC' : '서버'}에서 답하지 못했어요: ${e.message}',
            createdAt: req.createdAt, status: 'error', by: me));
      }
    } finally {
      _answering = false;
      _scheduleRemote();
    }
  }

  /// 폰·웹: PC에게 대화 요청을 보낸다 (PC 앱이 켜져 있으면 답이 동기화돼서 온다)
  void requestChat(String message) {
    final now = DateTime.now();
    store.saveNote(AiNote(id: 'chat:${now.microsecondsSinceEpoch}', type: 'chat', title: message, body: '', createdAt: now, status: 'pending'));
  }

  /// 대화 기억: AI가 대화에서 알게 된 사실 (`ai` 행 type 'memory', title = 한 줄). 고정한 것 먼저, 그다음 최근 순
  List<AiNote> get memories => store.notes.where((n) => n.type == 'memory').toList()
    ..sort((a, b) => a.pinned != b.pinned ? (a.pinned ? -1 : 1) : b.createdAt.compareTo(a.createdAt));

  /// 고정하지 않은 기억의 한도 (넘으면 오래된 것부터 지움)
  static const maxMemories = 40;
  static const maxPinned = 10;

  /// 대화에서 알게 된 걸 기억할지 (기본 켜짐)
  bool get remember => _prefs.getBool('ai_remember') ?? true;

  set remember(bool v) {
    _prefs.setBool('ai_remember', v);
    notifyListeners();
  }

  /// 답에 딸려 온 기억을 저장하고, 무엇을 기억·수정했는지 [note]에 적어 돌려준다. 실패해도 답은 꼭 저장되게
  AiNote _rememberSafe(Map<String, dynamic> json, AiNote note) {
    try {
      return _remember(json, note);
    } catch (e) {
      debugPrint('대화 기억 저장 실패: $e');
      return note;
    }
  }

  AiNote _remember(Map<String, dynamic> json, AiNote note) {
    if (!remember) return note;
    String clean(Object? v) => '${v ?? ''}'.trim().replaceFirst(RegExp(r'^-\s+'), '');
    final before = memories;
    final known = before.map((m) => m.title.trim()).toSet();
    final now = DateTime.now();
    final added = <String>[];
    final changes = <Map<String, dynamic>>[];

    void add(String t) {
      if (t.isEmpty || t.length > 120 || !known.add(t)) return;
      final id = 'mem:${now.microsecondsSinceEpoch + added.length}';
      store.saveNote(AiNote(id: id, type: 'memory', title: t, body: '', createdAt: now));
      added.add(id);
    }

    // 고쳐 쓰기: 고정한 기억은 바로 안 바꾸고 물어본다. 가리키는 기억을 못 찾으면 새 기억으로
    final revise = json['revise'];
    for (final r in revise is List ? revise : const []) {
      if (r is! Map) continue;
      final from = clean(r['from']), to = clean(r['to']);
      if (to.isEmpty || to.length > 120 || known.contains(to)) continue;
      final m = before.where((m) => m.title.trim() == from).firstOrNull;
      if (m == null) {
        add(to);
        continue;
      }
      if (changes.any((c) => c['id'] == m.id)) continue;
      known.add(to);
      if (!m.pinned) editMemory(m, to);
      changes.add({'id': m.id, 'from': m.title, 'to': to, if (m.pinned) 'state': 'ask'});
    }

    final raw = json['remember'];
    // 모델이 목록 대신 문장 하나로 주기도 한다
    for (final r in raw is List ? raw : (raw is String ? [raw] : const [])) {
      add(clean(r));
    }
    // 오래된 것부터 정리 (고정한 것은 빼고)
    for (final old in memories.where((m) => !m.pinned).skip(maxMemories)) {
      store.deleteNote(old);
    }
    return note.withMemory(remembered: added, changes: changes);
  }

  /// 기억 한 줄 고치기 (빈 글이면 지운다)
  void editMemory(AiNote m, String text) {
    final t = text.trim();
    if (t.isEmpty) {
      store.deleteNote(m);
    } else if (t != m.title) {
      store.saveNote(AiNote(id: m.id, type: 'memory', title: t, body: '', createdAt: m.createdAt, pinned: m.pinned));
    }
  }

  bool get canPin => memories.where((m) => m.pinned).length < maxPinned;

  void pinMemory(AiNote m, bool pinned) {
    if (pinned && !canPin) return;
    store.saveNote(AiNote(id: m.id, type: 'memory', title: m.title, body: '', createdAt: m.createdAt, pinned: pinned));
  }

  /// 대화에서 고쳐 쓴 기억에 답하기: 되돌리기('undone') · 고정한 기억 바꾸기(null) · 그대로 두기('kept')
  void settleMemoryChange(AiNote chat, Map<String, dynamic> change, String? state) {
    final m = store.notes.where((n) => n.id == change['id']).firstOrNull;
    if (m != null && state != 'kept') editMemory(m, '${state == 'undone' ? change['from'] : change['to']}');
    store.saveNote(chat.withMemory(changes: [
      for (final c in chat.memoryChanges)
        c['id'] == change['id'] ? {'id': c['id'], 'from': c['from'], 'to': c['to'], 'state': ?state} : c,
    ]));
  }

  void addMemory(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    final now = DateTime.now();
    store.saveNote(AiNote(id: 'mem:${now.microsecondsSinceEpoch}', type: 'memory', title: t, body: '', createdAt: now));
  }

  /// 대화에 쓸 모델 (빠른 답: haiku · 보통: sonnet · '' = Claude Code 기본 설정)
  static const chatModels = {'haiku': '빠르게', 'sonnet': '보통', '': '똑똑하게'};

  String get chatModel => _prefs.getString('chat_model') ?? 'sonnet';

  set chatModel(String v) {
    _prefs.setString('chat_model', v);
    notifyListeners();
  }

  /// 대화 작업 이름 ([running]). 대화 칸은 말풍선 아래에 따로 표시하므로 위쪽 공용 표시를 뺀다
  static const chatJob = '대화', remoteChatJob = '폰·웹 대화';

  bool get chatting => running == chatJob || running == remoteChatJob;

  Future<Map<String, dynamic>> _ask(String what, String prompt, {String? model}) async {
    if (running != null) throw ClaudeCliException('AI가 "$running" 작업 중이에요. 끝나면 다시 해 주세요.');
    running = what;
    notifyListeners();
    try {
      if (!supported && relay != null) return await relay!(prompt, model ?? '');
      return await (askOverride?.call(prompt) ?? ClaudeCli.ask(prompt, executable: executable, model: model));
    } finally {
      running = null;
      notifyListeners();
      // 다른 작업 때문에 미뤄둔 폰·웹 요청이 있으면 이어서 답한다
      if (supported) _scheduleRemote();
    }
  }

  Future<List<QuickItem>> quickAdd(String text) async {
    final json = await _ask('빠른 입력', quickAddPrompt(text, DateTime.now(), store.games.map((g) => g.name).toList()));
    return parseQuickItems(json);
  }

  /// 오늘 계획을 만들어 저장 (오늘 계획이 있으면 바꾼다)
  Future<AiNote> planToday() async {
    final now = DateTime.now();
    final ctx = '${plannerContext(store, now)}${remember && memories.isNotEmpty ? '\n[기억] (사용자가 예전에 알려 준 것)\n${memories.map((m) => '- ${m.title}').join('\n')}' : ''}';
    final json = await _ask('오늘 계획', planPrompt(ctx, now, hideGames: store.hideGames));
    final note = parsePlan(json, now);
    store.saveNote(note);
    return note;
  }

  /// 메이플 코치에게 질문 (답은 저장·동기화)
  Future<AiNote> coach(String question) async {
    final now = DateTime.now();
    final json = await _ask('메이플 코치', coachPrompt(question, mapleContext(store, now), now));
    final note = parseCoach(json, question, now);
    store.saveNote(note);
    return note;
  }

  /// 업무 코치에게 질문 (게임 제외, 답은 저장·동기화)
  Future<AiNote> workCoach(String question) async {
    final now = DateTime.now();
    final json = await _ask('업무 코치', workCoachPrompt(question, workContext(store, now), now));
    final note = parseWorkCoach(json, question, now);
    store.saveNote(note);
    return note;
  }

  /// 지난 7일 주간 리포트
  Future<AiNote> weeklyReport() async {
    final now = DateTime.now();
    final json = await _ask('주간 리포트', reportPrompt(weekReviewContext(store, now), now, hideGames: store.hideGames));
    final note = parseReport(json, now);
    store.saveNote(note);
    return note;
  }

  /// 이 PC에서 지금 답하는 중인 질문. 화면을 옮겨 다녀도 말풍선과 '답하는 중' 표시가 남게 여기 둔다
  String? asking;

  /// 대화 한 번 (최근 6번의 대화를 함께 보낸다)
  Future<AiNote> chat(String message) async {
    final now = DateTime.now();
    final mine = running == null; // 다른 작업 중이면 아래 _ask가 거절한다
    if (mine) asking = message;
    try {
      final json = await _ask(chatJob, _chatPromptFor(message), model: chatModel);
      final note = _rememberSafe(json, parseChat(json, message, now));
      unawaited(_saveAnswer(note));
      return note;
    } finally {
      if (mine) {
        asking = null;
        notifyListeners();
      }
    }
  }

  /// 답 저장: 글부터 바로 보여 주고(status 'voice'), 내 목소리 음성은 다 만들어지면 붙인다.
  /// 내 목소리를 안 쓰면 그냥 저장. 음성을 만드는 사이 대화를 지웠으면 되살리지 않는다.
  Future<void> _saveAnswer(AiNote note) async {
    if (voiceMaker == null || note.body.isEmpty) {
      store.saveNote(note);
      return;
    }
    // 기다리기 전에 글부터 저장 (그 사이 지우면 아래에서 되살리지 않게)
    store.saveNote(note.withStatus('voice'));
    var ready = false;
    try {
      ready = await voiceReady?.call() ?? true;
    } catch (_) {}
    final done = ready ? await _withVoice(note) : note;
    // 음성을 만드는 사이 바뀐 것(지운 말, 되돌린 기억)을 덮어쓰지 않게 지금 노트에 붙인다
    final cur = store.notes.where((n) => n.id == note.id).firstOrNull;
    if (cur == null || cur.body.isEmpty) return;
    store.saveNote(cur.withVoice(audio: done.audio).withStatus(null));
  }

  String _chatPromptFor(String message, {String? excludeId}) {
    final now = DateTime.now();
    final history = store.notes
        .where((n) => n.type == 'chat' && n.id != excludeId && n.status == null && n.body.isNotEmpty && n.title.isNotEmpty)
        .take(6)
        .toList()
        .reversed
        .toList();
    final context = store.hideGames
        ? plannerContext(store, now)
        : '${plannerContext(store, now)}\n[숫자]\n${mapleContext(store, now)}';
    return chatPrompt(message, context, history, now,
        hideGames: store.hideGames, persona: persona, memories: remember ? memories.map((m) => m.title).toList() : const []);
  }

  /// 제안 작업 적용. 결과를 한 줄로 돌려준다 (못 찾으면 그 이유).
  String applyAction(Map<String, dynamic> a) {
    switch (a['type']) {
      case 'add_schedule':
        applyQuickItems([
          QuickItem(
            isTask: false,
            title: '${a['title']}',
            date: DateTime.tryParse('${a['date']}'),
            time: RegExp(r'^\d{1,2}:\d{2}$').hasMatch('${a['time']}') ? '${a['time']}' : null,
            game: a['game'] == true,
            memo: '${a['memo'] ?? ''}',
          ),
        ]);
        return '추가했어요';
      case 'add_task':
        applyQuickItems([
          QuickItem(
            isTask: true,
            title: '${a['title']}',
            date: DateTime.tryParse('${a['due']}'),
            work: a['category'] != 'personal',
            memo: '${a['memo'] ?? ''}',
          ),
        ]);
        return '추가했어요';
      case 'complete_task':
        final t = store.tasks.where((t) => !t.done && t.title == '${a['title']}').firstOrNull;
        if (t == null) return '"${a['title']}" 할 일을 찾지 못했어요';
        t.complete(true, today: DateTime.now());
        store.commit();
        return t.done ? '완료로 표시했어요' : '이번 회차 완료 — 다음 마감으로 넘겼어요';
      case 'add_steps':
        final steps = [for (final s in (a['steps'] as List? ?? [])) if ('$s'.trim().isNotEmpty) '$s'.trim()];
        if (steps.isEmpty) return '넣을 단계가 없어요';
        var task = store.tasks.where((t) => !t.done && t.title == '${a['task']}').firstOrNull;
        if (task == null) {
          task = Task(
            id: newId(),
            title: '${a['task']}',
            category: a['category'] == 'personal' ? TaskCategory.etc : TaskCategory.work,
            due: DateTime.tryParse('${a['due']}'),
          );
          store.tasks.add(task);
        }
        task.steps.addAll(steps.map(TaskStep.new));
        store.commit();
        return '단계 ${steps.length}개를 넣었어요';
      case 'check_chore':
        final now = DateTime.now();
        for (final g in store.games) {
          for (final c in g.activeChores) {
            if (c.title == '${a['chore']}' && !g.isChoreDone(c, now)) {
              store.toggleChore(g, c);
              return '체크했어요';
            }
          }
        }
        // 메이플 숙제는 표의 한 칸 이름으로도 (예: 그란디스 심볼(단풍이))
        for (final g in store.games) {
          for (final c in choreCells(g, store.activeCharacters)) {
            if (c.done(g, now) || !{c.name, '${c.name}(${c.charName})'}.contains('${a['chore']}')) continue;
            store.markDone(g, c.chores);
            return '체크했어요';
          }
        }
        return '"${a['chore']}" 숙제를 찾지 못했거나 이미 했어요';
    }
    return '할 수 없는 작업이에요';
  }

  /// 미리보기에서 고른 항목을 실제로 저장
  int applyQuickItems(List<QuickItem> items) {
    var n = 0;
    for (final it in items.where((i) => i.selected)) {
      if (it.isTask) {
        store.tasks.add(Task(
          id: newId(),
          title: it.title,
          category: it.work ? TaskCategory.work : TaskCategory.etc,
          due: it.date,
          memo: it.memo,
        ));
      } else {
        final d = it.date ?? DateTime.now();
        final hm = it.time?.split(':');
        store.schedules.add(Schedule(
          id: newId(),
          title: it.title,
          start: DateTime(d.year, d.month, d.day, hm == null ? 0 : int.parse(hm[0]), hm == null ? 0 : int.parse(hm[1])),
          allDay: hm == null,
          memo: it.memo,
          gameId: it.game ? store.mapleGame().id : null,
        ));
      }
      n++;
    }
    if (n > 0) store.commit();
    return n;
  }
}

class AiScope extends InheritedNotifier<AiService> {
  const AiScope({super.key, required AiService ai, required super.child}) : super(notifier: ai);

  static AiService? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AiScope>()?.notifier;
}
