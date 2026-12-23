import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../data/search.dart';
import '../data/store_scope.dart';
import '../models/ai_note.dart';
import '../models/capture.dart';
import '../models/schedule.dart';
import '../models/task.dart';
import '../models/village_ask.dart';
import '../ui/kit.dart';
import '../widgets/schedule_widgets.dart';
import '../widgets/task_widgets.dart' show showTaskEditor, dueLabel;

Future<void> openSearch(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => const SearchScreen()));

/// 제목 줄의 🔍
class SearchButton extends StatelessWidget {
  const SearchButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: '찾기',
        icon: Icon(Icons.search_rounded, color: Ui.text),
        onPressed: () => openSearch(context),
      );
}

/// 🔍 찾기: 할 일·일정·비서 대화·마을에 물은 것·수집함을 한 번에. PC는 Ctrl+K
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _q = TextEditingController();
  HitKind? _only;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final words = searchWords(_q.text);
    final all = searchAll(store, _q.text);
    final only = all.containsKey(_only) ? _only : null; // 고른 종류가 없어지면 전체로
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        centerTitle: true,
        title: Container(
          constraints: const BoxConstraints(maxWidth: 688),
          margin: const EdgeInsets.only(right: 16),
          child: TextField(
            key: const Key('searchField'),
            controller: _q,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: '할 일·일정·대화 찾기',
              fillColor: Ui.card,
              suffixIcon: _q.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: '지우기',
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => setState(_q.clear),
                    ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.only(top: 6, bottom: 24),
              children: [
                if (words.isEmpty)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: EmptyHint('제목·메모·단계, 비서와 나눈 대화, 수집한 글까지 찾아요.\n'
                        '초성만 적어도 돼요. 예: ㅎㅇㄹ → 회의록'),
                  )
                else if (all.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: EmptyHint('‘${_q.text.trim()}’이(가) 들어간 것이 없어요.'),
                  )
                else ...[
                  if (all.length > 1)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final k in [null, ...all.keys])
                          ChoiceChip(
                            showCheckmark: false,
                            label: Text(k == null ? '전체' : '${k.label} ${all[k]!.length}',
                                style: TextStyle(color: k == only ? Ui.onText : Ui.text)),
                            selected: k == only,
                            onSelected: (_) => setState(() => _only = k),
                          ),
                      ]),
                    ),
                  for (final e in all.entries)
                    if (only == null || only == e.key)
                      AppSection(
                        title: e.key.label,
                        trailing: CountBadge('${e.value.length}'),
                        child: Column(children: [
                          for (final h in only == null ? e.value.take(5) : e.value) _HitRow(h, words),
                          if (only == null && e.value.length > 5)
                            TextButton(
                              onPressed: () => setState(() => _only = e.key),
                              child: Text('${e.value.length - 5}개 더 보기', style: TextStyle(color: Ui.subtext)),
                            ),
                        ]),
                      ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HitRow extends StatelessWidget {
  const _HitRow(this.hit, this.words);

  final Hit hit;
  final List<String> words;

  @override
  Widget build(BuildContext context) {
    final at = hit.at;
    final (icon, date) = switch (hit.item) {
      Task t => (t.done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
          t.due == null ? '날짜 없음' : t.done ? DateFormat('M/d').format(t.due!) : dueLabel(t.due!)),
      Schedule s => (s.gameId == null ? Icons.event_outlined : Icons.sports_esports_outlined,
          DateFormat(s.allDay ? 'yyyy.M.d (E)' : 'yyyy.M.d (E) HH:mm', 'ko_KR').format(s.start)),
      VillageAsk _ => (Icons.holiday_village_outlined, DateFormat('yyyy.M.d').format(at!)),
      Capture _ => (Icons.move_to_inbox_outlined, DateFormat('yyyy.M.d').format(at!)),
      _ => (Icons.auto_awesome_outlined, DateFormat('yyyy.M.d').format(at!)),
    };
    return InkWell(
      onTap: () => _open(context),
      child: Opacity(
        opacity: hit.done ? 0.55 : 1,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 9, 16, 9),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 19, color: Ui.subtext),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _Marked(hit.title, words,
                    maxLines: 2, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Ui.text)),
                if (hit.snippet.isNotEmpty)
                  _Marked(hit.snippet, words,
                      maxLines: 2, style: TextStyle(fontSize: 13, height: 1.4, color: Ui.subtext)),
                Text(date, style: TextStyle(fontSize: 12.5, color: Ui.subtext, fontFeatures: Ui.tabular)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  void _open(BuildContext context) {
    switch (hit.item) {
      case Task t:
        showTaskEditor(context, t.category, existing: t);
      case Schedule s:
        showScheduleEditor(context, existing: s);
      case AiNote n:
        _showText(context, n.title, n.body);
      case VillageAsk a:
        _showText(context, a.text, a.answer.isEmpty ? '아직 답이 없어요.' : a.answer);
      case Capture c:
        _showText(context, c.done ? '수집함 · 처리됨' : '수집함 · PC 마을 대기', c.text);
    }
  }
}

/// 긴 글은 시트로 (고르기·복사)
Future<void> _showText(BuildContext context, String title, String body) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              if (title.isNotEmpty) SelectableText(title, style: Ui.title(18)),
              const SizedBox(height: 10),
              SelectableText(body, style: TextStyle(fontSize: 15, height: 1.55, color: Ui.text)),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('복사'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: body));
                  Navigator.pop(ctx);
                },
              ),
            ]),
          ),
        ),
      ),
    );

/// 찾은 말을 굵은 강조색으로
class _Marked extends StatelessWidget {
  const _Marked(this.text, this.words, {required this.style, this.maxLines = 1});

  final String text;
  final List<String> words;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(children: [
          for (final (part, hit) in markParts(text, words))
            TextSpan(text: part, style: hit ? TextStyle(color: Ui.accent, fontWeight: FontWeight.w700) : null),
        ]),
        style: style,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      );
}
