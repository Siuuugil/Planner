import 'package:flutter/material.dart';

/// 메이플 탭 시안의 선 아이콘 (24×24 칸에 둥근 끝 선)
enum LineShape { check, chevron, back, chart }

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
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.shape != shape || old.color != color;
}
