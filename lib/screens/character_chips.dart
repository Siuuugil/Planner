import 'dart:math' show max;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../ui/maple_kit.dart';
import '../widgets/undo.dart';
import 'character_off.dart';
import 'character_screen.dart';
import 'maple_stats_screen.dart';

/// 캐릭터 칩 가로줄. 꾹 눌러 끌면 자리 옮기기, 우클릭하면 메뉴
class CharacterChips extends StatelessWidget {
  const CharacterChips({super.key, required this.chars, required this.selected, required this.onChanged, this.bleed = 16});

  final List<MapleCharacter> chars;
  final String selected;
  final ValueChanged<String> onChanged;

  /// 바깥 화면의 양옆 여백 (그만큼 끝까지 밀린다)
  final double bleed;

  Future<void> _menu(BuildContext context, MapleCharacter c, Offset at) async {
    final maple = MapleScope.of(context);
    final area = Overlay.of(context).context.findRenderObject()! as RenderBox;
    PopupMenuItem<String> item(String v, IconData icon, String text, {Color? color, bool enabled = true}) => PopupMenuItem(
          value: v,
          enabled: enabled,
          height: 44,
          child: Row(children: [
            Icon(icon, size: 20, color: color ?? Ui.subtext),
            const SizedBox(width: 12),
            Text(text, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: enabled ? color ?? Ui.text : Ui.subtext)),
          ]),
        );
    final v = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(at & Size.zero, Offset.zero & area.size),
      color: Ui.card,
      surfaceTintColor: Colors.transparent,
      constraints: const BoxConstraints(minWidth: 190),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: Ui.line)),
      items: [
        item('info', Icons.person_outline, '캐릭터 정보'),
        item('stats', Icons.bar_chart_rounded, '통계 보기', enabled: !c.isOff),
        item('refresh', Icons.refresh, '지금 갱신', enabled: maple != null && maple.hasKey && !maple.busy.contains(c.id)),
        item('off', c.isOff ? Icons.play_arrow_rounded : Icons.pause_rounded, c.isOff ? '다시 켜기' : '잠시 비활성화'),
        const PopupMenuDivider(),
        item('delete', Icons.delete_outline, '캐릭터 삭제', color: Ui.red),
      ],
    );
    if (v == null || !context.mounted) return;
    switch (v) {
      case 'info':
        Navigator.push(context, MaterialPageRoute(builder: (_) => CharacterScreen(characterId: c.id)));
      case 'stats':
        Navigator.push(context, MaterialPageRoute(builder: (_) => MapleStatsScreen(who: c.name)));
      case 'refresh':
        runNexon(context, () => maple!.refresh(c));
      case 'off':
        setCharacterOff(context, c, !c.isOff);
      case 'delete':
        confirmDeleteCharacter(context, c);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maple = MapleScope.of(context);
    final cols = {for (final k in charCols(chars)) k.char!.id: k};
    Widget chip(MapleCharacter c) => Semantics(
          button: true,
          selected: c.id == selected,
          child: Material(
            color: Ui.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: c.id == selected ? Ui.text : Ui.card, width: 1.5),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => onChanged(c.id),
              onSecondaryTapUp: (e) => _menu(context, c, e.globalPosition),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(7.5, 7.5, 15.5, 7.5),
                child: Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
                  Opacity(opacity: c.isOff ? 0.4 : 1, child: CharMark(cols[c.id]!, size: 42, radius: 13, font: 18)),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c.name, style: mapleText(14.5, FontWeight.w700, c.isOff ? Ui.subtext : Ui.text)),
                      Text(c.isOff ? '비활성화' : 'Lv.${c.level} · ${c.world}', style: mapleText(12, FontWeight.w600, Ui.subtext)),
                    ],
                  ),
                  if (maple?.busy.contains(c.id) ?? false)
                    const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                ]),
              ),
            ),
          ),
        );

    // 화면 끝까지 밀리게: 바깥 여백(bleed)만큼 양옆으로 넘어가서 그린다
    // 글자를 크게 쓰는 폰에서는 칩도 같이 커진다
    final double tall = 57 + max(0, MediaQuery.textScalerOf(context).scale(40) - 40);
    return LayoutBuilder(
      builder: (context, box) => SizedBox(
        height: tall + 4,
        child: OverflowBox(
        maxWidth: box.maxWidth + bleed * 2,
        minHeight: tall,
        maxHeight: tall,
        alignment: Alignment.topCenter,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
          child: ReorderableListView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: bleed),
            buildDefaultDragHandles: false,
            // 들어 올린 칩: 살짝 커지고 그림자
            proxyDecorator: (child, _, anim) => AnimatedBuilder(
              animation: anim,
              builder: (_, _) => Transform.scale(
                scale: 1 + 0.04 * anim.value,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18 * anim.value), blurRadius: 14, offset: const Offset(0, 5))],
                  ),
                  child: child,
                ),
              ),
            ),
            onReorderItem: (from, to) {
              final store = StoreScope.read(context);
              if (from != to) runWithUndo(store, '캐릭터 순서 바꿈', () => store.moveCharacter(from, to));
            },
            children: [
              for (final (i, c) in chars.indexed)
                ReorderableDelayedDragStartListener(
                  key: ValueKey(c.id),
                  index: i,
                  child: Padding(padding: const EdgeInsets.only(right: 8), child: chip(c)),
                ),
            ],
          ),
        ),
        ),
      ),
    );
  }
}
