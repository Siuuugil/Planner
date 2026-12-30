import 'package:flutter/material.dart';

/// 메이플 탭 시안의 선 아이콘 (24×24 칸에 둥근 끝 선)
enum LineShape { check, chevron, back, chart, arrow, refresh, home, calendar, list, leaf }

class LineIcon extends StatelessWidget {
  const LineIcon(this.shape, {super.key, required this.size, required this.color});

  final LineShape shape;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _LinePainter(shape, color));
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.shape, this.color);

  final LineShape shape;
  final Color color;

  /// (선 굵기, 꺾은선들)
  static const _paths = <LineShape, (double, List<List<Offset>>)>{
    LineShape.check: (2.8, [[Offset(5, 12.5), Offset(9.5, 17), Offset(19, 7.5)]]),
    LineShape.chevron: (2, [[Offset(9, 5), Offset(16, 12), Offset(9, 19)]]),
    LineShape.back: (2, [[Offset(15, 5), Offset(8, 12), Offset(15, 19)]]),
    LineShape.home: (1.8, [
      [Offset(4, 10.5), Offset(12, 4), Offset(20, 10.5), Offset(20, 21), Offset(14.5, 21), Offset(14.5, 15), Offset(9.5, 15), Offset(9.5, 21), Offset(4, 21), Offset(4, 10.5)],
    ]),
    LineShape.calendar: (1.8, [
      [Offset(3.5, 10), Offset(20.5, 10)],
      [Offset(8, 3), Offset(8, 7)],
      [Offset(16, 3), Offset(16, 7)],
    ]),
    LineShape.list: (1.8, [
      [Offset(4, 6.5), Offset(5.6, 8.1), Offset(8.5, 5)],
      [Offset(4, 13.5), Offset(5.6, 15.1), Offset(8.5, 12)],
      [Offset(11.5, 7), Offset(20, 7)],
      [Offset(11.5, 14), Offset(20, 14)],
      [Offset(11.5, 19.5), Offset(20, 19.5)],
      [Offset(5, 19.5), Offset(7, 19.5)],
    ]),
    LineShape.leaf: (1.6, [
      [
        Offset(12, 3), Offset(13.8, 6.6), Offset(17, 5.4), Offset(16.4, 9), Offset(20, 9.9), Offset(17.4, 12.5), //
        Offset(19.4, 14.7), Offset(15.6, 15.2), Offset(16, 18.5), Offset(12.8, 16.9), Offset(12, 21), Offset(11.2, 16.9),
        Offset(8, 18.5), Offset(8.4, 15.2), Offset(4.6, 14.7), Offset(6.6, 12.5), Offset(4, 9.9), Offset(7.6, 9),
        Offset(7, 5.4), Offset(10.2, 6.6), Offset(12, 3),
      ],
    ]),
    LineShape.arrow: (2.2, [
      [Offset(4, 12), Offset(19, 12)],
      [Offset(13, 6), Offset(19, 12), Offset(13, 18)],
    ]),
    LineShape.refresh: (1.8, [
      [Offset(19.5, 4.5), Offset(19.5, 8.5), Offset(15.5, 8.5)],
    ]),
    LineShape.chart: (1.8, [
      [Offset(4, 20), Offset(20, 20)],
      [Offset(7, 16), Offset(7, 11)],
      [Offset(12, 16), Offset(12, 7)],
      [Offset(17, 16), Offset(17, 8)],
    ]),
  };

  @override
  void paint(Canvas canvas, Size size) {
    final (width, lines) = _paths[shape]!;
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final l in lines) {
      canvas.drawPath(Path()..addPolygon(l, false), paint);
    }
    if (shape == LineShape.calendar) {
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(3.5, 5, 17, 15.5), const Radius.circular(3)), paint);
    }
    if (shape == LineShape.refresh) {
      // (12,12) 둘레 7.5 원: 오른쪽에서 아래로 돌아 오른쪽 위까지
      canvas.drawArc(Rect.fromCircle(center: const Offset(12, 12), radius: 7.5), 0, 5.5, false, paint);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.shape != shape || old.color != color;
}
