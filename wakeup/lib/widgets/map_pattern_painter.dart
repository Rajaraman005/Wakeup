import 'dart:math';
import 'package:flutter/material.dart';

class MapPatternPainter extends CustomPainter {
  MapPatternPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    // Draw some random map-like intersecting lines
    // To make it look like street grids
    final random = Random(42); // Fixed seed for consistent pattern

    int numLines = 30;
    for (int i = 0; i < numLines; i++) {
      // Horizontal-ish lines
      double startY = random.nextDouble() * size.height;
      double endY = startY + (random.nextDouble() - 0.5) * 100;
      canvas.drawLine(Offset(0, startY), Offset(size.width, endY), paint);

      // Vertical-ish lines
      double startX = random.nextDouble() * size.width;
      double endX = startX + (random.nextDouble() - 0.5) * 100;
      canvas.drawLine(Offset(startX, 0), Offset(endX, size.height), paint);
    }
    
    // Draw some block shapes
    for (int i = 0; i < 15; i++) {
      double x = random.nextDouble() * size.width;
      double y = random.nextDouble() * size.height;
      double w = 20 + random.nextDouble() * 60;
      double h = 20 + random.nextDouble() * 60;
      canvas.drawRect(Rect.fromLTWH(x, y, w, h), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
