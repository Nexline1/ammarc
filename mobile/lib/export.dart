// Save the work in the format he needs: PNG, JPG, PDF, or a slide deck (PDF, 16:9, one slide per step of the idea).
// Slides are drawn by Flutter (so Arabic shapes right) and embedded in the PDF as JPEG pictures.
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'clip.dart';
import 'models.dart';
import 'raster.dart' show loadImage, png;

enum Format { png, jpg, pdf, slides }

/// A computer has a mouse to hover with and a Downloads folder; a phone or tablet has a share sheet.
bool get hasMouse => switch (defaultTargetPlatform) { TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true, _ => false };

/// Hand him the file. True when it went to Downloads (the share sheet says so itself).
Future<bool> give((Uint8List, String, String) file) async {
  final (bytes, name, mime) = file;
  if (hasMouse && download(bytes, name, mime)) return true;
  await SharePlus.instance.share(ShareParams(files: [XFile.fromData(bytes, mimeType: mime, name: name)], fileNameOverrides: [name]));
  return false;
}

/// An answer in words on A4 pages, drawn by Flutter so Arabic shapes right.
Future<Uint8List> textPdf(String text, {required bool rtl}) async {
  const w = 1240.0, h = 1754.0, pad = 130.0, room = h - pad * 2;
  final tp = TextPainter(
    text: TextSpan(text: text, style: TextStyle(fontFamily: 'Inter', fontFamilyFallback: const ['IBM Plex Sans Arabic', 'Noto Sans Arabic'], fontSize: 27, height: 1.55, color: Color(0xFF23211D))),
    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
    textAlign: TextAlign.start,
  )..layout(minWidth: w - pad * 2, maxWidth: w - pad * 2);
  final pages = <({Uint8List jpeg, int w, int h, double pw, double ph})>[];
  for (final (top, bottom) in pageCuts([for (final l in tp.computeLineMetrics()) l.height], room)) {
    final r = ui.PictureRecorder();
    final c = Canvas(r)..drawColor(Colors.white, BlendMode.src);
    c.clipRect(Rect.fromLTWH(0, pad, w, bottom - top));
    tp.paint(c, Offset(pad, pad - top));
    pages.add((jpeg: await jpg(await r.endRecording().toImage(w.toInt(), h.toInt())), w: w.toInt(), h: h.toInt(), pw: 595, ph: 842));
  }
  return pdfOf(pages);
}

/// Where each page starts and ends, never through the middle of a line.
List<(double, double)> pageCuts(List<double> lines, double room) {
  final out = <(double, double)>[];
  var top = 0.0, y = 0.0;
  for (final l in lines) {
    if (y + l - top > room && y > top) {
      out.add((top, y));
      top = y;
    }
    y += l;
  }
  return [...out, (top, y)];
}

/// The picture on white (JPEG and PDF have no transparency).
Future<ui.Image> _onWhite(ui.Image im) async {
  final r = ui.PictureRecorder();
  final c = Canvas(r);
  c.drawColor(Colors.white, BlendMode.src);
  c.drawImage(im, Offset.zero, Paint()..filterQuality = FilterQuality.high);
  return r.endRecording().toImage(im.width, im.height);
}

Future<Uint8List> jpg(ui.Image im, {int quality = 92}) async {
  final w = await _onWhite(im);
  final raw = (await w.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  return img.encodeJpg(img.Image.fromBytes(width: w.width, height: w.height, bytes: raw.buffer, numChannels: 4), quality: quality);
}

/// A PDF with one picture per page, each page sized to its picture (in points).
Uint8List pdfOf(List<({Uint8List jpeg, int w, int h, double pw, double ph})> pages) {
  final out = BytesBuilder();
  final offsets = <int>[];
  void add(String s) => out.add(latin1.encode(s));
  void obj(int n, String head, [Uint8List? stream]) {
    offsets.add(out.length);
    add('$n 0 obj\n$head');
    if (stream != null) {
      add('stream\n');
      out.add(stream);
      add('\nendstream');
    }
    add('\nendobj\n');
  }

  add('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');
  final n = pages.length;
  obj(1, '<< /Type /Catalog /Pages 2 0 R >>');
  obj(2, '<< /Type /Pages /Count $n /Kids [${[for (var i = 0; i < n; i++) '${3 + i * 3} 0 R'].join(' ')}] >>');
  for (var i = 0; i < n; i++) {
    final p = pages[i], page = 3 + i * 3;
    final pw = p.pw.toStringAsFixed(2), ph = p.ph.toStringAsFixed(2);
    obj(page, '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $pw $ph] /Resources << /XObject << /Im$i ${page + 2} 0 R >> >> /Contents ${page + 1} 0 R >>');
    final draw = latin1.encode('q $pw 0 0 $ph 0 0 cm /Im$i Do Q');
    obj(page + 1, '<< /Length ${draw.length} >>\n', draw);
    obj(page + 2, '<< /Type /XObject /Subtype /Image /Width ${p.w} /Height ${p.h} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${p.jpeg.length} >>\n', p.jpeg);
  }
  final xref = out.length;
  add('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    add('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  add('trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return out.toBytes();
}

Future<Uint8List> pdfPicture(ui.Image im) async =>
    pdfOf([(jpeg: await jpg(im), w: im.width, h: im.height, pw: im.width * 0.75, ph: im.height * 0.75)]);

/// One 1920×1080 slide: title, the picture fitted on the right side of the text, a caption.
Future<ui.Image> slide({required String title, String? caption, ui.Image? picture, required bool rtl, String footer = ''}) async {
  const w = 1920.0, h = 1080.0, pad = 96.0;
  final r = ui.PictureRecorder();
  final c = Canvas(r);
  c.drawColor(Color(0xFFF7F3EA), BlendMode.src);
  final dir = rtl ? TextDirection.rtl : TextDirection.ltr;
  TextPainter text(String s, double size, FontWeight weight, Color color, double width, {int lines = 4}) =>
      TextPainter(text: TextSpan(text: s, style: TextStyle(fontFamily: 'Inter', fontFamilyFallback: const ['IBM Plex Sans Arabic', 'Noto Sans Arabic'], fontSize: size, fontWeight: weight, color: color, height: 1.25)), textDirection: dir, textAlign: rtl ? TextAlign.right : TextAlign.left, maxLines: lines, ellipsis: '…')
        ..layout(maxWidth: width);

  final textW = picture == null ? w - pad * 2 : 640.0;
  final t = text(title, picture == null ? 72 : 52, FontWeight.w800, Color(0xFF23211D), textW, lines: picture == null ? 4 : 5);
  final textX = picture == null || rtl == false ? pad : w - pad - textW;
  t.paint(c, Offset(textX, picture == null ? h / 2 - t.height / 2 - 40 : pad + 20));
  if (caption != null && caption.isNotEmpty) {
    final cp = text(caption, 30, FontWeight.w400, Color(0xFF6B655A), textW, lines: 8);
    cp.paint(c, Offset(textX, (picture == null ? h / 2 - t.height / 2 - 40 : pad + 20) + t.height + 28));
  }
  c.drawRect(Rect.fromLTWH(pad, h - 60, 56, 6), Paint()..color = Color(0xFFC8632B)); // the copper rule
  text(footer, 22, FontWeight.w600, Color(0xFF8A8376), 900, lines: 1).paint(c, Offset(pad + 76, h - 72));

  if (picture != null) {
    final box = rtl ? Rect.fromLTWH(pad, pad, w - pad * 3 - textW, h - pad * 2 - 40) : Rect.fromLTWH(pad * 2 + textW, pad, w - pad * 3 - textW, h - pad * 2 - 40);
    final s = (box.width / picture.width).clamp(0.0, box.height / picture.height);
    final dst = Rect.fromCenter(center: box.center, width: picture.width * s, height: picture.height * s);
    final rr = RRect.fromRectAndRadius(dst, Radius.circular(18));
    c.drawRRect(rr.shift(Offset(0, 10)), Paint()..color = Color(0x22000000)..maskFilter = MaskFilter.blur(BlurStyle.normal, 18));
    c.save();
    c.clipRRect(rr);
    c.drawColor(Colors.white, BlendMode.srcOver);
    c.drawImageRect(picture, Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()), dst, Paint()..filterQuality = FilterQuality.high);
    c.restore();
  }
  return r.endRecording().toImage(w.toInt(), h.toInt());
}

/// The whole idea as a deck: a cover, then every picture with the request that made it, then the pitch.
Future<Uint8List> slidesOf(Project p, {required bool rtl, Map<String, dynamic>? pitch}) async {
  final shots = <ui.Image>[];
  String? lastAsk;
  final title = (pitch?['title'] as String?)?.trim().isNotEmpty == true ? pitch!['title'] as String : p.name;
  final day = DateTime.now().toIso8601String().substring(0, 10);
  final foot = 'Ammarc · $day · ${rtl ? 'صورة توضيحية، مو تصميم هندسي' : 'Illustration, not an engineered design'}';
  shots.add(await slide(title: title, caption: rtl ? 'فكرة تحسين' : 'Improvement idea', rtl: rtl, footer: foot));
  var n = 0;
  for (final m in p.messages) {
    if (m.role == 'user') lastAsk = m.text;
    final v = m.version == null ? null : p.versions.where((x) => x.id == m.version).firstOrNull;
    if (v == null || v.file.endsWith('.svg')) continue;
    final pic = await loadImage(Api.i.fileUrl(v.file));
    n++;
    final heading = m.role == 'user' ? (rtl ? 'الصورة الأصلية' : 'Starting point') : (lastAsk?.trim().isNotEmpty == true ? lastAsk!.trim() : (rtl ? 'الخطوة $n' : 'Step $n'));
    shots.add(await slide(title: heading, caption: m.role == 'user' ? null : m.text, picture: pic, rtl: rtl, footer: '$foot · $n'));
  }
  final points = [for (final k in ['hazard', 'consequence', 'solution']) if ((pitch?[k] as String?)?.trim().isNotEmpty == true) pitch![k] as String];
  if (points.isNotEmpty) shots.add(await slide(title: title, caption: points.join('\n\n'), rtl: rtl, footer: foot));
  return pdfOf([for (final s in shots) (jpeg: await jpg(s, quality: 88), w: s.width, h: s.height, pw: 960.0, ph: 540.0)]);
}

String fileName(Project p) {
  final base = p.name.replaceAll(RegExp(r'[^\w؀-ۿ -]'), '').trim().replaceAll(' ', '-');
  return base.isEmpty ? 'ammarc' : base;
}

/// Bytes, file name and type for one export.
Future<(Uint8List, String, String)> exportAs(Format f, {required ui.Image picture, required Project project, required bool rtl, Map<String, dynamic>? pitch}) async {
  final name = fileName(project);
  return switch (f) {
    Format.png => (await png(picture), '$name.png', 'image/png'),
    Format.jpg => (await jpg(picture), '$name.jpg', 'image/jpeg'),
    Format.pdf => (await pdfPicture(picture), '$name.pdf', 'application/pdf'),
    Format.slides => (await slidesOf(project, rtl: rtl, pitch: pitch), '$name-slides.pdf', 'application/pdf'),
  };
}
