import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_store.dart';
import '../data/store_scope.dart';
import '../models/game.dart';
import '../models/repeat.dart';
import '../models/schedule.dart';
import '../ui/kit.dart';
import '../screens/crystal_screen.dart';
import 'maple_widgets.dart';
import 'undo.dart';

const gameColors = [
  0xFF5C6BC0,
  0xFFE53935,
  0xFFFB8C00,
  0xFFFDD835,
  0xFF43A047,
  0xFF00ACC1,
  0xFF8E24AA,
  0xFF6D4C41,
];

const weekdayNames = ['월', '화', '수', '목', '금', '토', '일'];

String _num(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// 숙제 = 퀘스트. 느낌표(미완료) / 체크(완료) 를 눌러 토글.
class ChoreTile extends StatelessWidget {
  const ChoreTile({super.key, required this.game, required this.chore, this.showGame = false});

  final Game game;
  final Chore chore;
  final bool showGame;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final done = game.isChoreDone(chore, DateTime.now());
    if (chore.isBoss) {
      // 보스 수확: 아이콘 + 1인당 수익, 오른쪽 체크
      // A안 보스 줄: 보스 사진 44 + 이름(난이도) + 금액(maple 금색) + 파티 시간 + 금색 체크
      return ListTile(
        contentPadding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
        minVerticalPadding: 8,
        leading: BossIcon(chore.title, size: 44, dim: done),
        title: Text(
          chore.title,
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            decoration: done ? TextDecoration.lineThrough : null,
            color: done ? Ui.subtext : Ui.text,
          ),
        ),
        subtitleTextStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Ui.maple, fontFeatures: Ui.tabular),
        subtitle: Text([
          ?partyLabel(store, chore),
          if (game.isEos(chore.charName))
            '결정석 ${koreanNumber(game.bossIncomeRaw(chore))} → 본캐 ${koreanNumber(game.bossIncome(chore))}'
          else
            koreanNumber(game.bossIncome(chore)),
          if (chore.partySize > 1) '${chore.partySize}인 파티',
          if (game.isMonthly(chore)) '월간',
        ].join(' · ')),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: '파티 시간 (매주 반복 일정 + 알림)',
              icon: Icon(Icons.schedule, size: 20, color: partyOf(store, chore) == null ? Ui.subtext : Ui.purple),
              onPressed: () => showPartyTimeDialog(context, game, chore),
            ),
            QuestMark(done: done, onTap: () => checkWithUndo(store, chore.title, !done, () => store.toggleChore(game, chore))),
          ],
        ),
        onTap: () => checkWithUndo(store, chore.title, !done, () => store.toggleChore(game, chore)),
        onLongPress: () => showBossChoreEditor(context, game, existing: chore),
      );
    }
    return ListTile(
      leading: QuestMark(done: done, onTap: () => checkWithUndo(store, chore.title, !done, () => store.toggleChore(game, chore))),
      title: Text(
        chore.title,
        style: done
            ? TextStyle(decoration: TextDecoration.lineThrough, color: Ui.subtext)
            : null,
      ),
      subtitle: Text([
        if (showGame) game.name,
        chore.period == ChorePeriod.daily ? '일일 숙제' : '주간 숙제',
      ].join(' · ')),
      onTap: () => checkWithUndo(store, chore.title, !done, () => store.toggleChore(game, chore)),
      onLongPress: () => showChoreEditor(context, game, existing: chore),
      trailing: showGame
          ? null
          : IconButton(
              tooltip: '수정',
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: () => showChoreEditor(context, game, existing: chore),
            ),
    );
  }
}

/// 스펙업 목표 = EXP 게이지.
class GoalTile extends StatelessWidget {
  const GoalTile({super.key, required this.game, required this.goal, this.showGame = false});

  final Game game;
  final Goal goal;
  final bool showGame;

  @override
  Widget build(BuildContext context) {
    final deadline = goal.deadline == null
        ? null
        : 'D${_dday(goal.deadline!)} (${DateFormat('M/d').format(goal.deadline!)})';
    final String Function(double) fmt =
        const {'combat', 'crystal'}.contains(goal.autoMetric) ? koreanNumber : _num;
    return InkWell(
      onTap: () => showGoalEditor(context, game, existing: goal),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (goal.achieved)
                  Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.emoji_events_outlined, size: 18, color: Ui.accent)),
                Expanded(
                  child: Text(
                    showGame ? '[${game.name}] ${goal.title}' : goal.title,
                    style: const TextStyle(fontSize: 17),
                  ),
                ),
                if (deadline != null)
                  Text(deadline, style: TextStyle(color: Ui.subtext, fontSize: 13)),
              ],
            ),
            const SizedBox(height: 6),
            GaugeBar(value: goal.progress),
            const SizedBox(height: 4),
            Text(
              [
                '${fmt(goal.start)} → ${fmt(goal.current)} / ${fmt(goal.target)}${goal.unit}',
                if (goal.autoCharId != null && goal.autoMetric != null) '캐릭터 자동 갱신',
                if (goal.autoMetric == 'crystal') '결정석 자동 누적',
              ].join('  ·  '),
              style: TextStyle(color: Ui.subtext, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

String _dday(DateTime d) {
  final today = DateTime.now();
  final diff = DateTime(d.year, d.month, d.day)
      .difference(DateTime(today.year, today.month, today.day))
      .inDays;
  if (diff == 0) return '-Day';
  return diff > 0 ? '-$diff' : '+${-diff}';
}

// ---------------------------------------------------------------- 게임 편집

Future<void> showGameEditor(BuildContext context, {Game? existing}) =>
    showDialog(context: context, builder: (_) => _GameEditor(existing: existing));

class _GameEditor extends StatefulWidget {
  const _GameEditor({this.existing});

  final Game? existing;

  @override
  State<_GameEditor> createState() => _GameEditorState();
}

class _GameEditorState extends State<_GameEditor> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late int _color = widget.existing?.colorValue ?? gameColors.first;
  late int _resetHour = widget.existing?.resetHour ?? 6;
  late int _weekday = widget.existing?.weeklyResetWeekday ?? DateTime.wednesday;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final e = widget.existing;
    final store = StoreScope.read(context);
    if (e != null) {
      e
        ..name = name
        ..colorValue = _color
        ..resetHour = _resetHour
        ..weeklyResetWeekday = _weekday;
      store.commit();
    } else {
      store.upsertGame(Game(
        id: newId(),
        name: name,
        colorValue: _color,
        resetHour: _resetHour,
        weeklyResetWeekday: _weekday,
      ));
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '게임 추가' : '게임 수정'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              autofocus: widget.existing == null,
              decoration: const InputDecoration(labelText: '게임 이름'),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final c in gameColors)
                  GestureDetector(
                    onTap: () => setState(() => _color = c),
                    child: CircleAvatar(
                      radius: 14,
                      backgroundColor: Color(c),
                      child: c == _color
                          ? const Icon(Icons.check, size: 16, color: Colors.white)
                          : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _resetHour,
                    decoration: const InputDecoration(labelText: '일일 초기화'),
                    items: [
                      for (var h = 0; h < 24; h++)
                        DropdownMenuItem(value: h, child: Text('$h시')),
                    ],
                    onChanged: (v) => setState(() => _resetHour = v!),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    initialValue: _weekday,
                    decoration: const InputDecoration(labelText: '주간 초기화'),
                    items: [
                      for (var d = 1; d <= 7; d++)
                        DropdownMenuItem(value: d, child: Text('${weekdayNames[d - 1]}요일')),
                    ],
                    onChanged: (v) => setState(() => _weekday = v!),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(onPressed: _save, child: const Text('저장')),
      ],
    );
  }
}

// ---------------------------------------------------------------- 숙제 편집

Future<void> showChoreEditor(
  BuildContext context,
  Game game, {
  Chore? existing,
  ChorePeriod period = ChorePeriod.daily,
  String? charName,
}) =>
    showDialog(
      context: context,
      builder: (_) => _ChoreEditor(game: game, existing: existing, period: period, charName: charName),
    );

class _ChoreEditor extends StatefulWidget {
  const _ChoreEditor({required this.game, this.existing, required this.period, this.charName});

  /// 새 숙제의 캐릭터 (null = 공통)
  final String? charName;

  final Game game;
  final Chore? existing;
  final ChorePeriod period;

  @override
  State<_ChoreEditor> createState() => _ChoreEditorState();
}

class _ChoreEditorState extends State<_ChoreEditor> {
  late final _title = TextEditingController(text: widget.existing?.title);
  late ChorePeriod _period = widget.existing?.period ?? widget.period;
  late String? _char = widget.existing == null ? widget.charName : widget.existing!.charName;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _save() {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    final e = widget.existing;
    if (e != null) {
      e
        ..title = title
        ..period = _period
        ..charName = _char;
    } else {
      widget.game.chores.add(Chore(id: newId(), title: title, period: _period, charName: _char));
    }
    StoreScope.read(context).commit();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '숙제 추가' : '숙제 수정'),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _title,
              autofocus: widget.existing == null,
              decoration: const InputDecoration(labelText: '할 일 (예: 카오스 던전, 주간 보스)'),
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: 16),
            SegmentedButton<ChorePeriod>(
              segments: const [
                ButtonSegment(value: ChorePeriod.daily, label: Text('일일')),
                ButtonSegment(value: ChorePeriod.weekly, label: Text('주간')),
              ],
              selected: {_period},
              onSelectionChanged: (s) => setState(() => _period = s.first),
            ),
            if (StoreScope.read(context).findMapleGame() == widget.game && StoreScope.read(context).characters.isNotEmpty) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                initialValue: _char,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '캐릭터'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('모든 캐릭터 공통')),
                  for (final n in {for (final c in StoreScope.read(context).activeCharacters) c.name, ?_char})
                    DropdownMenuItem(value: n, child: Text(n)),
                ],
                onChanged: (v) => setState(() => _char = v),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.existing != null)
          TextButton(
            onPressed: () {
              final store = StoreScope.read(context);
              runWithUndo(store, '숙제 ‘${widget.existing!.title}’ 삭제', () {
                widget.game.chores.remove(widget.existing);
                store.commit();
              });
              Navigator.pop(context);
            },
            child: const Text('삭제'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(onPressed: _save, child: const Text('저장')),
      ],
    );
  }
}

// ---------------------------------------------------------------- 목표 편집

/// [charId]: 새 목표를 이 캐릭터 것으로 (현재값은 직접 기록)
Future<void> showGoalEditor(BuildContext context, Game game, {Goal? existing, String? charId}) =>
    showDialog(
      context: context,
      builder: (_) => _GoalEditor(game: game, existing: existing, charId: charId),
    );

class _GoalEditor extends StatefulWidget {
  const _GoalEditor({required this.game, this.existing, this.charId});

  final String? charId;

  final Game game;
  final Goal? existing;

  @override
  State<_GoalEditor> createState() => _GoalEditorState();
}

class _GoalEditorState extends State<_GoalEditor> {
  late final _title = TextEditingController(text: widget.existing?.title);
  late final _start = TextEditingController(text: _fmt(widget.existing?.start));
  late final _current = TextEditingController(text: _fmt(widget.existing?.current));
  late final _target = TextEditingController(text: _fmt(widget.existing?.target));
  late final _unit = TextEditingController(text: widget.existing?.unit);
  late DateTime? _deadline = widget.existing?.deadline;

  /// 메소 목표(결정석 자동)는 가격만 억 단위로 고친다
  bool get _crystal => widget.existing?.autoMetric == 'crystal';
  late final _eok = TextEditingController(
      text: widget.existing == null ? '' : _num(widget.existing!.target / 100000000));

  static String _fmt(double? v) => v == null ? '' : _num(v);

  @override
  void dispose() {
    for (final c in [_title, _start, _current, _target, _unit, _eok]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (_crystal) {
      final title = _title.text.trim();
      final eok = double.tryParse(_eok.text.replaceAll(',', '').trim());
      if (title.isEmpty || eok == null || eok <= 0) return;
      widget.existing!
        ..title = title
        ..target = eok * 100000000
        ..deadline = _deadline;
      widget.game.itemPrices[title] = (eok * 100000000).round();
      widget.game.recomputeCrystals(DateTime.now());
      StoreScope.read(context).commit();
      Navigator.pop(context);
      return;
    }
    final title = _title.text.trim();
    final target = double.tryParse(_target.text.trim());
    if (title.isEmpty || target == null) return;
    final current = double.tryParse(_current.text.trim()) ?? 0;
    final start = double.tryParse(_start.text.trim()) ?? current;
    final e = widget.existing;
    if (e != null) {
      e
        ..title = title
        ..start = start
        ..current = current
        ..target = target
        ..unit = _unit.text.trim()
        ..deadline = _deadline;
    } else {
      widget.game.goals.add(Goal(
        id: newId(),
        title: title,
        start: start,
        current: current,
        target: target,
        unit: _unit.text.trim(),
        deadline: _deadline,
        autoCharId: widget.charId,
      ));
    }
    StoreScope.read(context).commit();
    Navigator.pop(context);
  }

  Widget _numField(TextEditingController c, String label) => Expanded(
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? '스펙업 목표 추가' : '목표 수정 / 진행 업데이트'),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _title,
                autofocus: widget.existing == null,
                decoration: const InputDecoration(labelText: '목표 (예: 아이템 레벨, 캐릭터 레벨)'),
              ),
              if (_crystal)
                TextField(
                  controller: _eok,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: '가격 (억 메소)', suffixText: '억', helperText: '시세가 바뀌면 여기서 고쳐요 (다음에 같은 이름으로 만들 때 이 가격이 채워져요)'),
                )
              else ...[
                Row(
                  children: [
                    _numField(_start, '시작값'),
                    const SizedBox(width: 8),
                    _numField(_current, '현재값'),
                    const SizedBox(width: 8),
                    _numField(_target, '목표값'),
                  ],
                ),
                TextField(
                  controller: _unit,
                  decoration: const InputDecoration(labelText: '단위 (선택, 예: Lv, %)'),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.flag_outlined),
                      label: Text(_deadline == null
                          ? '마감일 없음'
                          : DateFormat('yyyy.M.d (E)', 'ko_KR').format(_deadline!)),
                      onPressed: () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: _deadline ?? DateTime.now(),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (d != null) setState(() => _deadline = d);
                      },
                    ),
                  ),
                  if (_deadline != null)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () => setState(() => _deadline = null),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.existing != null)
          TextButton(
            onPressed: () {
              final store = StoreScope.read(context);
              runWithUndo(store, '목표 ‘${widget.existing!.title}’ 삭제', () {
                widget.game.goals.remove(widget.existing);
                widget.game.recomputeCrystals(DateTime.now());
                store.commit();
              });
              Navigator.pop(context);
            },
            child: const Text('삭제'),
          ),
        if (widget.existing?.autoMetric == 'crystal' && widget.existing!.achieved)
          TextButton(
            onPressed: () {
              // 산 금액은 모은 돈에서 빼서 다음 목표로 넘어가지 않게
              widget.game.buyCrystalGoal(widget.existing!);
              widget.game.recomputeCrystals(DateTime.now());
              StoreScope.read(context).commit();
              Navigator.pop(context);
            },
            child: const Text('샀어요 ✓'),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(onPressed: _save, child: const Text('저장')),
      ],
    );
  }
}

// ---------------------------------------------------------------- 보스 파티 시간

/// 보스 숙제의 파티 일정 (id `party-<숙제 id>`, 매주 반복 게임 일정)
Schedule? partyOf(AppStore store, Chore c) => store.schedules.where((s) => s.id == 'party-${c.id}').firstOrNull;

/// "수 21:00 파티" (없으면 null)
String? partyLabel(AppStore store, Chore c) {
  final p = partyOf(store, c);
  if (p == null) return null;
  return '${weekdayNames[p.start.weekday - 1]} ${DateFormat('HH:mm').format(p.start)} 파티';
}

/// 파티 요일·시간을 정하면 매주 반복 일정으로 넣고, 정한 분 전에 알림 (기본 30분)
Future<void> showPartyTimeDialog(BuildContext context, Game game, Chore chore) async {
  final store = StoreScope.read(context);
  final old = partyOf(store, chore);
  var weekday = old?.start.weekday ?? DateTime.now().weekday;
  var time = old == null ? const TimeOfDay(hour: 21, minute: 0) : TimeOfDay.fromDateTime(old.start);
  var remind = old?.remindMinutes ?? 30;
  final action = await showDialog<String>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setD) => AlertDialog(
        title: Text('${chore.title} 파티 시간'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 6,
                children: [
                  for (var w = 1; w <= 7; w++)
                    ChoiceChip(
                      label: Text(weekdayNames[w - 1]),
                      selected: weekday == w,
                      onSelected: (_) => setD(() => weekday = w),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                icon: const Icon(Icons.access_time),
                label: Text('매주 ${weekdayNames[weekday - 1]}요일 ${time.format(d)}'),
                onPressed: () async {
                  final t = await showTimePicker(context: d, initialTime: time);
                  if (t != null) setD(() => time = t);
                },
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                initialValue: remind,
                decoration: const InputDecoration(labelText: '알림'),
                items: [
                  for (final m in const [10, 30, 60]) DropdownMenuItem(value: m, child: Text('$m분 전')),
                ],
                onChanged: (v) => setD(() => remind = v ?? 30),
              ),
            ],
          ),
        ),
        actions: [
          if (old != null) TextButton(onPressed: () => Navigator.pop(d, 'delete'), child: const Text('파티 없애기')),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(d, 'save'), child: const Text('저장')),
        ],
      ),
    ),
  );
  if (action == 'delete' && old != null) {
    store.deleteSchedule(old);
  } else if (action == 'save') {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final first = today.add(Duration(days: (weekday - today.weekday + 7) % 7));
    store.upsertSchedule(Schedule(
      id: 'party-${chore.id}',
      title: '${chore.title} 파티',
      start: DateTime(first.year, first.month, first.day, time.hour, time.minute),
      gameId: game.id,
      repeat: const Repeat(RepeatFreq.weekly),
      memo: chore.charName == null ? '' : '캐릭터: ${chore.charName}',
      extra: {...?old?.extra, 'remind': remind},
    ));
  }
}
