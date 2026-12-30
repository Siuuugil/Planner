import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../widgets/maple_widgets.dart';
import '../widgets/undo.dart';

String _num(int? n) => n == null ? '—' : NumberFormat('#,###').format(n);

String _signed(int n) => n > 0 ? '+${_num(n)}' : _num(n);

String _day(String date) => DateFormat('M월 d일').format(DateTime.parse(date));

Color _diffColor(int? n) => (n ?? 0) > 0 ? Ui.green : Ui.subtext;

/// 환산 카드: 직접 적은 점수와 환산주스탯 링크.
/// 사이트에는 자동으로 접속하지 않는다 (약관 제15조). 링크로 열고, 돌아왔을 때 사용자가 복사한 숫자만 본다.
class ScoreSection extends StatefulWidget {
  const ScoreSection(this.c, {super.key});

  final MapleCharacter c;

  @override
  State<ScoreSection> createState() => _ScoreSectionState();
}

class _ScoreSectionState extends State<ScoreSection> {
  late final AppLifecycleListener _life;

  /// 사이트를 열고 아직 안 돌아옴 — 이때 말고는 클립보드를 읽지 않는다
  bool _away = false;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _returned);
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final messenger = ScaffoldMessenger.of(context);
    var ok = false;
    _away = true;
    try {
      ok = await launchUrl(
        Uri.https('maplescouter.com', '/ko/info', {'name': widget.c.name}),
        mode: LaunchMode.inAppBrowserView,
      );
    } catch (_) {}
    if (ok) return;
    _away = false;
    messenger.showSnackBar(const SnackBar(content: Text('환산주스탯을 열지 못했어요')));
  }

  Future<void> _returned() async {
    if (!_away) return;
    _away = false;
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {
      // 웹처럼 클립보드를 못 읽는 곳은 직접 적기로
    }
    if (!mounted) return;
    final n = MapleScore.parse(text);
    final last = widget.c.scores.lastOrNull;
    // 이미 적어 둔 숫자가 클립보드에 남아 있는 것이면 다시 묻지 않는다
    if (n == null || n == last?.score || n == last?.hexa) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: const Text('본 점수를 적어 둘까요?'),
          persist: false,
          action: SnackBarAction(label: '적기', onPressed: _write),
        ));
      return;
    }
    final hexa = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PasteSheet(widget.c, n),
    );
    if (hexa != null) _save(score: hexa ? null : n, hexa: hexa ? n : null);
  }

  Future<void> _write() async {
    if (!mounted) return;
    final r = await showModalBottomSheet<(int?, int?)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _WriteSheet(widget.c),
    );
    if (r != null) _save(score: r.$1, hexa: r.$2);
  }

  void _save({int? score, int? hexa}) {
    if (!mounted) return;
    final store = StoreScope.read(context);
    runWithUndo(store, '환산을 적었어요', () {
      // 시트가 떠 있는 사이 갱신·동기화로 바뀌었을 수 있어 지금 캐릭터에 적는다
      store.characterById(widget.c.id)?.putScore(MapleService.kstDate(DateTime.now()), score: score, hexa: hexa);
      store.commit();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final last = c.scores.lastOrNull;
    final before = c.scores.length < 2 ? null : c.scores[c.scores.length - 2];
    final diff = last?.score == null || before?.score == null ? null : last!.score! - before!.score!;
    MiniStat mini(String v, String l) => MiniStat(value: v, label: l, bg: Ui.soft, fg: Ui.text, sub: Ui.subtext);
    return AppSection(
      title: '환산',
      trailing: last == null ? null : Text('${_day(last.date)}에 적음'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (last == null) ...[
          const Text('아직 적은 환산이 없어요', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('환산주스탯에서 점수를 보고 적어 두면, 다음부터 얼마나 올랐는지 보여 줘요.',
              style: TextStyle(fontSize: 13.5, height: 1.5, color: Ui.subtext)),
        ] else ...[
          _BigScore(_num(last.score), diff == null ? '첫 기록' : '지난 기록보다 ${_signed(diff)}', _diffColor(diff)),
          const SizedBox(height: 10),
          Row(children: [
            mini(_num(last.hexa), '헥사환산'),
            const SizedBox(width: 8),
            mini(c.combatPower == null ? '—' : koreanNumber(c.combatPower!), '전투력'),
          ]),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton(
              onPressed: _open,
              child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Flexible(child: Text('환산주스탯에서 보기', maxLines: 1, overflow: TextOverflow.ellipsis)),
                SizedBox(width: 8),
                Icon(Icons.open_in_new, size: 18),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(76, 48)),
            onPressed: _write,
            child: const Text('적기'),
          ),
        ]),
      ]),
    );
  }
}

/// 큰 점수 + 오른쪽 작은 차이
class _BigScore extends StatelessWidget {
  const _BigScore(this.value, this.note, this.color);

  final String value, note;
  final Color color;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(value,
              style: const TextStyle(
                  fontSize: 34, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -1, fontFeatures: Ui.tabular)),
          Text(note,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color, fontFeatures: Ui.tabular)),
        ],
      );
}

/// 시트 틀: 내용 + 아래 [취소] [저장]
class _SheetBody extends StatelessWidget {
  const _SheetBody({required this.children, required this.cancel, required this.onSave});

  final List<Widget> children;
  final String cancel;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            ...children,
            const SizedBox(height: 16),
            Row(children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size(96, 48)),
                onPressed: () => Navigator.pop(context),
                child: Text(cancel),
              ),
              const SizedBox(width: 8),
              Expanded(child: FilledButton(onPressed: onSave, child: const Text('저장'))),
            ]),
          ]),
        ),
      );
}

/// 복사하고 돌아왔을 때: 환산인지 헥사환산인지 고르고 저장 (true = 헥사환산)
class _PasteSheet extends StatefulWidget {
  const _PasteSheet(this.c, this.value);

  final MapleCharacter c;
  final int value;

  @override
  State<_PasteSheet> createState() => _PasteSheetState();
}

class _PasteSheetState extends State<_PasteSheet> {
  late bool _hexa = widget.c.looksHexa(widget.value);

  @override
  Widget build(BuildContext context) {
    final s = widget.c.scores.lastOrNull;
    final old = _hexa ? s?.hexa : s?.score;
    final diff = old == null ? null : widget.value - old;
    return _SheetBody(
      cancel: '안 적기',
      onSave: () => Navigator.pop(context, _hexa),
      children: [
        Text('방금 복사한 점수예요', style: TextStyle(fontSize: 13.5, color: Ui.subtext)),
        _BigScore(_num(widget.value), diff == null ? '첫 기록' : '적어 둔 점수보다 ${_signed(diff)}', _diffColor(diff)),
        const SizedBox(height: 14),
        SegTabs<bool>(
            items: const [(false, '환산'), (true, '헥사환산')], value: _hexa, onChanged: (v) => setState(() => _hexa = v)),
      ],
    );
  }
}

/// 직접 적기 (환산, 헥사환산)
class _WriteSheet extends StatefulWidget {
  const _WriteSheet(this.c);

  final MapleCharacter c;

  @override
  State<_WriteSheet> createState() => _WriteSheetState();
}

class _WriteSheetState extends State<_WriteSheet> {
  final _score = TextEditingController(), _hexa = TextEditingController();

  @override
  void dispose() {
    _score.dispose();
    _hexa.dispose();
    super.dispose();
  }

  Widget _field(String label, TextEditingController t, {bool focus = false}) => Expanded(
        child: TextField(
          controller: t,
          autofocus: focus,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[0-9,]')), LengthLimitingTextInputFormatter(7)],
          decoration: InputDecoration(labelText: label),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, fontFeatures: Ui.tabular),
          onChanged: (_) => setState(() {}),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final a = MapleScore.parse(_score.text), b = MapleScore.parse(_hexa.text);
    // 적다 만 칸이 있으면 조용히 버리지 않고 저장을 막는다
    final bad = (a == null && _score.text.isNotEmpty) || (b == null && _hexa.text.isNotEmpty);
    final all = widget.c.scores;
    return _SheetBody(
      cancel: '취소',
      onSave: bad || (a == null && b == null) ? null : () => Navigator.pop(context, (a, b)),
      children: [
        Text('환산 적기', style: Ui.title(20)),
        const SizedBox(height: 2),
        Text('${widget.c.name} · 오늘 날짜로 남아요', style: TextStyle(fontSize: 13.5, color: Ui.subtext)),
        const SizedBox(height: 14),
        Row(children: [
          _field('환산', _score, focus: true),
          const SizedBox(width: 10),
          _field('헥사환산 (선택)', _hexa),
        ]),
        if (all.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('지난 기록', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Ui.subtext)),
          for (var i = all.length - 1; i >= 0 && i >= all.length - 3; i--) _row(all[i], i == 0 ? null : all[i - 1]),
        ],
      ],
    );
  }

  Widget _row(MapleScore s, MapleScore? before) {
    final diff = s.score == null || before?.score == null ? null : s.score! - before!.score!;
    return SizedBox(
      height: 44,
      child: Row(children: [
        Expanded(child: Text(_day(s.date), style: TextStyle(fontSize: 14, color: Ui.subtext))),
        Text(_num(s.score), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, fontFeatures: Ui.tabular)),
        SizedBox(
          width: 78,
          child: Text(diff == null ? '' : _signed(diff),
              textAlign: TextAlign.right,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: _diffColor(diff), fontFeatures: Ui.tabular)),
        ),
      ]),
    );
  }
}

/// 환산만 따로 (다음 벽 카드에서)
class ScorePage extends StatelessWidget {
  const ScorePage({super.key, required this.charId});

  final String charId;

  @override
  Widget build(BuildContext context) {
    final c = StoreScope.of(context).characterById(charId);
    return AppScaffold(
      title: '환산 적기',
      body: c == null ? const SizedBox() : ListView(padding: const EdgeInsets.only(top: 8, bottom: 32), children: [ScoreSection(c)]),
    );
  }
}
