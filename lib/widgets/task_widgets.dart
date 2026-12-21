import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../models/repeat.dart';
import '../models/task.dart';
import '../ui/kit.dart';
import 'schedule_widgets.dart' show RepeatPicker;
import 'undo.dart';

String dueLabel(DateTime due) {
  final now = DateTime.now();
  final diff = DateTime(due.year, due.month, due.day)
      .difference(DateTime(now.year, now.month, now.day))
      .inDays;
  final date = DateFormat('M/d (E)', 'ko_KR').format(due);
  if (diff == 0) return '오늘까지';
  if (diff == 1) return '내일까지 · $date';
  if (diff < 0) return '${-diff}일 지남 · $date';
  return 'D-$diff · $date';
}

/// A안 할 일 줄: 체크 원 + 제목 + (분류 태그 · 반복 · 단계 N/M 막대) + 오른쪽 마감
class TaskTile extends StatelessWidget {
  const TaskTile({super.key, required this.task, this.showCategory = false});

  final Task task;
  final bool showCategory;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final today = DateUtils.dateOnly(DateTime.now());
    final overdue = !task.done && task.due != null && task.due!.isBefore(today);
    final dueText = task.due == null
        ? null
        : overdue
            ? '${today.difference(DateUtils.dateOnly(task.due!)).inDays}일 지남'
            : DateUtils.isSameDay(task.due, today)
                ? '오늘'
                : DateFormat('M/d (E)', 'ko_KR').format(task.due!);
    return InkWell(
      onTap: () => showTaskEditor(context, task.category, existing: task),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 14, 4),
        child: Row(
          children: [
            CheckCircle(value: task.done, onChanged: (v) => checkWithUndo(store, task.title, v, () => store.setTaskDone(task, v))),
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(task.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.15,
                        decoration: task.done ? TextDecoration.lineThrough : null,
                        color: task.done ? Ui.subtext : Ui.text,
                      )),
                  const SizedBox(height: 3),
                  Row(children: [
                    if (showCategory) ...[Tag(task.category.label), const SizedBox(width: 6)],
                    if (task.repeat != null) ...[
                      Text(task.repeat!.label(task.due ?? DateTime.now()).split(' ').first,
                          style: TextStyle(fontSize: 12.5, color: Ui.subtext)),
                      const SizedBox(width: 6),
                    ],
                    if (task.steps.isNotEmpty) ...[
                      Text('단계 ${task.stepsDone}/${task.steps.length}',
                          style: TextStyle(fontSize: 12.5, color: Ui.subtext, fontFeatures: Ui.tabular)),
                      const SizedBox(width: 6),
                      SizedBox(
                        width: 36,
                        child: GaugeBar(value: task.stepsDone / task.steps.length, height: 6),
                      ),
                    ],
                    if (task.memo.isNotEmpty && task.steps.isEmpty)
                      Expanded(
                        child: Text(task.memo,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: Ui.subtext)),
                      ),
                  ]),
                ],
              ),
            ),
            if (dueText != null)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(dueText,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: overdue ? Ui.red : (dueText == '오늘' ? Ui.accent : Ui.subtext),
                        fontFeatures: Ui.tabular)),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> showTaskEditor(
  BuildContext context,
  TaskCategory category, {
  Task? existing,
}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TaskEditor(category: category, existing: existing),
    );

class _TaskEditor extends StatefulWidget {
  const _TaskEditor({required this.category, this.existing});

  final TaskCategory category;
  final Task? existing;

  @override
  State<_TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<_TaskEditor> {
  late final _title = TextEditingController(text: widget.existing?.title);
  late final _memo = TextEditingController(text: widget.existing?.memo);
  late TaskCategory _category = widget.existing?.category ?? widget.category;
  late DateTime? _due = widget.existing?.due;
  late Repeat? _repeat = widget.existing?.repeat;
  late DateTime? _until = widget.existing?.repeat?.until;
  late final List<TaskStep> _steps = [
    for (final s in widget.existing?.steps ?? <TaskStep>[]) TaskStep(s.title, done: s.done),
  ];
  final _newStep = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    _memo.dispose();
    _newStep.dispose();
    super.dispose();
  }

  void _addStep() {
    final t = _newStep.text.trim();
    if (t.isEmpty) return;
    setState(() => _steps.add(TaskStep(t)));
    _newStep.clear();
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final e = widget.existing;
    // 반복은 마감일이 있어야 다음 회차를 정할 수 있다 (없으면 오늘을 마감으로)
    final due = _repeat != null ? (_due ?? DateUtils.dateOnly(DateTime.now())) : _due;
    StoreScope.read(context).upsertTask(Task(
      id: e?.id ?? newId(),
      title: title,
      category: _category,
      memo: _memo.text.trim(),
      due: due,
      done: e?.done ?? false,
      repeat: _repeat == null ? null : Repeat(_repeat!.freq, interval: _repeat!.interval, until: _until),
      steps: _steps,
      extra: e?.extra,
    ));
    Navigator.pop(context);
  }

  Future<void> _pickDue() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _due ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => _due = d);
  }

  /// A안 할 일 자세히 시트: 제목 → 분류·마감 칩 → 반복 → 단계(체크·끌어서 순서) → 메모 → [삭제] [저장]
  @override
  Widget build(BuildContext context) {
    final doneSteps = _steps.where((s) => s.done).length;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _title,
                  autofocus: widget.existing == null,
                  style: Ui.title(21),
                  decoration: InputDecoration(
                    hintText: widget.existing == null ? '새 할 일' : '할 일',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onSubmitted: (_) => _save(),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final c in TaskCategory.values)
                      ChoiceChip(
                        label: Text(c.label),
                        selected: _category == c,
                        showCheckmark: false,
                        labelStyle: TextStyle(
                            fontWeight: FontWeight.w600, color: _category == c ? Ui.onText : Ui.text),
                        onSelected: (_) => setState(() => _category = c),
                      ),
                    InputChip(
                      avatar: Icon(Icons.event_outlined, size: 17, color: Ui.text),
                      label: Text(_due == null ? '마감 없음' : DateFormat('M/d (E)', 'ko_KR').format(_due!)),
                      onPressed: _pickDue,
                      onDeleted: _due == null ? null : () => setState(() => _due = null),
                    ),
                  ],
                ),
                RepeatPicker(
                  repeat: _repeat,
                  until: _until,
                  start: _due ?? DateTime.now(),
                  onChanged: (r, u) => setState(() {
                    _repeat = r;
                    _until = u;
                  }),
                ),
                if (_repeat != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('끝내면 마감일이 다음 회차로 넘어가요', style: TextStyle(fontSize: 12.5, color: Ui.subtext)),
                  ),
                const SizedBox(height: 10),
                Row(children: [
                  const Expanded(child: Text('단계', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
                  if (_steps.isNotEmpty)
                    Text('$doneSteps/${_steps.length}',
                        style: TextStyle(fontSize: 13, color: Ui.subtext, fontFeatures: Ui.tabular)),
                ]),
                const SizedBox(height: 6),
                if (_steps.isNotEmpty)
                  Container(
                    decoration: BoxDecoration(color: Ui.soft, borderRadius: BorderRadius.circular(16)),
                    child: ReorderableListView(
                      shrinkWrap: true,
                      buildDefaultDragHandles: false,
                      physics: const NeverScrollableScrollPhysics(),
                      onReorderItem: (a, b) => setState(() => _steps.insert(b, _steps.removeAt(a))),
                      children: [
                        for (var i = 0; i < _steps.length; i++)
                          Row(
                            key: ObjectKey(_steps[i]),
                            children: [
                              CheckCircle(
                                value: _steps[i].done,
                                onChanged: (v) => setState(() => _steps[i].done = v),
                              ),
                              Expanded(
                                child: Text(_steps[i].title,
                                    style: TextStyle(
                                      fontSize: 15,
                                      decoration: _steps[i].done ? TextDecoration.lineThrough : null,
                                      color: _steps[i].done ? Ui.subtext : Ui.text,
                                    )),
                              ),
                              IconButton(
                                tooltip: '단계 빼기',
                                visualDensity: VisualDensity.compact,
                                icon: Icon(Icons.close, size: 18, color: Ui.subtext),
                                onPressed: () => setState(() => _steps.removeAt(i)),
                              ),
                              ReorderableDragStartListener(
                                index: i,
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Icon(Icons.drag_indicator, size: 20, color: Ui.subtext),
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: _newStep,
                  decoration: InputDecoration(
                    hintText: '단계 추가 (예: 자료 모으기)',
                    prefixIcon: Icon(Icons.add, color: Ui.subtext),
                    suffixIcon: IconButton(tooltip: '단계 추가', icon: const Icon(Icons.arrow_upward_rounded), onPressed: _addStep),
                  ),
                  onSubmitted: (_) => _addStep(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _memo,
                  decoration: const InputDecoration(hintText: '메모'),
                  maxLines: 3,
                  minLines: 1,
                ),
                const SizedBox(height: 16),
                Row(children: [
                  if (widget.existing != null) ...[
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: Ui.red, minimumSize: const Size(0, 50)),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('삭제'),
                      onPressed: () {
                        final t = widget.existing!;
                        final store = StoreScope.read(context);
                        runWithUndo(store, '할 일 ‘${t.title}’ 삭제', () => store.deleteTask(t));
                        Navigator.pop(context);
                      },
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
                        onPressed: _save,
                        child: const Text('저장')),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
