import 'package:flutter_test/flutter_test.dart';
import 'package:game_planner/ai/quick_parse.dart';

void main() {
  final now = DateTime(2026, 11, 23, 10); // 월요일
  String d(String s) => describeQuick(parseQuickKorean(s, now)!);

  test('날짜·시간 일정', () {
    expect(d('내일 3시 회의'), '일정 · 11/24(화) 15:00 · 회의');
    expect(d('내일 오전 9시 반 치과'), '일정 · 11/24(화) 09:30 · 치과');
    expect(d('금요일 저녁 7시 친구랑 저녁'), '일정 · 11/27(금) 19:00 · 친구랑 저녁');
    expect(d('다음주 화요일 엄마 생일'), '일정 · 12/1(화) · 엄마 생일');
    expect(d('12월 3일 14:20 면접'), '일정 · 12/3(목) 14:20 · 면접');
    expect(d('오늘 밤 10시 하드 루시드 파티'), '게임 일정 · 11/23(월) 22:00 · 하드 루시드 파티');
    expect(d('내일 회의 일정 추가해 줘'), '일정 · 11/24(화) · 회의');
  });

  test('할 일', () {
    expect(d('금요일까지 보고서'), '할 일 · 11/27(금) · 보고서');
    expect(d('우유 사기'), '할 일 · 우유 사기');
    expect(d('3일 뒤까지 서류 보내기'), '할 일 · 11/26(목) · 서류 보내기');
    final it = parseQuickKorean('엄마 선물 사기', now)!;
    expect(it.work, isFalse);
  });
}
