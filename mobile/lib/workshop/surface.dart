// What surfaces are made of: small seamless textures (made once, multiplied over the lit colours), the paint and
// condition he gives a part, and the ground the build stands on.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart' show Matrix4;
import 'package:flutter/painting.dart';

import 'drawn.dart' show drawnColours;
import 'iso.dart';

enum Skin { clean, concrete, used, rust, asphalt, sand, plate }

const skinPx = 256.0;

/// How many cm one tile covers.
double skinCm(Skin s) => switch (s) { Skin.concrete || Skin.asphalt || Skin.sand => 220, Skin.plate => 60, _ => 120 };

final _skins = <Skin, ui.ImageShader>{};
ui.ImageShader skinShader(Skin s) => _skins[s] ??= () {
      final rec = ui.PictureRecorder(), rnd = math.Random(7);
      final c = Canvas(rec)..drawColor(const Color(0xFFFFFFFF), BlendMode.src);
      double any(double a, double b) => a + rnd.nextDouble() * (b - a);
      // Everything is drawn nine times, a tile apart, so the tiles meet without a seam.
      void wrap(void Function(Offset o) draw) {
        for (final dx in [-skinPx, 0.0, skinPx]) {
          for (final dy in [-skinPx, 0.0, skinPx]) {
            draw(Offset(dx, dy));
          }
        }
      }

      void spot(double r, Color col, [double blur = 0]) {
        final at = Offset(any(0, skinPx), any(0, skinPx)), p = Paint()..color = col;
        if (blur > 0) p.maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
        wrap((o) => c.drawCircle(at + o, r, p));
      }

      /// An uneven patch: a few overlapping blobs.
      void patch(double size, Color col, double blur) {
        final at = Offset(any(0, skinPx), any(0, skinPx)), p = Paint()..color = col..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);
        final path = Path()..fillType = PathFillType.nonZero;
        for (var i = 0; i < 6; i++) {
          path.addOval(Rect.fromCenter(center: at + Offset(any(-size, size), any(-size, size)) * 0.7, width: any(0.4, 1.3) * size, height: any(0.4, 1.3) * size));
        }
        wrap((o) => c.drawPath(path.shift(o), p));
      }

      void scratch(double len, Color col) {
        final a = Offset(any(0, skinPx), any(0, skinPx)), t = any(0, math.pi), b = a + Offset(math.cos(t), math.sin(t)) * len;
        wrap((o) => c.drawLine(a + o, b + o, Paint()..color = col..strokeWidth = any(0.5, 1.1)));
      }

      switch (s) {
        case Skin.clean: // the slight unevenness of rolled steel and paint
          for (var i = 0; i < 10; i++) {
            patch(any(26, 46), const Color(0x07000000), 14);
          }
          for (var i = 0; i < 160; i++) {
            spot(any(0.3, 0.6), const Color(0x0D000000));
          }
        case Skin.concrete:
          for (var i = 0; i < 14; i++) {
            spot(any(18, 44), const Color(0x06000000), 16);
          }
          for (var i = 0; i < 700; i++) {
            spot(any(0.4, 1.0), Color(i.isEven ? 0x0D000000 : 0x07000000)); // faint: the floor stays behind the build
          }
        case Skin.used: // dust, grease and knocks
          for (var i = 0; i < 12; i++) {
            patch(any(20, 40), const Color(0x223A2E1C), 9);
          }
          for (var i = 0; i < 9; i++) {
            patch(any(5, 12), const Color(0x3A241C12), 3);
          }
          for (var i = 0; i < 60; i++) {
            scratch(any(5, 26), const Color(0x30201A12));
          }
          for (var i = 0; i < 260; i++) {
            spot(any(0.4, 1.3), const Color(0x38241C12));
          }
        case Skin.rust:
          c.drawColor(const Color(0xFFE2C6AC), BlendMode.src);
          for (var i = 0; i < 16; i++) {
            patch(any(18, 38), const Color(0x8CB4622A), 5);
          }
          for (var i = 0; i < 18; i++) {
            patch(any(6, 16), const Color(0xA0803A16), 2.5);
          }
          for (var i = 0; i < 420; i++) {
            spot(any(0.5, 1.9), Color(i % 3 == 0 ? 0x66FFD9A8 : 0x77642A10));
          }
        case Skin.asphalt:
          for (var i = 0; i < 1500; i++) {
            spot(any(0.5, 1.4), Color(i.isEven ? 0x1C000000 : 0x10000000));
          }
          for (var i = 0; i < 8; i++) {
            patch(any(30, 50), const Color(0x05000000), 16); // faint: a strong patch shows the tile repeating
          }
        case Skin.sand:
          for (var i = 0; i < 1100; i++) {
            spot(any(0.4, 1.0), const Color(0x1E5A3C14));
          }
          for (var i = 0; i < 14; i++) {
            patch(any(20, 40), const Color(0x0E5A3C14), 12);
          }
        case Skin.plate: // raised lozenges, two ways
          const n = 8, d = skinPx / n;
          for (var i = 0; i < n; i++) {
            for (var j = 0; j < n; j++) {
              c.save();
              c.translate((i + 0.5) * d, (j + 0.5) * d);
              c.rotate((i + j).isEven ? math.pi / 4 : -math.pi / 4);
              c.drawOval(Rect.fromCenter(center: const Offset(1.4, 1.6), width: d * 0.78, height: d * 0.24), Paint()..color = const Color(0x55000000));
              c.drawOval(Rect.fromCenter(center: Offset.zero, width: d * 0.78, height: d * 0.22), Paint()..color = const Color(0xFFFFFFFF));
              c.drawOval(Rect.fromCenter(center: Offset.zero, width: d * 0.78, height: d * 0.22), Paint()..color = const Color(0x26000000)..style = PaintingStyle.stroke);
              c.restore();
            }
          }
      }
      final pic = rec.endRecording(), im = pic.toImageSync(skinPx.toInt(), skinPx.toInt());
      return ui.ImageShader(im, TileMode.repeated, TileMode.repeated, Matrix4.identity().storage, filterQuality: FilterQuality.medium);
    }();

/// A point on a face as a place on its texture: seen straight on, along whichever axis the face mostly faces.
Offset skinUv(V3 p, V3 n, Skin s) {
  final x = n.x.abs(), y = n.y.abs(), z = n.z.abs();
  return (y >= x && y >= z ? Offset(p.x, p.z) : x >= z ? Offset(p.z, p.y) : Offset(p.x, p.y)) * (skinPx / skinCm(s));
}

// ---------- the paint and condition he gives a part ----------
const wears = ['used', 'rust'];

double _area(Face f) {
  var n = V3.zero;
  for (var i = 1; i + 1 < f.pts.length; i++) {
    n = n + (f.pts[i] - f.pts[0]).cross(f.pts[i + 1] - f.pts[0]);
  }
  return n.length / 2;
}

/// Mostly concrete, masonry or wood: it gets a grain instead of a sheen.
bool grainy(List<Face> faces) {
  var all = 0.0, warm = 0.0;
  for (final f in faces) {
    final a = _area(f);
    all += a;
    if (finishOf(f.color) == Finish.matte && f.color.r > f.color.b + 0.01) warm += a;
  }
  return warm > all * 0.5;
}

/// [m] in the paint and condition he chose. Paint goes on the part's main colour and its shades; rubber, brass and
/// signal colours keep theirs.
Mesh dressed(Mesh m, String? paint, String? wear) {
  if (paint == null && wear == null) return m;
  var faces = m.faces;
  final to = drawnColours[paint];
  if (to != null) {
    final by = <int, double>{}, stone = grainy(faces);
    for (final f in faces) {
      if (stone || finishOf(f.color) != Finish.matte) by[f.color.toARGB32()] = (by[f.color.toARGB32()] ?? 0) + _area(f);
    }
    if (by.isNotEmpty) {
      final main = HSLColor.fromColor(Color(by.entries.reduce((a, b) => a.value >= b.value ? a : b).key)), aim = HSLColor.fromColor(to);
      final gray = main.saturation < 0.2;
      Color swap(Color c) {
        final h = HSLColor.fromColor(c), turn = (h.hue - main.hue).abs();
        final same = gray ? h.saturation < 0.2 && (finishOf(c) == Finish.matte) == stone : h.saturation >= 0.2 && math.min(turn, 360 - turn) < 14;
        return same ? aim.withLightness((aim.lightness + (h.lightness - main.lightness) * 0.6).clamp(0.04, 0.93)).toColor() : c;
      }

      faces = [for (final f in faces) Face(f.pts, swap(f.color), normal: f.normal, normals: f.normals, opacity: f.opacity, edge: f.edge, twoSided: f.twoSided, lines: f.lines)];
    }
  }
  return Mesh(faces, skin: switch (wear) { 'used' => Skin.used, 'rust' => Skin.rust, _ => m.skin });
}

String finishWords(String? paint, String? wear) => [
      if (paint != null) 'painted $paint',
      if (wear == 'used') 'worn, dusty and scratched from use',
      if (wear == 'rust') 'heavily rusted',
    ].join(', ');

// ---------- the ground ----------
typedef Ground = ({String id, String en, String ar, Skin skin, Color day, Color night, bool wide});
const grounds = <Ground>[
  (id: 'paper', en: 'Drawing paper', ar: 'ورق رسم', skin: Skin.concrete, day: Color(0xFFDCD5C5), night: Color(0xFF3A4048), wide: false),
  (id: 'concrete', en: 'Concrete floor', ar: 'أرضية خرسانة', skin: Skin.concrete, day: Color(0xFFC4C0B6), night: Color(0xFF4A4E54), wide: true),
  (id: 'plate', en: 'Chequer plate', ar: 'صاج مضلع', skin: Skin.plate, day: Color(0xFFAEB4BB), night: Color(0xFF444B54), wide: true),
  (id: 'asphalt', en: 'Asphalt yard', ar: 'أسفلت', skin: Skin.asphalt, day: Color(0xFF8E9094), night: Color(0xFF3B3E43), wide: true),
  (id: 'sand', en: 'Sand', ar: 'رمل', skin: Skin.sand, day: Color(0xFFDDC79C), night: Color(0xFF5E533E), wide: true),
];
