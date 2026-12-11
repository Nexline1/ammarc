// Renders the Snap mark (lib/brand.dart) to the app-icon PNGs: run with `flutter test tool/make_icons_test.dart`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:ammarc/brand.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _png(String path, int px, SnapPainter p, {Color? bg}) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  if (bg != null) c.drawRect(Rect.fromLTWH(0, 0, px.toDouble(), px.toDouble()), Paint()..color = bg);
  p.paint(c, Size(px.toDouble(), px.toDouble()));
  final img = await rec.endRecording().toImage(px, px);
  File(path).writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
}

void main() {
  test('icons', () async {
    // Full-bleed square on warm paper (launchers round the corners themselves).
    await _png('assets/icon.png', 1024, SnapPainter(tile: true), bg: warmPaper);
    // Adaptive-icon foreground: the mark inside the safe zone, on transparent.
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..translate(1024 * 0.2, 1024 * 0.2);
    SnapPainter().paint(c, const Size(1024 * 0.6, 1024 * 0.6));
    final img = await rec.endRecording().toImage(1024, 1024);
    File('assets/icon-fg.png').writeAsBytesSync((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
  });
}
