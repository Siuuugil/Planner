import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/capture.dart' show captureMessenger;
import '../models/game.dart' show bossIconOf, splitBossName;
import '../models/maple_character.dart';
import '../widgets/game_widgets.dart' show weekdayNames;
import '../widgets/maple_widgets.dart' show NexonImage;
import 'kit.dart';
import 'line_icon.dart';

/// 메이플 탭 시안(2026-12-30)의 공통 부품. 크기·간격·글자는 시안의 CSS 값 그대로다.

const _w5 = FontWeight.w500, _w6 = FontWeight.w600, _w7 = FontWeight.w700, _w8 = FontWeight.w800;
const _gold = Ui.questGold, _onGold = Color(0xFF1E1830);

/// 시안의 글자: 줄 높이 1.5, 자간 -0.15
TextStyle mapleText(double size, FontWeight weight, Color color, {double height = 1.5, double spacing = -0.15}) =>
    TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: spacing,
      leadingDistribution: TextLeadingDistribution.even,
      fontFeatures: Ui.tabular,
    );

/// 낱말 가운데서 줄이 바뀌지 않는 글 (한글은 원래 글자마다 줄이 바뀔 수 있어서, 글자 사이에 폭 없는 이음 글자를 넣는다)
class KeepWords extends StatelessWidget {
  const KeepWords(this.text, {super.key, required this.style, this.textAlign});

  final String text;
  final TextStyle style;
  final TextAlign? textAlign;

  /// 글 조각([TextSpan])에 쓸 때
  static String join(String text) => text.replaceAllMapped(RegExp(r'(?<=\S)(?=\S)'), (_) => '\u2060');

  @override
  Widget build(BuildContext context) => Text(
        join(text),
        semanticsLabel: text,
        textAlign: textAlign,
        style: style,
      );
}

/// 캐릭터 색 (순서대로)
const charColors = [0xFFF4C25B, 0xFFB8A6FF, 0xFF8FD0B0, 0xFFF0A58F, 0xFF9CC4F0, 0xFFE3A6D0, 0xFFC9CF7A, 0xFFD2B48C];

/// 캐릭터마다 한 글자: 첫 글자, 겹치면 끝 글자, 그것도 겹치면 가운데에서
List<String> charMarks(List<String> names) {
  final used = <String>{}, out = <String>[];
  for (final n in names) {
    final l = n.characters.toList();
    if (l.isEmpty) {
      out.add('?');
      continue;
    }
    final mark = [l.first, l.last, ...l].firstWhere((x) => !used.contains(x), orElse: () => l.first);
    used.add(mark);
    out.add(mark);
  }
  return out;
}

/// 표의 한 열. [char]가 null이면 캐릭터 없이 쓰는 '공통'
class CharCol {
  const CharCol(this.name, this.mark, this.color, this.char);

  final String name;
  final String mark;
  final Color color;
  final MapleCharacter? char;
}

List<CharCol> charCols(List<MapleCharacter> chars) {
  if (chars.isEmpty) return const [CharCol('공통', '공', Color(0xFFF4C25B), null)];
  final marks = charMarks([for (final c in chars) c.name]);
  return [
    for (final (i, c) in chars.indexed) CharCol(c.name, marks[i], Color(charColors[i % charColors.length]), c),
  ];
}

/// 초기화 시각을 말로: '오늘 밤 0시' '내일 6시' '수요일 밤 0시'
String resetLabel(DateTime reset, DateTime now) {
  final midnight = reset.hour == 0;
  // 0시는 그 전날 밤이라고 부른다
  final day = midnight ? DateTime(reset.year, reset.month, reset.day - 1) : DateTime(reset.year, reset.month, reset.day);
  final d = DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final name = d == 0 ? '오늘' : (d == 1 ? '내일' : '${weekdayNames[day.weekday - 1]}요일');
  return midnight ? '$name 밤 0시' : '$name ${reset.hour}시';
}

/// 받은 시각: 오늘이면 '20:31에 받은 자료', 아니면 '이틀 전 자료'
String receivedLabel(DateTime at, DateTime now) {
  final d = DateTime.utc(now.year, now.month, now.day).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
  return switch (d) {
    <= 0 => '${DateFormat('HH:mm').format(at)}에 받은 자료',
    1 => '어제 자료',
    2 => '이틀 전 자료',
    _ => '$d일 전 자료',
  };
}

/// 캐릭터 표시: 내 캐릭터 그림. 그림이 없거나 못 받으면 이름 글자
class CharMark extends StatelessWidget {
  const CharMark(this.col, {super.key, this.size = 30, this.radius = 10, this.font = 14});

  final CharCol col;
  final double size, radius, font;

  @override
  Widget build(BuildContext context) {
    final letter = Center(child: Text(col.mark, style: mapleText(font, _w8, _onGold)));
    final image = col.char?.image ?? '';
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: col.color, borderRadius: BorderRadius.circular(radius)),
      child: image.isEmpty ? letter : NexonImage(image, size: size, zoom: 3, fallback: letter),
    );
  }
}

/// 카드 바깥 위 제목 (왼쪽 굵게, 오른쪽 설명이나 단추)
class SectionHead extends StatelessWidget {
  const SectionHead(this.title, {super.key, this.note, this.action, this.onAction});

  final String title;
  final String? note;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        // 한 줄에 다 안 들어가면 설명이 아랫줄로 내려간다
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          children: [
            Text(title, style: mapleText(14, _w7, Ui.text)),
            if (note != null) Text(note!, style: mapleText(14, _w7, Ui.subtext)),
            if (action != null)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onAction,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                  child: Text(action!, style: mapleText(13, _w6, Ui.subtext)),
                ),
              ),
          ],
        ),
      );
}

class MapleCard extends StatelessWidget {
  const MapleCard({super.key, required this.padding, required this.children});

  final EdgeInsets padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
        color: Ui.card,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: padding,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, w) in children.indexed) ...[
              if (i > 0) Container(height: 1, color: Ui.line),
              w,
            ],
          ]),
        ),
      );
}

/// 시안의 동그라미 체크 (26, 누르는 자리 44)
class MapleCheck extends StatelessWidget {
  const MapleCheck({super.key, required this.on, required this.label, required this.onTap, this.gold = false});

  final bool on, gold;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fill = gold ? _gold : Ui.text;
    return Semantics(
      button: true,
      checked: on,
      label: label,
      child: InkResponse(
        radius: 22,
        onTap: onTap,
        child: SizedBox.square(
          dimension: 44,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? fill : fill.withValues(alpha: 0),
                border: Border.all(color: on || gold ? fill : Ui.ring, width: 2),
              ),
              child: on ? LineIcon(LineShape.check, size: 15, color: gold ? _onGold : Ui.onText) : null,
            ),
          ),
        ),
      ),
    );
  }
}

class WideButton extends StatelessWidget {
  const WideButton(this.text, {super.key, required this.onTap, this.ink = false, this.icon});

  final String text;
  final VoidCallback? onTap;
  final bool ink;
  final LineShape? icon;

  @override
  Widget build(BuildContext context) => Material(
        color: ink ? Ui.text : Ui.field,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 6, children: [
              if (icon != null) LineIcon(icon!, size: 18, color: ink ? Ui.onText : Ui.text),
              Text(text, style: mapleText(15, _w7, ink ? Ui.onText : Ui.text)),
            ]),
          ),
        ),
      );
}

class StaleBar extends StatelessWidget {
  const StaleBar({super.key, required this.at, required this.onReload});

  final DateTime at;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: Ui.accentSoft, borderRadius: BorderRadius.circular(16)),
        child: Row(spacing: 10, children: [
          Expanded(
            child: KeepWords(
              '${DateFormat('M월 d일 HH:mm').format(at)}에 받은 자료예요. 그 뒤에 한 건 빈칸으로 보일 수 있어요.',
              style: mapleText(13.5, _w5, Ui.text, height: 1.45),
            ),
          ),
          Material(
            color: Ui.card,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onReload,
              child: Container(
                height: 36,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('다시 받기', style: mapleText(13, _w7, Ui.text)),
              ),
            ),
          ),
        ]),
      );
}

/// 넥슨 자료를 쓰는 화면 맨 아래에 적는 출처 (넥슨 Open API 약관)
class NexonNote extends StatelessWidget {
  const NexonNote({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 0),
        child: Text('Data based on NEXON Open API',
            textAlign: TextAlign.center, style: mapleText(12.5, _w5, Ui.subtext)),
      );
}

/// 회색 글 + 오른쪽 꺾쇠 한 줄
class LinkRow extends StatelessWidget {
  const LinkRow(this.text, {super.key, required this.onTap, this.back = false});

  final String text;
  final VoidCallback onTap;

  /// 왼쪽에 뒤로 화살표
  final bool back;

  @override
  Widget build(BuildContext context) {
    final label = Text(text, style: mapleText(13.5, _w6, Ui.subtext));
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            mainAxisSize: back ? MainAxisSize.min : MainAxisSize.max,
            spacing: 10,
            children: back
                ? [LineIcon(LineShape.back, size: 16, color: Ui.subtext), label]
                : [Expanded(child: label), LineIcon(LineShape.chevron, size: 16, color: Ui.subtext)],
          ),
        ),
      ),
    );
  }
}

/// 시안의 시트: 폰은 아래에서, 넓은 화면은 가운데 창
Future<void> showMapleSheet(BuildContext context, WidgetBuilder builder) {
  const barrier = Color(0x6B0A0A0C);
  Widget handle(BuildContext c) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(
          child: Container(
            width: 40,
            height: 5,
            margin: const EdgeInsets.only(top: 4, bottom: 12),
            decoration: BoxDecoration(color: Ui.line, borderRadius: BorderRadius.circular(3)),
          ),
        ),
        Flexible(child: SingleChildScrollView(child: Builder(builder: builder))),
      ]);
  const padding = EdgeInsets.fromLTRB(16, 8, 16, 22);
  if (MediaQuery.sizeOf(context).width >= 720) {
    return showDialog<void>(
      context: context,
      barrierColor: barrier,
      builder: (c) => Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 460, maxHeight: MediaQuery.sizeOf(c).height * 0.84),
          child: Material(
            color: Ui.card,
            borderRadius: BorderRadius.circular(26),
            child: Padding(padding: padding, child: handle(c)),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: false,
    barrierColor: barrier,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
    builder: (c) => SafeArea(top: false, child: Padding(padding: padding, child: handle(c))),
  );
}

Widget sheetHead(String title, String small) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: mapleText(19, _w7, Ui.text)),
        const SizedBox(height: 2),
        Text(small, style: mapleText(13, _w6, Ui.subtext)),
      ]),
    );

void saySnack(String text) => captureMessenger.currentState
  ?..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));

/// 제목 줄의 44 단추
class MapleIconButton extends StatelessWidget {
  const MapleIconButton(this.shape, {super.key, required this.tooltip, required this.onTap});

  final LineShape shape;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox.square(dimension: 44, child: Center(child: LineIcon(shape, size: 22, color: Ui.text))),
        ),
      );
}

// ── 보스·스펙·일정 칸 ──

/// 시안의 메소: 10억이 넘으면 억까지만 ('143억', '4억 6,500만', '1,780만')
String wonText(num meso) {
  final m = (meso / 10000).round(), e = m ~/ 10000, r = m % 10000;
  final f = NumberFormat('#,###');
  final t = '${e > 0 ? '${f.format(e)}억' : ''}${r > 0 && e < 10 ? '${e > 0 ? ' ' : ''}${f.format(r)}만' : ''}';
  return t.isEmpty ? '0' : t;
}

/// 손익의 메소: 억은 소수 한 자리 ('118.5억', '3억', '4,250만')
String eokText(num meso) {
  if (meso.abs() < 100000000) return wonText(meso.abs());
  final t = NumberFormat('#,##0.0').format(meso.abs() / 100000000);
  return '${t.endsWith('.0') ? t.substring(0, t.length - 2) : t}억';
}

/// 'yyyy-MM-dd' → '12월 26일'
String dayText(String date) => DateFormat('M월 d일').format(DateTime.parse(date));

/// 난이도 색
const _diffColors = {
  '이지': Color(0xFF6D737C),
  '노멀': Color(0xFF1F7A80),
  '하드': Color(0xFFB53A63),
  '카오스': Color(0xFF6A4A1C),
  '익스트림': Color(0xFFA3231B),
};

/// 난이도 표
class DiffTag extends StatelessWidget {
  const DiffTag(this.difficulty, {super.key});

  final String difficulty;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
            color: _diffColors[difficulty] ?? const Color(0xFF5C6B8A), borderRadius: BorderRadius.circular(5)),
        child: Text(difficulty, maxLines: 1, softWrap: false, style: mapleText(11.5, _w7, Colors.white)),
      );
}

/// 보스 얼굴 (보라 판 위). 그림이 없는 보스는 첫 글자
class BossFace extends StatelessWidget {
  const BossFace(this.title, {super.key, this.size = 44, this.radius = 12, this.done = false, this.bg});

  /// '하드 루시드' 또는 '루시드'
  final String title;
  final double size, radius;

  /// 잡음: 흐리게 하고 금색 체크
  final bool done;
  final Color? bg;

  @override
  Widget build(BuildContext context) {
    final name = splitBossName(title).$2, icon = bossIconOf(name);
    final face = icon == null
        ? Center(child: Text(name.characters.firstOrNull ?? '', style: mapleText(16, _w8, Ui.questText)))
        : Image.asset('assets/bosses/$icon.png',
            width: size, height: size, fit: BoxFit.cover, filterQuality: FilterQuality.none);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: bg ?? Ui.quest, borderRadius: BorderRadius.circular(radius)),
      child: !done
          ? face
          : Stack(fit: StackFit.expand, children: [
              Opacity(opacity: 0.32, child: face),
              ColoredBox(color: Ui.quest.withValues(alpha: 0.42)),
              const Center(child: LineIcon(LineShape.check, size: 26, color: _gold)),
            ]),
    );
  }
}

/// 작은 회색 근거 글
class SourceText extends StatelessWidget {
  const SourceText(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(4, 10, 4, 0)});

  final String text;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: padding, child: KeepWords(text, style: mapleText(12.5, _w5, Ui.subtext)));
}

/// 카드 안 가운데 회색 글
class EmptyText extends StatelessWidget {
  const EmptyText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(16),
        child: KeepWords(text, textAlign: TextAlign.center, style: mapleText(14, FontWeight.w400, Ui.subtext)),
      );
}

/// 화면 위쪽 큰 글: [강조] 조각은 붉은 주황
class LeadText extends StatelessWidget {
  const LeadText(this.parts, {super.key, this.sub});

  /// (글, 강조)
  final List<(String, bool)> parts;
  final String? sub;

  static TextStyle get style => mapleText(20, _w8, Ui.text, height: 1.3, spacing: -0.5);

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text.rich(
          TextSpan(children: [
            for (final (t, hot) in parts)
              TextSpan(text: KeepWords.join(t), style: hot ? TextStyle(color: Ui.accent) : null),
          ]),
          style: style,
        ),
        if (sub != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: KeepWords(sub!, style: mapleText(13, _w5, Ui.subtext)),
          ),
      ]);
}

/// 폰: 뒤로 단추와 제목이 있는 밀어 넣은 화면
class MaplePage extends StatelessWidget {
  const MaplePage({super.key, required this.title, required this.children, this.maxWidth = 720});

  final String title;
  final List<Widget> children;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
                  child: Row(spacing: 4, children: [
                    MapleIconButton(LineShape.back, tooltip: '뒤로', onTap: () => Navigator.maybePop(context)),
                    Expanded(child: Text(title, style: mapleText(19, _w7, Ui.text, spacing: -0.4))),
                  ]),
                ),
                Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: children)),
              ]),
            ),
          ),
        ),
      );
}

/// 시안의 켜고 끄기 (50×30)
class MapleSwitch extends StatelessWidget {
  const MapleSwitch({super.key, required this.on, required this.label, required this.onTap});

  final bool on;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        toggled: on,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 50,
              height: 30,
              padding: const EdgeInsets.all(3),
              alignment: on ? Alignment.centerRight : Alignment.centerLeft,
              decoration: BoxDecoration(color: on ? Ui.accent : Ui.ring, borderRadius: BorderRadius.circular(15)),
              child: const SizedBox.square(
                dimension: 24,
                child: DecoratedBox(decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
              ),
            ),
          ),
        ),
      );
}
