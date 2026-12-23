import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/overdue.dart';
import '../data/store_scope.dart';
import '../models/task.dart';
import '../ui/kit.dart';
import '../widgets/task_widgets.dart';
import '../widgets/undo.dart';

/// 밀린 할 일이 있을 때만 보이는 한 줄. 누르면 정리 화면
class OverdueBanner extends StatelessWidget {
  const OverdueBanner({super.key, this.margin = const EdgeInsets.fromLTRB(16, 10, 16, 0)});

  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final n = overdueTasks(StoreScope.of(context).tasks, DateTime.now()).length;
    if (n == 0) return const SizedBox.shrink();
    return Padding(
      padding: margin,
      child: Material(
        color: Ui.accentSoft,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const OverdueScreen())),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(children: [
              Icon(Icons.history_rounded, size: 19, color: Ui.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Text('밀린 할 일 $n개',
                    style: TextStyle(
                        fontSize: 14.5, fontWeight: FontWeight.w700, color: Ui.text, fontFeatures: Ui.tabular)),
              ),
              Text('정리하기', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Ui.accent)),
              Icon(Icons.chevron_right_rounded, size: 20, color: Ui.accent),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 밀린 할 일 정리: 하나씩 [오늘·내일·토요일·다음 월요일·날짜 빼기·지우기] 중에 누르면 바로 옮기고 목록에서 사라진다
class OverdueScreen extends StatelessWidget {
  const OverdueScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = DateTime.now();
    final list = overdueTasks(store.tasks, now);
    final plain = list.where((t) => t.repeat == null).toList();
    return Scaffold(
      appBar: AppBar(title: Text(list.isEmpty ? '밀린 할 일' : '밀린 할 일 ${list.length}개')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: list.isEmpty
                ? Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: Column(children: [
                      Icon(Icons.check_circle_outline_rounded, size: 44, color: Ui.green),
                      const SizedBox(height: 12),
                      Text('밀린 할 일이 없어요', style: Ui.title(20)),
                    ]),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    children: [
                      Text('누르면 바로 옮겨요. 잘못 누르면 아래 되돌리기를 누르세요.',
                          style: TextStyle(fontSize: 13.5, color: Ui.subtext)),
                      if (plain.length > 1) ...[
                        const SizedBox(height: 10),
                        OutlinedButton(
                          onPressed: () => runWithUndo(store, '${plain.length}개를 오늘로 옮김', () {
                            for (final t in plain) {
                              t.due = DateUtils.dateOnly(now);
                            }
                            store.commit();
                          }),
                          child: Text(plain.length == list.length ? '모두 오늘로' : '반복 말고 ${plain.length}개 모두 오늘로'),
                        ),
                      ],
                      for (final t in list) _OverdueCard(t, now: now, key: ValueKey(t.id)),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _OverdueCard extends StatelessWidget {
  const _OverdueCard(this.task, {super.key, required this.now});

  final Task task;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.read(context);
    final t = task;
    final days = DateUtils.dateOnly(now).difference(DateUtils.dateOnly(t.due!)).inDays;
    void move(String message, void Function() action) => runWithUndo(store, message, () {
          action();
          store.commit();
        });
    Widget chip(String label, VoidCallback onTap, {String? sub, Color? color}) => ActionChip(
          label: Text.rich(TextSpan(children: [
            TextSpan(text: label, style: TextStyle(color: color)),
            if (sub != null) TextSpan(text: ' $sub', style: TextStyle(color: Ui.subtext, fontWeight: FontWeight.w500)),
          ])),
          onPressed: onTap,
        );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: Ui.card,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                CheckCircle(
                    value: false, onChanged: (_) => checkWithUndo(store, t.title, true, () => store.setTaskDone(t, true))),
                const SizedBox(width: 4),
                Expanded(
                  child: InkWell(
                    onTap: () => showTaskEditor(context, t.category, existing: t),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: Ui.text)),
                      const SizedBox(height: 2),
                      Text(
                          [
                            t.category.label,
                            '${DateFormat('M/d (E)', 'ko_KR').format(t.due!)}까지였어요',
                            if (t.repeat != null) t.repeat!.label(t.due!),
                          ].join(' · '),
                          style: TextStyle(fontSize: 12.5, color: Ui.subtext, fontFeatures: Ui.tabular)),
                    ]),
                  ),
                ),
                const SizedBox(width: 8),
                Text('$days일 지남',
                    style: TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600, color: Ui.red, fontFeatures: Ui.tabular)),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 8, 0, 0),
                child: Wrap(spacing: 8, runSpacing: 8, children: [
                  if (t.repeat != null)
                    chip('이번 건 건너뛰기', () => move('‘${t.title}’ 건너뜀', () => skipMissed(t, now)))
                  else ...[
                    for (final (label, d) in moveChoices(now))
                      chip(label, () => move('‘${t.title}’ $label로', () => t.due = d), sub: '${d.month}/${d.day}'),
                    chip('날짜 빼기', () => move('‘${t.title}’ 날짜 뺌', () => t.due = null)),
                  ],
                  chip('지우기', () => runWithUndo(store, '할 일 ‘${t.title}’ 삭제', () => store.deleteTask(t)), color: Ui.red),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
