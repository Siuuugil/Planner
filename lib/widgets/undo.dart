import 'package:flutter/material.dart';

import '../data/app_store.dart';
import '../data/capture.dart' show captureMessenger;

/// [action]을 실행하고 "되돌리기" 스낵바를 띄운다 (그 때문에 바뀐 레코드만 원래대로).
void runWithUndo(AppStore store, String message, void Function() action,
    {Duration duration = const Duration(seconds: 4)}) {
  final undo = store.undoable(action);
  captureMessenger.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message, maxLines: 2, overflow: TextOverflow.ellipsis),
      duration: duration,
      persist: false, // 버튼이 있으면 X를 누를 때까지 남는 게 기본이라 꺼 둔다
      action: SnackBarAction(label: '되돌리기', onPressed: undo),
    ));
}

/// 완료 체크: 끝낼 때만 되돌리기를 띄운다 (해제는 바로)
void checkWithUndo(AppStore store, String title, bool done, void Function() action) =>
    done ? runWithUndo(store, '‘$title’ 끝냄', action) : action();
