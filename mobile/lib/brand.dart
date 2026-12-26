// Ammarc brand (Ammarc_Brand_Guidelines.pdf): four inks, three type roles, and "The Snap" mark rebuilt as
// clean vector paths. Copper = actions and selection; graphite = structure and text; aluminium grey =
// metadata and inactive; warm paper = the surface. No gradients, glow, chrome or shadows on the mark.
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

// ---------- the four inks ----------
// Light ("paper") is the main look. Dark ("night shift") swaps the surface and the ink: copper and aluminium grey
// stay the same, so every screen keeps the brand. Set [darkMode] before the app rebuilds (AppState.setDark).
bool darkMode = false;
Color _pick(int light, int dark) => Color(darkMode ? dark : light);

const copper = Color(0xFFE8743A);
const aluminiumGrey = Color(0xFFA9B0B8);
Color get graphite => _pick(0xFF16191D, 0xFFF1EBDD); // the ink: text, structure
Color get warmPaper => _pick(0xFFF4EEDF, 0xFF14171B); // the surface

// Flat graphite and paper tints (allowed by the guidelines), for surfaces and lines.
Color get paperDeep => _pick(0xFFEDE5D2, 0xFF1F2328); // a step deeper than paper: bubbles, fields, the shelf
Color get paperRaised => _pick(0xFFFBF8F0, 0xFF1B1F24); // floating cards and bars over the paper
Color get paperLine => _pick(0xFFE2D8C2, 0xFF2F353C); // hairlines and dividers
Color get graphiteSoft => _pick(0xFF5A5F66, 0xFFA3A9B0); // secondary text (passes contrast at 14 px+)
Color get copperTint => _pick(0xFFFDF0E7, 0xFF2E221A); // selected rows, soft copper wash
// The Workshop's engineering paper.
Color get gridMinor => _pick(0xFFE9E0CB, 0xFF1E2329);
Color get gridMajor => _pick(0xFFDDD1B6, 0xFF29303A);
Color get gridFrame => _pick(0xFFC9BB9C, 0xFF3B434D);

// ---------- type: Space Grotesk (display), Inter (interface), JetBrains Mono (technical values) ----------
const fontDisplay = 'Space Grotesk';
const fontUi = 'Inter';
const fontMono = 'JetBrains Mono';
const _arabicFallback = ['IBM Plex Sans Arabic'];

/// The variable fonts take their weight from the 'wght' axis.
TextStyle display(double size, {double weight = 700, Color? color}) => TextStyle(
      fontFamily: fontDisplay,
      fontFamilyFallback: _arabicFallback,
      fontSize: size,
      fontVariations: [FontVariation('wght', weight)],
      fontWeight: weight >= 600 ? FontWeight.w700 : FontWeight.w500,
      letterSpacing: size >= 22 ? -0.02 * size : 0,
      height: 1.15,
      color: color ?? graphite,
    );

TextStyle ui(double size, {double weight = 400, Color? color, double height = 1.45}) => TextStyle(
      fontFamily: fontUi,
      fontFamilyFallback: _arabicFallback,
      fontSize: size,
      fontVariations: [FontVariation('wght', weight)],
      fontWeight: weight >= 600 ? FontWeight.w600 : (weight >= 500 ? FontWeight.w500 : FontWeight.w400),
      height: height,
      color: color ?? graphite,
    );

TextStyle mono(double size, {double weight = 500, Color? color}) => TextStyle(
      fontFamily: fontMono,
      fontFamilyFallback: _arabicFallback,
      fontSize: size,
      fontVariations: [FontVariation('wght', weight)],
      color: color ?? graphite,
    );

ThemeData brandTheme() => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: copper, brightness: darkMode ? Brightness.dark : Brightness.light, primary: copper, onPrimary: Colors.white, secondary: graphite, surface: warmPaper, onSurface: graphite),
      scaffoldBackgroundColor: warmPaper,
      fontFamily: fontUi,
      fontFamilyFallback: _arabicFallback,
      snackBarTheme: SnackBarThemeData(backgroundColor: graphite, contentTextStyle: TextStyle(color: warmPaper)),
      canvasColor: warmPaper,
      drawerTheme: DrawerThemeData(backgroundColor: paperRaised),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: paperRaised, surfaceTintColor: Colors.transparent),
      dialogTheme: DialogThemeData(backgroundColor: paperRaised, surfaceTintColor: Colors.transparent, titleTextStyle: display(20, weight: 650)),
      iconTheme: IconThemeData(color: graphite),
      dividerColor: paperLine,
      // One motion language for every page: iPhone keeps its native slide and swipe-back; Android fades forward.
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      }),
    );

// ---------- The Snap: brackets frame a copper loop around a solid isometric cube ----------

enum SnapVariant { primary, dark, mono }

/// The approved mark as one fixed composition. [tile] draws the rounded app-icon tile behind it.
class SnapMark extends StatelessWidget {
  const SnapMark({super.key, this.size = 32, this.variant = SnapVariant.primary, this.tile = false});
  final double size;
  final SnapVariant variant;
  final bool tile;
  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CustomPaint(painter: SnapPainter(variant: variant, tile: tile)));
}

class SnapPainter extends CustomPainter {
  SnapPainter({this.variant = SnapVariant.primary, this.tile = false});
  final SnapVariant variant;
  final bool tile;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    canvas.save();
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    canvas.scale(s / 100); // design on a 100-unit square

    final dark = variant == SnapVariant.dark, mono = variant == SnapVariant.mono;
    if (tile) {
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 100, 100), const Radius.circular(22)), Paint()..color = dark ? graphite : warmPaper);
    }
    final pad = tile ? 15.0 : 6.0; // clear space inside the tile
    final inner = Rect.fromLTRB(pad, pad, 100 - pad, 100 - pad);
    final unit = inner.width / 100;

    // 1. Four equal corner brackets.
    final bracket = Paint()
      ..color = mono ? graphite : (dark ? warmPaper : graphite)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.6 * unit
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final arm = 14 * unit, r = 4.5 * unit, inset = 4 * unit;
    final b = inner.deflate(inset);
    for (final (corner, dx, dy) in [(b.topLeft, 1.0, 1.0), (b.topRight, -1.0, 1.0), (b.bottomRight, -1.0, -1.0), (b.bottomLeft, 1.0, -1.0)]) {
      canvas.drawPath(
        Path()
          ..moveTo(corner.dx, corner.dy + dy * arm)
          ..lineTo(corner.dx, corner.dy + dy * r)
          ..quadraticBezierTo(corner.dx, corner.dy, corner.dx + dx * r, corner.dy)
          ..lineTo(corner.dx + dx * arm, corner.dy),
        bracket,
      );
    }

    // 2. The copper loop: a hand-drawn, slightly irregular ring, thick on the left, tapering into a flick
    //    past its start at the top right — intentional, not messy.
    final c = inner.center;
    final loop = Paint()..color = mono ? graphite : copper;
    final rx = 32 * unit, ry = 26.5 * unit, tilt = -0.36;
    Offset at(double t, double grow) {
      final x = (rx + grow) * math.cos(t), y = (ry + grow) * math.sin(t);
      return c + Offset(x * math.cos(tilt) - y * math.sin(tilt), x * math.sin(tilt) + y * math.cos(tilt));
    }

    const start = -0.55, sweep = 2 * math.pi + 0.9; // a little more than once round
    const n = 90;
    final outer = <Offset>[], innerPts = <Offset>[];
    for (var i = 0; i <= n; i++) {
      final k = i / n;
      final t = start + sweep * k;
      // Width: swells on the left, thins near the ends; a gentle wobble keeps it hand-made.
      final taper = math.sin(math.pi * math.min(1, k * 1.15)).clamp(0.0, 1.0);
      final w = (6.2 + 3.4 * (0.5 - 0.5 * math.cos(t - math.pi)) + 0.7 * math.sin(7 * t)) * unit * (0.3 + 0.7 * taper);
      final drift = k > 0.86 ? (k - 0.86) * 42 * unit : 0.0; // the flick lifts away
      outer.add(at(t, w / 2 + drift));
      innerPts.add(at(t, -w / 2 + drift));
    }
    canvas.drawPath(Path()..addPolygon([...outer, ...innerPts.reversed], true), loop);

    // 3. The cube: three flat faces in graphite tints, centred inside the loop.
    final e = 20.5 * unit;
    final top = c + Offset(0, -e * 0.95);
    final mid = c + Offset(0, -e * 0.05);
    final left = c + Offset(-e * 0.87, -e * 0.5);
    final right = c + Offset(e * 0.87, -e * 0.5);
    final down = Offset(0, e * 0.95);
    final faceTop = mono ? const Color(0xFF8A8F96) : const Color(0xFF8E939A);
    final faceLeft = mono ? const Color(0xFF4B4F55) : const Color(0xFF55595F);
    final faceRight = mono ? graphite : const Color(0xFF26292E);
    canvas.drawPath(Path()..addPolygon([top, right, mid, left], true), Paint()..color = faceTop);
    canvas.drawPath(Path()..addPolygon([left, mid, mid + down, left + down], true), Paint()..color = faceLeft);
    canvas.drawPath(Path()..addPolygon([mid, right, right + down, mid + down], true), Paint()..color = faceRight);
    canvas.restore();
  }

  @override
  bool shouldRepaint(SnapPainter old) => old.variant != variant || old.tile != tile;
}

/// "AMMARC" set in Space Grotesk next to the mark.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 18, this.markOnly = false});
  final double size;
  final bool markOnly;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
        SnapMark(size: size * 1.7),
        if (!markOnly) SizedBox(width: size * 0.4),
        if (!markOnly) Text('Ammarc', style: display(size, weight: 700)),
      ]);
}
