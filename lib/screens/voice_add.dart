import 'package:flutter/material.dart';

import '../ai/quick_parse.dart';
import '../ai/voice.dart';
import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../models/schedule.dart';
import '../models/task.dart';
import '../ui/kit.dart';
import '../ai/ai_service.dart' show QuickItem;
import '../widgets/schedule_widgets.dart';
import '../widgets/task_widgets.dart';
import 'ai_screen.dart';
import 'chat_screen.dart';

/// 🎤 말로 바로 추가 (예전 이름): 추가 시트를 마이크를 켠 채로 연다
Future<void> showVoiceAdd(BuildContext context) => showAddSheet(context, listen: true);

/// A안 추가 시트: 큰 입력창 + 마이크, 적는 대로 미리보기([일정]/[할 일] 날짜·시각),
/// [바로 추가] / [비서에게 묻기] / [수집함에], 예시 칩, 자세히 만들기(일정·할 일 편집 창).
/// AI 없이 앱이 직접 해석(parseQuickKorean)하므로 폰·웹에서도 PC 없이 된다.
Future<void> showAddSheet(BuildContext context, {bool listen = false}) async {
  final store = StoreScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context);
  final r = await showModalBottomSheet<(String, String)>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _AddSheet(listen: listen),
  );
  if (r == null) return;
  final (action, text) = r;
  if (!context.mounted && action != 'add') return;
  switch (action) {
    case 'add':
      final undo = quickAddText(store, text);
      if (undo == null) return;
      messenger.showSnackBar(SnackBar(
        content: Text('추가했어요 · ${undo.$1}'),
        duration: const Duration(seconds: 5),
        persist: false,
        action: SnackBarAction(label: '되돌리기', onPressed: undo.$2),
      ));
    case 'ask':
      nav.push(MaterialPageRoute(builder: (_) => ChatScreen(initial: text)));
    case 'village':
      nav.push(MaterialPageRoute(builder: (_) => AiScreen(initialTab: 4, villageText: text)));
    case 'capture':
      store.addCapture(text);
      messenger.showSnackBar(const SnackBar(content: Text('📥 수집함에 넣었어요'), duration: Duration(seconds: 2)));
    case 'schedule':
      if (context.mounted) showScheduleEditor(context);
    case 'task':
      if (context.mounted) showTaskEditor(context, TaskCategory.work);
  }
}

class _AddSheet extends StatefulWidget {
  const _AddSheet({this.listen = false});

  final bool listen;

  @override
  State<_AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends State<_AddSheet> {
  final _ctrl = TextEditingController();
  VoiceService? _voice;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_voice == null) {
      _voice = VoiceScope.of(context);
      if (widget.listen && _voice != null && VoiceService.sttSupported) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
      }
    }
  }

  void _listen() => _voice?.listen((t) {
        if (!mounted) return;
        setState(() => _ctrl.text = t);
      });

  @override
  void dispose() {
    _voice?.stopListening();
    _ctrl.dispose();
    super.dispose();
  }

  void _done(String action) {
    final t = _ctrl.text.trim();
    if (t.isEmpty && action != 'schedule' && action != 'task' && action != 'village') return;
    Navigator.pop(context, (action, t));
  }

  @override
  Widget build(BuildContext context) {
    final v = _voice;
    final text = _ctrl.text.trim();
    final preview = text.isEmpty ? null : parseQuickKorean(text, DateTime.now());
    final canMic = v != null && VoiceService.sttSupported;
    Widget big(String label, IconData icon, String action, {bool ink = false}) => Expanded(
          child: Material(
            color: ink ? Ui.text : Ui.field,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: text.isEmpty ? null : () => _done(action),
              child: SizedBox(
                height: 64,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 20, color: ink ? Ui.onText : Ui.text),
                    const SizedBox(height: 2),
                    Text(label,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: ink ? Ui.onText : Ui.text)),
                  ],
                ),
              ),
            ),
          ),
        );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('무엇을 할까요?', style: Ui.title(20)),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.only(left: 14, right: 5),
                decoration: BoxDecoration(color: Ui.field, borderRadius: BorderRadius.circular(16)),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ctrl,
                        autofocus: !widget.listen,
                        minLines: 1,
                        maxLines: 3,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                        decoration: const InputDecoration(
                          hintText: '내일 3시 회의, 목요일까지 보고서',
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                        ),
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) => _done('add'),
                      ),
                    ),
                    if (canMic)
                      ListenableBuilder(
                        listenable: v,
                        builder: (_, _) => Material(
                          color: v.listening ? Ui.accent : Ui.text,
                          borderRadius: BorderRadius.circular(13),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(13),
                            onTap: v.listening ? v.stopListening : _listen,
                            child: SizedBox(
                              width: 40,
                              height: 40,
                              child: Icon(v.listening ? Icons.mic : Icons.mic_none_rounded, color: Ui.onText, size: 21),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (canMic)
                ListenableBuilder(
                  listenable: v,
                  builder: (_, _) => v.listening || v.error != null
                      ? Padding(
                          padding: const EdgeInsets.only(top: 6, left: 4),
                          child: Text(v.error ?? (v.partial.isEmpty ? '듣고 있어요…' : v.partial),
                              style: TextStyle(fontSize: 13, color: v.error != null ? Ui.red : Ui.subtext)),
                        )
                      : const SizedBox.shrink(),
                ),
              if (preview != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                      color: Ui.soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: Ui.line)),
                  child: Row(
                    children: [
                      Tag(preview.isTask ? '할 일' : (preview.game ? '게임' : '일정'),
                          kind: preview.isTask ? TagKind.neutral : (preview.game ? TagKind.game : TagKind.schedule)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(preview.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                      ),
                      Text(_when(preview),
                          style: TextStyle(fontSize: 13, color: Ui.subtext, fontFeatures: Ui.tabular)),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(children: [
                big('바로 추가', Icons.add, 'add', ink: true),
                const SizedBox(width: 8),
                big('비서에게 묻기', Icons.auto_awesome_outlined, 'ask'),
                const SizedBox(width: 8),
                big('수집함에', Icons.move_to_inbox_outlined, 'capture'),
              ]),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ex in const ['금요일까지 주간보고', '모레 오후 2시 반 미용실'])
                    ActionChip(
                      label: Text(ex),
                      onPressed: () => setState(() => _ctrl.text = ex),
                    ),
                  ActionChip(
                    label: const Text('🏘 마을에 묻기'),
                    onPressed: () => _done('village'),
                  ),
                  ActionChip(
                    avatar: Icon(Icons.event_outlined, size: 16, color: Ui.subtext),
                    label: const Text('일정 자세히'),
                    onPressed: () => _done('schedule'),
                  ),
                  ActionChip(
                    avatar: Icon(Icons.check_circle_outline, size: 16, color: Ui.subtext),
                    label: const Text('할 일 자세히'),
                    onPressed: () => _done('task'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _when(QuickItem it) {
    final d = it.date;
    if (d == null) return '날짜 없음';
    const wd = ['월', '화', '수', '목', '금', '토', '일'];
    final day = '${d.month}/${d.day}(${wd[d.weekday - 1]})';
    if (it.isTask) return '$day 마감';
    return it.time == null ? '$day 종일' : '$day ${it.time}';
  }
}

/// 한 문장을 해석해서 저장. (설명, 되돌리기) 를 돌려준다.
(String, VoidCallback)? quickAddText(AppStore store, String text, {DateTime? now}) {
  final it = parseQuickKorean(text, now ?? DateTime.now());
  if (it == null) return null;
  if (it.isTask) {
    final t = Task(
      id: newId(),
      title: it.title,
      category: it.work ? TaskCategory.work : TaskCategory.etc,
      due: it.date,
    );
    store.upsertTask(t);
    return (describeQuick(it), () => store.deleteTask(t));
  }
  final d = it.date!;
  final hm = it.time?.split(':');
  final s = Schedule(
    id: newId(),
    title: it.title,
    start: DateTime(d.year, d.month, d.day, hm == null ? 0 : int.parse(hm[0]), hm == null ? 0 : int.parse(hm[1])),
    allDay: hm == null,
    gameId: it.game ? store.mapleGame().id : null,
  );
  store.upsertSchedule(s);
  return (describeQuick(it), () => store.deleteSchedule(s));
}
