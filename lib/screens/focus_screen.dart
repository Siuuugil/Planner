import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_store.dart';
import '../data/capture.dart' show captureMessenger;
import '../data/focus.dart';
import '../data/store_scope.dart';
import '../models/repeat.dart' show dayKey;
import '../models/task.dart';
import '../ui/kit.dart';
import '../widgets/undo.dart';

void openFocus(BuildContext context, String taskId) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => FocusScreen(taskId: taskId)));

Task? _taskOf(AppStore store, String id) => store.tasks.where((t) => t.id == id).firstOrNull;

/// 재는 중일 때만 아래 입력창 위에 뜨는 한 줄. 끝나는 순간을 여기서 잡아 기록한다(홈 틀에 늘 붙어 있음)
class FocusBar extends StatefulWidget {
  const FocusBar({super.key, this.margin = const EdgeInsets.fromLTRB(12, 6, 12, 0)});

  final EdgeInsets margin;

  @override
  State<FocusBar> createState() => _FocusBarState();
}

class _FocusBarState extends State<FocusBar> {
  Timer? _tick;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final f = StoreScope.of(context).focus;
    _tick?.cancel();
    if (f != null && !f.paused) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
      WidgetsBinding.instance.addPostFrameCallback((_) => _onTick()); // 앱이 꺼진 동안 끝난 것
    }
  }

  void _onTick() {
    if (!mounted) return;
    final store = StoreScope.read(context);
    final over = store.settleFocus();
    if (over == null) return setState(() {});
    HapticFeedback.heavyImpact();
    SystemSound.play(SystemSoundType.alert);
    captureMessenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(over.rest ? '쉬는 시간 끝!' : '${over.minutes}분 집중 끝! 잘했어요'),
        duration: const Duration(seconds: 6),
      ));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final f = store.focus;
    if (f == null) return const SizedBox.shrink();
    final title = f.rest ? '쉬는 중' : _taskOf(store, f.taskId)?.title ?? '집중';
    return Padding(
      padding: widget.margin,
      child: Material(
        color: Ui.text,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => openFocus(context, f.taskId),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
            child: Row(children: [
              Text(clockLabel(f.remaining(DateTime.now())),
                  style: TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800, color: Ui.onTextAccent, fontFeatures: Ui.tabular)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(f.paused ? '$title · 멈춤' : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: Ui.onText)),
              ),
              IconButton(
                tooltip: f.paused ? '이어서' : '잠깐 멈춤',
                icon: Icon(f.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, color: Ui.onText),
                onPressed: store.toggleFocus,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 집중 화면: 시간 고르기 → 둥근 시계 → 끝
class FocusScreen extends StatefulWidget {
  const FocusScreen({super.key, required this.taskId});

  final String taskId;

  @override
  State<FocusScreen> createState() => _FocusScreenState();
}

class _FocusScreenState extends State<FocusScreen> {
  static const _choices = [10, 25, 45, 60];
  int _minutes = 25;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (StoreScope.read(context).focus?.paused == false) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final task = _taskOf(store, widget.taskId);
    final now = DateTime.now();
    final f = store.focus?.taskId == widget.taskId ? store.focus : null;
    final other = store.focus != null && f == null ? _taskOf(store, store.focus!.taskId) : null;
    if (task == null) {
      return Scaffold(appBar: AppBar(), body: const EmptyHint('지워진 할 일이에요'));
    }
    final sum = task.focusLog.values.fold(0, (a, b) => a + b);
    final today = focusByDay(store.tasks)[dayKey(now)] ?? 0;
    final left = f?.remaining(now) ?? Duration(minutes: _minutes);
    final part = f == null ? 1.0 : left.inMilliseconds / f.total.inMilliseconds;
    final big = FilledButton.styleFrom(minimumSize: const Size(0, 54));

    return Scaffold(
      appBar: AppBar(title: Text(f?.rest == true ? '쉬는 시간' : '집중')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              children: [
                Text(task.title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: Ui.title(22)),
                const SizedBox(height: 4),
                Text(sum == 0 ? '이 할 일에 쓴 시간이 여기 쌓여요' : '지금까지 ${minutesLabel(sum)}',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: Ui.subtext, fontFeatures: Ui.tabular)),
                const SizedBox(height: 28),
                Center(
                  child: SizedBox.square(
                    dimension: 248,
                    child: Stack(alignment: Alignment.center, children: [
                      SizedBox.square(
                        dimension: 236,
                        child: CircularProgressIndicator(
                          value: part.clamp(0.0, 1.0),
                          strokeWidth: 12,
                          strokeCap: StrokeCap.round,
                          backgroundColor: Ui.line,
                          color: f == null || f.paused ? Ui.ring : (f.rest ? Ui.green : Ui.accent),
                          semanticsLabel: '남은 시간',
                        ),
                      ),
                      Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(clockLabel(left),
                            style: TextStyle(
                                fontSize: 54,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1.5,
                                color: Ui.text,
                                fontFeatures: Ui.tabular)),
                        Text(
                            f == null
                                ? '준비됐나요?'
                                : f.paused
                                    ? '잠깐 멈춤'
                                    : '${TimeOfDay.fromDateTime(f.endsAt!).format(context)}에 끝나요',
                            style: TextStyle(fontSize: 14, color: Ui.subtext)),
                      ]),
                    ]),
                  ),
                ),
                const SizedBox(height: 28),
                if (f == null) ...[
                  SegTabs<int>(
                    items: [for (final m in _choices) (m, '$m분')],
                    value: _minutes,
                    onChanged: (v) => setState(() => _minutes = v),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(style: big, onPressed: () => store.startFocus(task, _minutes), child: const Text('시작')),
                  if (other != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text('시작하면 재고 있던 ‘${other.title}’은 여기까지로 적어 둬요',
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: Ui.subtext)),
                    ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
                        onPressed: () => store.startFocus(task, 5, rest: true),
                        child: const Text('5분 쉬기'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
                        onPressed: task.done
                            ? null
                            : () {
                                checkWithUndo(store, task.title, true, () => store.setTaskDone(task, true));
                                Navigator.pop(context);
                              },
                        child: const Text('할 일 끝냄'),
                      ),
                    ),
                  ]),
                ] else ...[
                  FilledButton.icon(
                    style: big,
                    icon: Icon(f.paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
                    label: Text(f.paused ? '이어서' : '잠깐 멈춤'),
                    onPressed: store.toggleFocus,
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
                    onPressed: store.stopFocus,
                    child: Text(f.rest
                        ? '그만 쉬기'
                        : f.spent(now) == 0
                            ? '그만하기'
                            : '여기까지 (${f.spent(now)}분 적어 두기)'),
                  ),
                ],
                const SizedBox(height: 22),
                Text(today == 0 ? '오늘 집중한 시간이 아직 없어요' : '오늘 모두 ${minutesLabel(today)} 집중했어요',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Ui.text, fontFeatures: Ui.tabular)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
