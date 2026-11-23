import 'ai_service.dart' show QuickItem;

/// AI 없이 한국어 한 문장을 일정/할 일로 바꾼다 (폰 음성 바로 추가용).
/// 예: "내일 오후 3시 회의" → 일정 내일 15:00 · "금요일까지 보고서" → 할 일 마감 금요일
///     "다음주 화요일 엄마 생일" → 종일 일정 · "우유 사기" → 할 일
QuickItem? parseQuickKorean(String input, DateTime now, {List<String> gameWords = const []}) {
  var t = input.trim().replaceAll(RegExp(r'[.!?。]+$'), '');
  if (t.isEmpty) return null;
  final today = DateTime(now.year, now.month, now.day);
  DateTime? date;
  int? hour, minute;
  var task = false;

  String cut(RegExp re, void Function(Match m) on) {
    final m = re.firstMatch(t);
    if (m == null) return t;
    on(m);
    return t = '${t.substring(0, m.start)} ${t.substring(m.end)}'.trim();
  }

  // 끝에 붙는 요청 말 ("추가해 줘", "일정 잡아 줘", "기억해 줘")
  t = t.replaceAll(RegExp(r'\s*(일정|할\s?일)?\s*(으로|로)?\s*(추가|등록|넣어|잡아|기억|저장|알려)\S*\s*(줘|주세요|해)?$'), '').trim();

  const wd = {'월': 1, '화': 2, '수': 3, '목': 4, '금': 5, '토': 6, '일': 7};

  // 날짜
  cut(RegExp(r'(오늘|내일|모레|글피)'), (m) {
    date = today.add(Duration(days: const {'오늘': 0, '내일': 1, '모레': 2, '글피': 3}[m[1]]!));
  });
  if (date == null) {
    cut(RegExp(r'(\d+)\s*일\s*(뒤|후)에?'), (m) => date = today.add(Duration(days: int.parse(m[1]!))));
  }
  if (date == null) {
    cut(RegExp(r'(다음\s?주|담주|이번\s?주|다다음\s?주)?\s*([월화수목금토일])요일'), (m) {
      final w = wd[m[2]]!;
      final which = (m[1] ?? '').replaceAll(' ', '');
      final monday = today.subtract(Duration(days: today.weekday - 1));
      if (which.isEmpty) {
        var d = today.add(Duration(days: (w - today.weekday + 7) % 7));
        date = d;
      } else {
        final weeks = which.startsWith('다다음') ? 2 : (which.startsWith('다음') || which == '담주') ? 1 : 0;
        date = monday.add(Duration(days: 7 * weeks + w - 1));
      }
    });
  }
  if (date == null) {
    cut(RegExp(r'(\d{1,2})\s*월\s*(\d{1,2})\s*일'), (m) {
      final mo = int.parse(m[1]!), d = int.parse(m[2]!);
      var x = DateTime(now.year, mo, d);
      if (x.isBefore(today)) x = DateTime(now.year + 1, mo, d);
      date = x;
    });
  }
  if (date == null) {
    cut(RegExp(r'(?<![\d시])(\d{1,2})\s*일(?![\s]*(뒤|후|동안))'), (m) {
      final d = int.parse(m[1]!);
      if (d < 1 || d > 31) return;
      var x = DateTime(now.year, now.month, d);
      if (x.isBefore(today)) x = DateTime(now.year, now.month + 1, d);
      date = x;
    });
  }

  // 시간
  String? meridiem;
  cut(RegExp(r'(\d{1,2}):(\d{2})'), (m) {
    hour = int.parse(m[1]!);
    minute = int.parse(m[2]!);
  });
  if (hour == null) {
    cut(RegExp(r'(오전|오후|아침|점심|저녁|밤|새벽|낮)?\s*(\d{1,2})\s*시\s*(?:(\d{1,2})\s*분|(반))?'), (m) {
      meridiem = m[1];
      hour = int.parse(m[2]!);
      minute = m[4] != null ? 30 : int.tryParse(m[3] ?? '') ?? 0;
    });
  }
  if (hour != null) {
    var h = hour!;
    switch (meridiem) {
      case '오후' || '저녁' || '밤' || '낮' || '점심':
        if (h < 12 && !(meridiem == '밤' && h == 12)) h += 12;
        if (meridiem == '점심' && h > 14) h -= 12;
        if (meridiem == '낮' && h > 17) h -= 12;
      case '오전' || '아침' || '새벽':
        if (h == 12) h = 0;
      default:
        // "3시 회의" → 오후 3시로 (1~7시는 보통 오후)
        if (h >= 1 && h <= 7) h += 12;
    }
    hour = h % 24;
    if (minute! > 59) minute = 0;
  }

  // 할 일인지: "까지", "해야", "하기"로 끝남
  if (RegExp(r'까지').hasMatch(t)) {
    task = true;
    t = t.replaceAll(RegExp(r'\s*까지\s*'), ' ').trim();
  } else if (hour == null && (date == null || RegExp(r'(해야|하기|사기|보내기|내기|정리)\s*(함|해|돼)?$').hasMatch(t))) {
    task = true;
  }

  // 남은 조사 정리
  t = t
      .replaceAll(RegExp(r'^(에|에는|은|는)\s+'), '')
      .replaceAll(RegExp(r'\s+(에|에는)\s+'), ' ')
      .replaceAll(RegExp(r'\s+(에|에는)$'), '')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  if (t.isEmpty) t = task ? '할 일' : '일정';

  final game = [...gameWords, '보스', '메이플', '숙제', '파티', '레이드'].any((w) => w.isNotEmpty && input.contains(w));
  String two(int v) => v.toString().padLeft(2, '0');
  return QuickItem(
    isTask: task,
    title: t,
    date: date ?? (task ? null : today),
    time: hour == null || task ? null : '${two(hour!)}:${two(minute!)}',
    work: !game && !RegExp(r'(생일|병원|약속|운동|친구|엄마|아빠|가족|여행|데이트)').hasMatch(input),
    game: game,
  );
}

/// 화면에 보여 줄 한 줄 ("일정 · 11/24(화) 15:00 · 회의")
String describeQuick(QuickItem it) {
  const wd = ['월', '화', '수', '목', '금', '토', '일'];
  final d = it.date;
  final when = d == null ? null : '${d.month}/${d.day}(${wd[d.weekday - 1]})${it.time == null ? '' : ' ${it.time}'}';
  return [it.isTask ? '할 일' : (it.game ? '게임 일정' : '일정'), ?when, it.title].join(' · ');
}
