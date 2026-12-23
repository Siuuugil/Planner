import '../models/ai_note.dart';
import '../models/capture.dart';
import '../models/schedule.dart';
import '../models/task.dart';
import '../models/village_ask.dart';
import 'app_store.dart';

/// 🔍 앱 전체 찾기 (AI·인터넷 없이 이 기기 안에서). 화면은 `lib/screens/search_screen.dart`
enum HitKind {
  task('할 일'),
  schedule('일정'),
  note('비서 · 마을'),
  capture('수집함');

  const HitKind(this.label);
  final String label;
}

class Hit {
  const Hit({required this.kind, required this.title, required this.item, this.snippet = '', this.at, this.done = false});

  final HitKind kind;
  final String title;

  /// 제목 말고 다른 곳에서 찾았으면 그 앞뒤 글
  final String snippet;

  /// 보여 줄 날짜: 할 일은 마감, 일정은 (반복이면 다가오는) 날, 나머지는 만든 때
  final DateTime? at;
  final bool done;

  /// 원래 것: [Task] · [Schedule](반복이면 그날 회차) · [AiNote] · [VillageAsk] · [Capture]
  final Object item;
}

const _cho = 'ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ';

/// 한글을 초성으로: '회의록 A' → 'ㅎㅇㄹ a'
String chosung(String s) => String.fromCharCodes([
      for (final c in s.toLowerCase().runes) c >= 0xAC00 && c <= 0xD7A3 ? _cho.codeUnitAt((c - 0xAC00) ~/ 588) : c,
    ]);

bool _isChosung(String w) => w.runes.every((c) => _cho.codeUnits.contains(c));

/// [text]에 [word]가 있는 자리 (없으면 -1). 초성만 적은 말('ㅎㅇㄹ')은 초성으로 찾는다
int _find(String text, String word) => _isChosung(word) ? chosung(text).indexOf(word) : text.toLowerCase().indexOf(word);

List<String> searchWords(String q) => q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

/// 띄어 쓴 말이 (제목이든 본문이든) 모두 들어 있는 것만. 종류마다 최대 [limit]개.
/// 순서: 제목에서 찾은 것 → 안 끝난 것 → 오늘과 가까운 것
Map<HitKind, List<Hit>> searchAll(AppStore store, String q, {DateTime? now, int limit = 20}) {
  final words = searchWords(q);
  if (words.isEmpty) return {};
  final today = now ?? DateTime.now();
  final found = <HitKind, List<(Hit, bool)>>{};

  void look(HitKind kind, String title, List<String> rest, Object item, {DateTime? at, bool done = false}) {
    final body = rest.where((r) => r.trim().isNotEmpty).join(' · ').replaceAll(RegExp(r'\s+'), ' ');
    var inTitle = true;
    var snippet = '';
    for (final w in words) {
      if (_find(title, w) >= 0) continue;
      final i = _find(body, w);
      if (i < 0) return;
      inTitle = false;
      if (snippet.isEmpty) snippet = _around(body, i, w.length);
    }
    (found[kind] ??= []).add((Hit(kind: kind, title: title, item: item, snippet: snippet, at: at, done: done), inTitle));
  }

  for (final t in store.tasks) {
    look(HitKind.task, t.title, [for (final s in t.steps) s.title, t.memo], t, at: t.due, done: t.done);
  }
  for (final s in store.schedules) {
    if (store.hideGames && s.gameId != null) continue;
    final occ = upcoming(s, today);
    look(HitKind.schedule, s.title, [s.memo], occ, at: occ.start, done: occ.done);
  }
  for (final n in store.notes) {
    // 기억·자동 실행 표시는 사람이 볼 글이 아니고, 메이플 코치는 회사 모드에서 숨긴다
    if (n.type == 'memory' || n.type == 'auto' || (store.hideGames && n.type == 'coach')) continue;
    if (n.title.isEmpty && n.body.isEmpty) continue;
    look(HitKind.note, n.title.isEmpty ? n.body.split('\n').first : n.title,
        [n.body, ...n.bullets, for (final b in n.blocks) if (!store.hideGames || b.kind != 'game') b.title], n,
        at: n.createdAt.toLocal());
  }
  for (final a in store.asks.values) {
    look(HitKind.note, a.text, [a.answer, a.toName], a, at: a.at.toLocal());
  }
  for (final c in store.captures.values) {
    look(HitKind.capture, c.text, const [], c, at: c.at.toLocal(), done: c.done);
  }

  int far(Hit h) => h.at == null ? 1 << 40 : h.at!.difference(today).inMinutes.abs();
  return {
    for (final k in HitKind.values)
      if (found[k] != null)
        k: ((found[k]!
                  ..sort((a, b) {
                    if (a.$2 != b.$2) return a.$2 ? -1 : 1;
                    if (a.$1.done != b.$1.done) return a.$1.done ? 1 : -1;
                    return far(a.$1).compareTo(far(b.$1));
                  }))
                .take(limit))
            .map((e) => e.$1)
            .toList(),
  };
}

/// 반복 일정이면 오늘부터 처음 오는 회차 (끝난 반복이면 첫 회차)
Schedule upcoming(Schedule s, DateTime now) {
  if (!s.isRepeat) return s;
  var after = DateTime(now.year, now.month, now.day - 1);
  while (true) {
    final d = s.repeat!.nextAfter(s.start, after);
    if (d == null) return s.occurrence(s.start);
    if (s.occursOn(d)) return s.occurrence(d);
    after = d; // 뺀 날(skipDates)은 넘어간다
  }
}

String _around(String text, int i, int len) {
  final from = i <= 16 ? 0 : i - 16;
  final to = i + len + 50 >= text.length ? text.length : i + len + 50;
  return '${from > 0 ? '…' : ''}${text.substring(from, to).trim()}${to < text.length ? '…' : ''}';
}

/// 글을 (조각, 찾은 말인지)로 나눈다
List<(String, bool)> markParts(String text, List<String> words) {
  final low = text.toLowerCase();
  if (low.length != text.length) return [(text, false)]; // 소문자로 바꾸면 길이가 달라지는 드문 글자
  final cho = words.any(_isChosung) ? chosung(text) : '';
  final on = List.filled(text.length, false);
  for (final w in words) {
    final src = _isChosung(w) ? cho : low;
    if (src.length != text.length) continue;
    for (var i = src.indexOf(w); i >= 0; i = src.indexOf(w, i + w.length)) {
      on.fillRange(i, i + w.length, true);
    }
  }
  final out = <(String, bool)>[];
  var from = 0;
  for (var i = 1; i <= text.length; i++) {
    if (i < text.length && on[i] == on[from]) continue;
    out.add((text.substring(from, i), on[from]));
    from = i;
  }
  return out;
}
