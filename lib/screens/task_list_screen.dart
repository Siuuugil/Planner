import 'package:flutter/material.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../models/task.dart';
import '../ui/kit.dart';
import '../widgets/app_chrome.dart';
import '../widgets/task_widgets.dart';
import '../widgets/undo.dart';
import 'overdue_screen.dart';
import 'search_screen.dart';

/// 할 일: 업무·개인을 한 곳에서, 필터 칩 + 빠른 추가
class TaskListScreen extends StatefulWidget {
  const TaskListScreen({super.key});

  @override
  State<TaskListScreen> createState() => _TaskListScreenState();
}

class _TaskListScreenState extends State<TaskListScreen> {
  /// null = 전체
  TaskCategory? _filter;
  bool _showDone = false;

  /// 꾹 눌러 끌고 있는 할 일 (있을 때만 아래에 놓을 칸이 뜬다)
  Task? _drag;
  final _quick = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _quick.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// 끌어다 놓은 곳의 날짜로 ([due]가 null이면 날짜 없음)
  void _moveTo(Task dragged, DateTime? due, String label) {
    final store = StoreScope.read(context);
    // 끄는 동안 다른 기기에서 바뀌었을 수 있어 지금 것을 다시 찾는다
    final t = store.tasks.where((x) => x.id == dragged.id).firstOrNull;
    if (t == null || t.done || t.repeat != null) return;
    if (t.due == null ? due == null : due != null && DateUtils.isSameDay(t.due, due)) return;
    runWithUndo(store, '‘${t.title}’ $label', () {
      t.due = due;
      store.commit();
    });
  }

  /// 날짜를 옮길 수 있는 할 일만 꾹 눌러 끈다 (반복은 회차가 틀어져서 빼고)
  Widget _draggable(Task t) {
    final tile = TaskTile(task: t, showCategory: _filter == null);
    if (t.repeat != null) return tile;
    return LongPressDraggable<Task>(
      key: ValueKey('drag-${t.id}'),
      data: t,
      delay: const Duration(milliseconds: 350),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: () => setState(() => _drag = t),
      onDragEnd: (_) {
        if (mounted) setState(() => _drag = null);
      },
      feedback: FractionalTranslation(translation: const Offset(-0.5, -1.2), child: _DragCard(t.title)),
      childWhenDragging: Opacity(opacity: 0.35, child: tile),
      child: tile,
    );
  }

  void _quickAdd() {
    final title = _quick.text.trim();
    if (title.isEmpty) return;
    StoreScope.read(context).upsertTask(Task(
      id: newId(),
      title: title,
      category: _filter ?? TaskCategory.work,
    ));
    _quick.clear();
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final all = _filter == null ? store.tasks : store.tasksIn(_filter!);
    // 마감일 빠른 순, 마감일 없는 건 뒤로
    final open = all.where((t) => !t.done).toList()
      ..sort((a, b) {
        if (a.due == null || b.due == null) {
          return (a.due == null ? 1 : 0) - (b.due == null ? 1 : 0);
        }
        return a.due!.compareTo(b.due!);
      });
    final done = all.where((t) => t.done).toList();

    // 묶음: 오늘(지난 것 포함) / 내일 / 이번 주 / 나중에 / 날짜 없음
    final today = DateUtils.dateOnly(DateTime.now());
    final tomorrow = today.add(const Duration(days: 1));
    final week = today.add(const Duration(days: 7));
    DateTime? d(Task t) => t.due == null ? null : DateUtils.dateOnly(t.due!);
    // 묶음에 바로 놓을 때의 날짜 (이번 주·나중에는 어느 날인지 몰라서 뺌)
    final drops = <String, (DateTime?, String)>{
      '오늘': (today, '오늘로'),
      '내일': (DateTime(today.year, today.month, today.day + 1), '내일로'),
      '날짜 없음': (null, '날짜 없음으로'),
    };
    final groups = <(String, List<Task>, bool)>[
      ('오늘', open.where((t) => d(t) != null && !d(t)!.isAfter(today)).toList(), true),
      ('내일', open.where((t) => d(t) == tomorrow).toList(), false),
      ('이번 주', open.where((t) => d(t) != null && d(t)!.isAfter(tomorrow) && !d(t)!.isAfter(week)).toList(), false),
      ('나중에', open.where((t) => d(t) != null && d(t)!.isAfter(week)).toList(), false),
      ('날짜 없음', open.where((t) => t.due == null).toList(), false),
    ];
    Widget box(List<Widget> children) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: Ui.card,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(children: children),
          ),
        );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Stack(children: [
            ListView(
              padding: const EdgeInsets.only(bottom: 16),
              children: [
                ScreenHeader(over: '진행 중 ${open.length}개', title: '할 일', actions: const [SearchButton()]),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: SegTabs<TaskCategory?>(
                    items: const [(null, '전체'), (TaskCategory.work, '업무'), (TaskCategory.etc, '개인')],
                    value: _filter,
                    onChanged: (v) => setState(() => _filter = v),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _quick,
                    focusNode: _focus,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _quickAdd(),
                    decoration: InputDecoration(
                      hintText: '${(_filter ?? TaskCategory.work).label} 할 일 빠르게 추가',
                      fillColor: Ui.card,
                      suffixIcon: Padding(
                        padding: const EdgeInsets.all(5),
                        child: Material(
                          color: Ui.text,
                          borderRadius: BorderRadius.circular(11),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(11),
                            onTap: _quickAdd,
                            child: Tooltip(
                                message: '추가', child: Icon(Icons.arrow_upward_rounded, color: Ui.onText, size: 20)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const OverdueBanner(),
                if (open.isEmpty)
                  const Padding(padding: EdgeInsets.only(top: 16), child: EmptyHint('할 일이 없어요'))
                else
                  for (final (name, list, hot) in groups)
                    if (list.isNotEmpty)
                      _DropArea(
                        onDrop: drops[name] == null ? null : (t) => _moveTo(t, drops[name]!.$1, drops[name]!.$2),
                        builder: (over) => ColoredBox(
                          color: over ? Ui.accentSoft : Colors.transparent,
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            GroupHeader(name, count: list.length, hot: hot || over),
                            box([for (final t in list) _draggable(t)]),
                          ]),
                        ),
                      ),
                if (done.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        icon: Icon(_showDone ? Icons.expand_less : Icons.expand_more, color: Ui.subtext),
                        label: Text(_showDone ? '완료 접기' : '완료 ${done.length}개 보기', style: TextStyle(color: Ui.subtext)),
                        onPressed: () => setState(() => _showDone = !_showDone),
                      ),
                    ),
                  ),
                  if (_showDone)
                    box([
                      ...done.map((t) => TaskTile(task: t, showCategory: _filter == null)),
                      TextButton(
                        onPressed: () {
                          for (final t in done) {
                            store.tasks.remove(t);
                          }
                          store.commit();
                        },
                        child: Text('완료한 항목 모두 삭제', style: TextStyle(color: Ui.red)),
                      ),
                    ]),
                ],
              ],
            ),
            if (_drag != null)
              Positioned(
                left: 12,
                right: 12,
                bottom: 8,
                child: _DropTray(
                  targets: [
                    for (final e in drops.entries) (e.key, e.value.$1, e.value.$2),
                  ]..insert(2, ('일주일 뒤', DateTime(today.year, today.month, today.day + 7), '일주일 뒤로')),
                  onDrop: _moveTo,
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 할 일을 놓을 수 있는 곳. [onDrop]이 없으면 그냥 보여 주기만
class _DropArea extends StatelessWidget {
  const _DropArea({required this.onDrop, required this.builder});

  final void Function(Task)? onDrop;
  final Widget Function(bool over) builder;

  @override
  Widget build(BuildContext context) => DragTarget<Task>(
        onWillAcceptWithDetails: (_) => onDrop != null,
        onAcceptWithDetails: (d) => onDrop?.call(d.data),
        builder: (_, over, _) => builder(over.isNotEmpty),
      );
}

/// 끄는 동안 화면 아래에 뜨는 칸: 목록이 길어 묶음이 안 보여도 바로 놓게
class _DropTray extends StatelessWidget {
  const _DropTray({required this.targets, required this.onDrop});

  final List<(String, DateTime?, String)> targets;
  final void Function(Task, DateTime?, String) onDrop;

  @override
  Widget build(BuildContext context) => Material(
        color: Ui.text,
        elevation: 6,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Row(children: [
            for (final (i, (name, due, label)) in targets.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: _DropArea(
                  onDrop: (t) => onDrop(t, due, label),
                  builder: (over) => Container(
                    height: 64,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: over ? Ui.accent : Ui.onText.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(due == null ? Icons.event_busy_rounded : Icons.event_rounded, size: 20, color: Ui.onText),
                      const SizedBox(height: 4),
                      Text(name,
                          maxLines: 1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Ui.onText)),
                    ]),
                  ),
                ),
              ),
            ],
          ]),
        ),
      );
}

/// 손가락을 따라다니는 할 일 이름
class _DragCard extends StatelessWidget {
  const _DragCard(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Material(
        color: Ui.card,
        elevation: 8,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 260),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: Ui.text)),
        ),
      );
}
