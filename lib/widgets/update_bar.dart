import 'package:flutter/material.dart';

import '../data/phone_update.dart';
import '../ui/kit.dart';

/// 폰: 새 버전이 있을 때만 아래 입력창 위에 뜨는 줄. 여기서 받기부터 설치 화면까지 끝난다
class UpdateBar extends StatelessWidget {
  const UpdateBar({super.key, this.update, this.margin = const EdgeInsets.fromLTRB(12, 6, 12, 0)});

  final PhoneUpdate? update;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    if (update == null && !PhoneUpdate.supported) return const SizedBox.shrink();
    final u = update ?? PhoneUpdate.instance;
    return ListenableBuilder(
      listenable: u,
      builder: (context, _) => !u.showBar
          ? const SizedBox.shrink()
          : Padding(
              padding: margin,
              child: Material(
                color: Ui.accentSoft,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  child: UpdateSteps(u, closable: true),
                ),
              ),
            ),
    );
  }
}

/// 단계마다 할 말과 단추 (아래 줄·설정이 같이 씀)
class UpdateSteps extends StatelessWidget {
  const UpdateSteps(this.u, {super.key, this.closable = false});

  final PhoneUpdate u;
  final bool closable;

  @override
  Widget build(BuildContext context) {
    final (title, sub) = switch (u.stage) {
      UpdateStage.idle => ('새 버전이 나왔어요', '여기서 바로 받아 설치해요'),
      UpdateStage.downloading => ('받는 중 ${u.percent}%', '앱을 켜 두면 끝나고 설치 화면이 떠요'),
      UpdateStage.permission => ('처음 한 번만 허용해 주세요', '마이플래너를 켜고 돌아오면 이어서 설치해요'),
      UpdateStage.ready => ('받아 뒀어요', '설치를 누르면 앱이 닫혀요. 다시 열어 주세요'),
      UpdateStage.failed => ('업데이트하지 못했어요', u.status ?? ''),
    };
    final (label, act) = switch (u.stage) {
      UpdateStage.idle => ('업데이트', u.install),
      UpdateStage.downloading => ('', null),
      UpdateStage.permission => ('허용하러 가기', u.openSettings),
      UpdateStage.ready => ('설치', u.install),
      UpdateStage.failed => ('다시', u.install),
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Icon(Icons.system_update_rounded, size: 20, color: Ui.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: Ui.text, fontFeatures: Ui.tabular)),
              Text(sub, style: TextStyle(fontSize: 12.5, color: Ui.subtext)),
            ]),
          ),
          if (act != null) ...[
            const SizedBox(width: 8),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: act, child: Text(label)),
          ],
          if (closable && u.stage != UpdateStage.downloading)
            IconButton(tooltip: '나중에', icon: Icon(Icons.close_rounded, size: 20, color: Ui.subtext), onPressed: u.later),
        ]),
        if (u.stage == UpdateStage.downloading)
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 6, 4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                  value: u.percent == 0 ? null : u.percent / 100, minHeight: 6, color: Ui.accent, backgroundColor: Ui.line),
            ),
          ),
        if (u.stage == UpdateStage.failed)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: u.openBrowser, child: const Text('계속 안 되면 브라우저로 받기')),
          ),
      ],
    );
  }
}
