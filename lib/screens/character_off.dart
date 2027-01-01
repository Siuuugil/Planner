import 'package:flutter/material.dart';

import '../data/store_scope.dart';
import '../maple/maple_service.dart';
import '../models/maple_character.dart';
import '../ui/kit.dart';
import '../ui/maple_kit.dart';
import '../widgets/undo.dart';

/// 캐릭터를 잠시 끄거나 다시 켠다 (되돌리기 있음). 켜면 꺼 둔 동안 못 받은 게임 숙제를 받는다
void setCharacterOff(BuildContext context, MapleCharacter c, bool off) {
  final store = StoreScope.read(context), maple = MapleScope.of(context);
  runWithUndo(store, off ? '‘${c.name}’ 비활성화' : '‘${c.name}’ 다시 켬', () => store.setCharacterOff(c.id, off));
  if (!off) maple?.prepareChores();
}

/// '잠시 비활성화' 스위치 한 줄
class CharacterOffCard extends StatelessWidget {
  const CharacterOffCard(this.c, {super.key});

  final MapleCharacter c;

  @override
  Widget build(BuildContext context) => MapleCard(padding: const EdgeInsets.fromLTRB(16, 8, 12, 8), children: [
        Row(spacing: 12, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('잠시 비활성화', style: mapleText(14.5, FontWeight.w700, Ui.text)),
              KeepWords(
                c.isOff ? '숙제, 보스, 통계, 알림에서 빠져 있어요. 기록은 그대로 있어요.' : '켜면 숙제, 보스, 통계, 알림에서 빠져요. 기록은 지우지 않아요.',
                style: mapleText(13, FontWeight.w500, Ui.subtext),
              ),
            ]),
          ),
          MapleSwitch(on: c.isOff, label: '${c.name} 잠시 비활성화', onTap: () => setCharacterOff(context, c, !c.isOff)),
        ]),
      ]);
}
