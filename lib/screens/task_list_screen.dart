import 'package:flutter/material.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../models/task.dart';
import '../ui/kit.dart';
import '../widgets/app_chrome.dart';
import '../widgets/task_widgets.dart';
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
  final _quick = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _quick.dispose();
    _focus.dispose();
    super.dispose();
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
            child: ListView(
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
                    if (list.isNotEmpty) ...[
                      GroupHeader(name, count: list.length, hot: hot),
                      box([for (final t in list) TaskTile(task: t, showCategory: _filter == null)]),
                    ],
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
          ),
        ),
      ),
    );
  }
}
