import 'package:flutter/material.dart';

import '../ai/ai_service.dart';
import '../data/store_scope.dart';
import '../models/ai_note.dart';
import '../ui/kit.dart';

/// 비서가 기억하는 것 전부: 보기·고치기·지우기·직접 넣기 (폰·웹·PC 공통)
Future<void> showMemorySheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _MemorySheet(),
    );

/// 기억 한 줄 고치기·지우기. [memory]가 없으면 새로 넣기
Future<void> editMemoryDialog(BuildContext context, [AiNote? memory]) async {
  final ai = AiScope.of(context);
  if (ai == null) return;
  final text = await showDialog<String>(context: context, builder: (_) => _MemoryDialog(memory));
  if (text == null) return;
  if (memory == null) {
    ai.addMemory(text);
  } else {
    ai.editMemory(memory, text);
  }
}

class _MemoryDialog extends StatefulWidget {
  const _MemoryDialog(this.memory);

  final AiNote? memory;

  @override
  State<_MemoryDialog> createState() => _MemoryDialogState();
}

class _MemoryDialogState extends State<_MemoryDialog> {
  late final _text = TextEditingController(text: widget.memory?.title);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    // 빈 글로 저장해서 실수로 지우지 않게, 지우기는 버튼으로만
    if (_text.text.trim().isNotEmpty) Navigator.pop(context, _text.text);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.memory == null ? '기억 넣기' : '기억 고치기'),
        content: TextField(
          controller: _text,
          autofocus: true,
          minLines: 1,
          maxLines: 3,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(hintText: '예: 월~금 8시에 나가서 7시에 도착'),
          onSubmitted: (_) => _save(),
        ),
        actions: [
          if (widget.memory != null)
            TextButton(
              onPressed: () => Navigator.pop(context, ''),
              child: Text('지우기', style: TextStyle(color: Ui.red)),
            ),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(onPressed: _save, child: const Text('저장')),
        ],
      );
}

class _MemorySheet extends StatelessWidget {
  const _MemorySheet();

  @override
  Widget build(BuildContext context) {
    StoreScope.of(context); // 기억이 바뀌면 다시 그림
    final ai = AiScope.of(context);
    if (ai == null) return const SizedBox.shrink();
    final list = ai.memories;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          children: [
            Text('비서가 기억하는 것 ${list.length}개',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Ui.text)),
            const SizedBox(height: 4),
            Text('대화와 오늘 계획에 반영돼요. 고정하면 지워지지 않고, 바꾸기 전에 먼저 물어봐요 '
                '(${AiService.maxPinned}개까지). 나머지는 ${AiService.maxMemories}개가 넘으면 오래된 것부터 지워져요.',
                style: TextStyle(fontSize: 13, color: Ui.subtext)),
            const SizedBox(height: 8),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text('아직 기억한 게 없어요. 대화에서 "기억해 둬"라고 하거나 직접 넣어 주세요.',
                    style: TextStyle(color: Ui.subtext)),
              ),
            for (final m in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(m.title),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: m.pinned ? '고정 풀기' : (ai.canPin ? '고정' : '고정은 ${AiService.maxPinned}개까지'),
                    icon: Icon(m.pinned ? Icons.push_pin : Icons.push_pin_outlined,
                        size: 18, color: m.pinned ? Ui.accent : null),
                    onPressed: m.pinned || ai.canPin ? () => ai.pinMemory(m, !m.pinned) : null,
                  ),
                  IconButton(
                    tooltip: '지우기',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => StoreScope.read(context).deleteNote(m),
                  ),
                ]),
                onTap: () => editMemoryDialog(context, m),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('직접 넣기'),
                onPressed: () => editMemoryDialog(context),
              ),
            ),
            // 기억할지는 답을 만드는 PC의 설정
            if (ai.supported)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('대화에서 기억하기'),
                value: ai.remember,
                onChanged: (v) => ai.remember = v,
              ),
          ],
        ),
      ),
    );
  }
}
