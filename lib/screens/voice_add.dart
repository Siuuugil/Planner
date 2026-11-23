import 'package:flutter/material.dart';

import '../ai/quick_parse.dart';
import '../ai/voice.dart';
import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../models/schedule.dart';
import '../models/task.dart';
import '../ui/kit.dart';

/// 🎤 말로 바로 추가: "내일 3시 회의"라고 말하면 확인 없이 일정·할 일로 넣고, 스낵바에서 되돌리기.
/// AI 없이 앱이 직접 해석하므로 폰·웹에서도 PC 없이 된다. 마이크가 안 되면 글로 입력.
Future<void> showVoiceAdd(BuildContext context) async {
  final store = StoreScope.read(context);
  final messenger = ScaffoldMessenger.of(context);
  final text = await showDialog<String>(context: context, builder: (_) => const _VoiceAddDialog());
  if (text == null || text.trim().isEmpty) return;
  final undo = quickAddText(store, text);
  if (undo == null) return;
  messenger.showSnackBar(SnackBar(
    content: Text('추가했어요: ${undo.$1}'),
    duration: const Duration(seconds: 5),
    action: SnackBarAction(label: '되돌리기', onPressed: undo.$2),
  ));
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

class _VoiceAddDialog extends StatefulWidget {
  const _VoiceAddDialog();

  @override
  State<_VoiceAddDialog> createState() => _VoiceAddDialogState();
}

class _VoiceAddDialogState extends State<_VoiceAddDialog> {
  final _ctrl = TextEditingController();
  VoiceService? _voice;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_voice == null) {
      _voice = VoiceScope.of(context);
      if (_voice != null && VoiceService.sttSupported) WidgetsBinding.instance.addPostFrameCallback((_) => _listen());
    }
  }

  void _listen() => _voice?.listen((t) {
        if (mounted) Navigator.pop(context, t);
      });

  @override
  void dispose() {
    _voice?.stopListening();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = _voice;
    final preview = parseQuickKorean(_ctrl.text.isNotEmpty ? _ctrl.text : (v?.partial ?? ''), DateTime.now());
    return AlertDialog(
      title: const Text('🎤 말로 추가'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (v != null && VoiceService.sttSupported)
              ListenableBuilder(
                listenable: v,
                builder: (_, _) => Row(
                  children: [
                    IconButton.filledTonal(
                      icon: Icon(v.listening ? Icons.mic : Icons.mic_none),
                      onPressed: v.listening ? v.stopListening : _listen,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        v.error ?? (v.listening ? (v.partial.isEmpty ? '듣고 있어요…' : v.partial) : '마이크를 눌러 말하기'),
                        style: TextStyle(color: v.error != null ? Ui.red : Ui.subtext),
                      ),
                    ),
                  ],
                ),
              ),
            TextField(
              controller: _ctrl,
              autofocus: !VoiceService.sttSupported,
              decoration: const InputDecoration(hintText: '예: 내일 3시 회의 · 금요일까지 보고서'),
              onChanged: (_) => setState(() {}),
              onSubmitted: (t) => Navigator.pop(context, t),
            ),
            if (preview != null && _ctrl.text.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('→ ${describeQuick(preview)}', style: TextStyle(color: Ui.accent, fontSize: 13)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(onPressed: () => Navigator.pop(context, _ctrl.text), child: const Text('추가')),
      ],
    );
  }
}
