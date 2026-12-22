// The board: his photo, dropped elements and red marks, drawn natively — handled like Canva on a phone.
// One finger: the tool (paint, circle, arrow…), or move a selected element. Two fingers: zoom and pan,
// or pinch/rotate the selected element when they land on it. Corner handles resize, the knob rotates.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'brand.dart' show warmPaper, paperDeep;
import 'package:flutter/services.dart';

import 'api.dart';
import 'models.dart';
import 'raster.dart';
import 'state.dart';
import 'stroke.dart';
import 'turn.dart';

const _accent = Color(0xFF0D0D0D);
const brushShare = [0.03, 0.06, 0.11]; // brush width per size, as a share of the picture's short side

class BoardView extends StatefulWidget {
  const BoardView({super.key});
  @override
  State<BoardView> createState() => _BoardViewState();
}

enum _Drag { none, view, move, resize, corner, rotate, pinch }

class _BoardViewState extends State<BoardView> {
  final s = AppState.i;
  ui.Image? base, preview, before;
  String? baseFile, beforeFile;
  final arts = <String, Art>{};
  double scale = 1;
  Offset offset = Offset.zero;
  Size area = Size.zero;
  bool fitted = false;
  int fitSeen = 0;

  _Drag drag = _Drag.none;
  int corner = 0; // the perspective corner being dragged
  // The line under his finger. It is captured straight from the touch (a gesture waits until it is sure, which made
  // every line start late) and painted on its own layer, so the photo isn't drawn again for each point.
  Mark? draft;
  final _ink = ValueNotifier(0);
  int? _finger; // the finger that draws
  final _down = <int>{}; // fingers on the glass
  bool _rubbing = false, _rubbed = false, _drew = false, _tidied = false, _line = false;
  Timer? _still; // held still at the end: tidy the line into the shape he meant
  double startScale = 1;
  Offset startFocalWorld = Offset.zero, grab = Offset.zero, startLocal = Offset.zero;
  // Where the finger first touched. A drag is only reported once the finger has moved a little, so
  // handles and elements are hit-tested here, not where the drag was recognised.
  Offset? downLocal;
  // The selected element as it was when the gesture began (resize / rotate / pinch work from these).
  double e0w = 0, e0h = 0, e0r = 0;

  @override
  void initState() {
    super.initState();
    s.addListener(_sync);
    _sync();
  }

  @override
  void dispose() {
    s.removeListener(_sync);
    _still?.cancel();
    _ink.dispose();
    super.dispose();
  }

  Future<void> _sync() async {
    final p = s.project;
    final v = p?.version;
    if (v?.file != baseFile) {
      baseFile = v?.file;
      final keepView = base != null && v != null;
      final img = v == null ? null : await loadImage(Api.i.fileUrl(v.file)).then<ui.Image?>((i) => i, onError: (_) => base);
      if (!mounted || baseFile != v?.file) return;
      final sameSize = img != null && base != null && img.width == base!.width && img.height == base!.height;
      setState(() {
        base = img;
        if (!(keepView && sameSize)) fitted = false;
        if (!fitted && base != null && !area.isEmpty) _fitNow(); // fit the moment the picture arrives
      });
    }
    // Hold-to-compare shows the picture this one was made from.
    final parent = v?.parent == null ? null : p!.versions.where((x) => x.id == v!.parent).firstOrNull;
    if (parent?.file != beforeFile) {
      beforeFile = parent?.file;
      before = parent == null ? null : await loadImage(Api.i.fileUrl(parent.file)).then<ui.Image?>((i) => i, onError: (_) => null);
    }
    for (final e in p?.scene.elements ?? <SceneElement>[]) {
      if (!arts.containsKey(e.url)) {
        loadArt(e.url).then((a) {
          if (mounted) setState(() => arts[e.url] = a);
        }, onError: (_) {});
      }
    }
    final pv = s.preview;
    if (pv == null) {
      if (preview != null) setState(() => preview = null);
    } else {
      final img = await decode(pv);
      if (mounted && s.preview == pv) setState(() => preview = img);
    }
    if (mounted) setState(() {});
  }

  void _fitNow() {
    final b = base!;
    const pad = 16.0;
    scale = math.min((area.width - pad * 2) / b.width, (area.height - pad * 2) / b.height);
    offset = Offset((area.width - b.width * scale) / 2, (area.height - b.height * scale) / 2);
    fitted = true;
  }

  Offset world(Offset local) => (local - offset) / scale;
  Offset screen(Offset w) => offset + w * scale;
  double get short => base == null ? 1000 : math.min(base!.width, base!.height).toDouble();
  SceneElement? get selectedElement => s.project?.scene.elements.where((x) => x.uid == s.selected).firstOrNull;

  SceneElement? hitElement(Offset w) {
    final els = s.project?.scene.elements ?? [];
    for (final e in els.reversed) {
      final a = -e.rotation * math.pi / 180;
      final d = w - Offset(e.x, e.y);
      final lx = d.dx * math.cos(a) - d.dy * math.sin(a), ly = d.dx * math.sin(a) + d.dy * math.cos(a);
      // A little slack around small things, so a fingertip still catches them.
      final slack = 12 / scale;
      if (lx.abs() <= e.w / 2 + slack && ly.abs() <= e.h / 2 + slack) return e;
    }
    return null;
  }

  Mark? hitMark(Offset w, [double? within]) {
    final tol = within ?? math.max(short * 0.03, 24 / scale);
    double segDist(Offset p, Offset a, Offset b) {
      final ab = b - a, t = ab.distanceSquared == 0 ? 0.0 : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / ab.distanceSquared).clamp(0.0, 1.0);
      return (p - (a + ab * t)).distance;
    }

    for (final m in (s.project?.scene.marks ?? <Mark>[]).reversed) {
      final pts = [for (final p in m.points) Offset(p[0], p[1])];
      final reach = tol + (m.width ?? 0) / 2;
      if (pts.length == 1 && (pts[0] - w).distance < reach * 1.5) return m;
      for (var i = 1; i < pts.length; i++) {
        if (segDist(w, pts[i - 1], pts[i]) < reach) return m;
      }
    }
    return null;
  }

  /// Screen positions of the selected element's four corners and its rotate knob.
  (List<Offset>, Offset) handles(SceneElement e) {
    final a = e.rotation * math.pi / 180;
    Offset at(double lx, double ly) => screen(Offset(e.x + lx * math.cos(a) - ly * math.sin(a), e.y + lx * math.sin(a) + ly * math.cos(a)));
    final f = e.flipX ? -1.0 : 1.0;
    final corners = [for (final q in elementQuad(e)) at(q.dx * f, q.dy)];
    final knob = at(0, -e.h / 2 - 34 / scale);
    return (corners, knob);
  }

  void _addMark(String type, List<Pt> points, {String? text, double? width, String? color}) {
    final m = Mark(uid: uid(), type: type, points: points, text: text, width: width, color: color);
    s.edit((p) => p.scene.marks.add(m));
    HapticFeedback.lightImpact();
    // "Tap where": the spot he just marked answers the question, so the sentence goes again.
    final again = s.awaiting;
    if (again != null && type != 'text' && type != 'sketch') {
      s.update(() => s.awaiting = s.hint = null);
      runTurn(again);
    }
  }

  static const _byHand = {Tool.sketch, Tool.brush, Tool.pen, Tool.arrow, Tool.eraser};
  bool get _blank => s.project?.version?.note == 'blank';
  double get _brush => short * brushShare[s.brushSize];

  void _touch(PointerDownEvent e) {
    downLocal = e.localPosition;
    _down.add(e.pointer);
    _drew = false;
    if (_down.length > 1) return _lift(second: true);
    if (e.buttons > 1 || base == null || s.busy != null || s.peek || !_byHand.contains(s.tool)) return;
    final w = world(e.localPosition), sel = selectedElement;
    if (sel != null) {
      final (corners, knob) = handles(sel);
      if (hitElement(w)?.uid == sel.uid || [...corners, knob].any((c) => (c - e.localPosition).distance < 28)) return; // that moves or sizes it
    }
    _finger = e.pointer;
    _heldAt = e.localPosition;
    _tidied = _line = _rubbed = false;
    // On his own drawing the eraser rubs out lines. On a photo it means "take this thing away".
    _rubbing = s.tool == Tool.eraser && (_blank || hitMark(w, 14 / scale)?.type == 'sketch');
    if (_rubbing) return _rub(w);
    draft = Mark(
      uid: 'draft',
      type: switch (s.tool) { Tool.sketch => 'sketch', Tool.arrow => 'arrow', Tool.eraser => 'erase', _ => 'pen' },
      points: [[w.dx, w.dy], if (s.tool == Tool.arrow) [w.dx, w.dy]],
      width: switch (s.tool) { Tool.sketch => short * inkShare[s.inkSize], Tool.brush || Tool.eraser => _brush, _ => null },
      color: s.tool == Tool.sketch ? inks[s.ink].$1 : null,
    );
    _ink.value++;
  }

  void _slide(PointerMoveEvent e) {
    if (e.pointer != _finger) return;
    final w = world(e.localPosition), m = draft;
    if (_rubbing) return _rub(w);
    if (m == null) return;
    if (m.type == 'arrow' || _line) {
      final end = _line ? straightEnd(Offset(m.points[0][0], m.points[0][1]), w) : w;
      m.points[1] = [end.dx, end.dy];
    } else if (!_tidied) {
      final last = m.points.last;
      if ((Offset(last[0], last[1]) - w).distance < 0.8 / scale) return;
      m.points.add([w.dx, w.dy]);
    }
    _ink.value++;
    if (m.type == 'sketch' && !_tidied && (e.localPosition - _heldAt).distance > 5) {
      _heldAt = e.localPosition;
      _still?.cancel();
      _still = Timer(const Duration(milliseconds: 550), _tidyNow);
    }
  }

  Offset _heldAt = Offset.zero;

  void _tidyNow() {
    final m = draft;
    if (m == null || _finger == null) return;
    final t = tidy([for (final p in m.points) Offset(p[0], p[1])]);
    if (t == null || pathLength(t.pts) * scale < 24) return;
    m.points
      ..clear()
      ..addAll([for (final p in t.pts) [p.dx, p.dy]]);
    _tidied = true;
    _line = t.line;
    HapticFeedback.mediumImpact();
    _ink.value++;
  }

  void _rub(Offset w) {
    for (var hit = hitMark(w, _brush / 2); hit != null; hit = hitMark(w, _brush / 2)) {
      final id = hit.uid;
      s.edit((p) => p.scene.marks.removeWhere((m) => m.uid == id), undoable: !_rubbed); // one sweep, one undo
      if (!_rubbed) HapticFeedback.lightImpact();
      _rubbed = _drew = true;
    }
  }

  void _up(PointerEvent e) {
    _down.remove(e.pointer);
    if (e.pointer == _finger) _lift(cancelled: e is PointerCancelEvent);
  }

  /// The line is finished. A [second] finger ends it too (he wants to zoom): a real line stays, a stray dot goes.
  void _lift({bool second = false, bool cancelled = false}) {
    final m = draft;
    _still?.cancel();
    _finger = draft = null;
    _rubbing = false;
    _ink.value++;
    if (m == null || base == null) return;
    var pts = [for (final p in m.points) Offset(p[0], p[1])];
    final far = pathLength(pts) * scale;
    if (far < (second || cancelled ? 24 : 4)) return; // a tap: _tap decides what it means
    _drew = true;
    if (s.selected != null) _select(null);
    if (m.type == 'sketch' && !_tidied) pts = fewest(steady(pts), 0.35 / scale);
    if (m.type == 'arrow' && far < 14) return;
    double r(double v) => (v * 10).round() / 10;
    _addMark(m.type, [for (final p in pts) [r(p.dx), r(p.dy)]], width: m.width, color: m.color);
  }

  void _select(String? id) {
    if (id != s.selected) HapticFeedback.selectionClick();
    s.update(() => s.selected = id);
  }

  Future<void> _tap(Offset local) async {
    if (_drew || base == null || s.busy != null || s.peek) return; // that touch already drew or rubbed out a line
    final w = world(local);
    if (s.tool == Tool.eraser) {
      final hit = hitMark(w)?.uid ?? hitElement(w)?.uid;
      if (hit != null) {
        HapticFeedback.lightImpact();
        s.removeItem(hit); // a tap on one of his marks takes the mark away
      } else if (!_blank) {
        _addMark('erase', [[w.dx, w.dy]], width: _brush); // a tap on the photo: remove what's there
      }
      return;
    }
    // An element is always one tap away, whatever tool is in hand.
    final e = hitElement(w);
    if (e != null) return _select(e.uid);
    if (s.selected != null) return _select(null);
    switch (s.tool) {
      case Tool.sketch:
        _addMark('sketch', [[w.dx, w.dy]], width: short * inkShare[s.inkSize], color: inks[s.ink].$1);
      case Tool.brush:
        _addMark('pen', [[w.dx, w.dy]], width: _brush);
      case Tool.point:
        _addMark('point', [[w.dx, w.dy]]);
      case Tool.select:
        HapticFeedback.selectionClick();
        pickAt(w.dx, w.dy); // the whole object under his finger gets outlined; his next sentence is about it
      case Tool.text:
        final text = await _ask(context, s.t('note'));
        if (text != null && text.trim().isNotEmpty) _addMark('text', [[w.dx, w.dy]], text: text.trim());
      default:
        break;
    }
  }

  void _start(ScaleStartDetails d) {
    startScale = scale;
    startLocal = d.pointerCount == 1 && downLocal != null ? downLocal! : d.localFocalPoint;
    startFocalWorld = world(startLocal);
    if (base == null) return;
    final sel = selectedElement;
    if (sel != null) {
      e0w = sel.w;
      e0h = sel.h;
      e0r = sel.rotation;
    }
    if (s.busy != null || s.peek) {
      drag = _Drag.view;
      return;
    }
    if (d.pointerCount > 1) {
      // Two fingers on the selected element pinch and turn it; anywhere else they zoom the picture.
      drag = sel != null && hitElement(startFocalWorld)?.uid == sel.uid ? _Drag.pinch : _Drag.view;
      if (drag == _Drag.pinch) s.edit((_) {});
      return;
    }
    final w = startFocalWorld;
    if (sel != null) {
      final (corners, knob) = handles(sel);
      if ((knob - startLocal).distance < 28) {
        s.edit((_) {});
        drag = _Drag.rotate;
        return;
      }
      if (corners.any((c) => (c - startLocal).distance < 28)) {
        s.edit((_) {});
        drag = sel.quad != null ? _Drag.corner : _Drag.resize;
        // Fitted to perspective: each corner moves on its own, onto the floor or wall line.
        var best = double.infinity;
        for (var i = 0; i < 4; i++) {
          final dd = (corners[i] - startLocal).distance;
          if (dd < best) {
            best = dd;
            corner = i;
          }
        }
        return;
      }
    }
    final hit = hitElement(w);
    if (hit != null && (hit.uid == sel?.uid || s.tool == Tool.select)) {
      s.edit((_) {}); // undo snapshot before the move
      _select(hit.uid);
      grab = w - Offset(hit.x, hit.y);
      drag = _Drag.move;
      return;
    }
    drag = _byHand.contains(s.tool) ? _Drag.none : _Drag.view; // drawing tools follow the touch itself (_touch, _slide)
  }

  void _update(ScaleUpdateDetails d) {
    if (d.pointerCount > 1 && (drag == _Drag.none || drag == _Drag.move)) {
      // A second finger landed: it becomes a zoom. (A line he was drawing is already kept, in _lift.)
      drag = _Drag.view;
      startScale = scale;
      startFocalWorld = world(d.localFocalPoint);
    }
    final w = world(d.localFocalPoint);
    final e = selectedElement;
    switch (drag) {
      case _Drag.view:
        final fitScale = base == null ? 1.0 : math.min(area.width / base!.width, area.height / base!.height);
        final ns = (startScale * d.scale).clamp(fitScale * 0.4, 8.0);
        setState(() {
          scale = ns;
          offset = d.localFocalPoint - startFocalWorld * ns;
          fitted = true;
        });
      case _Drag.move:
        if (e == null) return;
        s.update(() {
          e.x = w.dx - grab.dx;
          e.y = w.dy - grab.dy;
        });
      case _Drag.resize:
        if (e == null) return;
        final c = screen(Offset(e.x, e.y));
        final f = (d.localFocalPoint - c).distance / math.max(1, (startLocal - c).distance);
        s.update(() => _sizeTo(e, f));
      case _Drag.corner:
        if (e == null || e.quad == null) return;
        final a = -e.rotation * math.pi / 180, dv = w - Offset(e.x, e.y);
        var lx = dv.dx * math.cos(a) - dv.dy * math.sin(a);
        final ly = dv.dx * math.sin(a) + dv.dy * math.cos(a);
        if (e.flipX) lx = -lx;
        s.update(() => e.quad![corner] = [lx / e.w, ly / e.h]);
      case _Drag.rotate:
        if (e == null) return;
        final c = screen(Offset(e.x, e.y));
        final a0 = math.atan2((startLocal - c).dy, (startLocal - c).dx), a1 = math.atan2((d.localFocalPoint - c).dy, (d.localFocalPoint - c).dx);
        s.update(() => e.rotation = _snap(e0r + (a1 - a0) * 180 / math.pi));
      case _Drag.pinch:
        if (e == null) return;
        s.update(() {
          _sizeTo(e, d.scale);
          e.rotation = _snap(e0r + d.rotation * 180 / math.pi);
        });
      case _Drag.none:
        break;
    }
  }

  void _sizeTo(SceneElement e, double f) {
    final minSide = short * 0.03, maxSide = short * 1.5;
    final k = f.clamp(minSide / math.min(e0w, e0h), maxSide / math.max(e0w, e0h));
    e.w = e0w * k;
    e.h = e0h * k;
  }

  // Square angles are sticky: within 4° of 0/90/180/270 it snaps, with a tick.
  double _snap(double deg) {
    final d = ((deg % 360) + 360) % 360;
    for (final q in [0.0, 90.0, 180.0, 270.0, 360.0]) {
      if ((d - q).abs() < 4) {
        if ((selectedElement?.rotation ?? -1) % 360 != q % 360) HapticFeedback.selectionClick();
        return q % 360;
      }
    }
    return d;
  }

  void _end(ScaleEndDetails d) {
    if ([_Drag.move, _Drag.resize, _Drag.rotate, _Drag.pinch].contains(drag)) s.edit((_) {}, undoable: false); // save where it landed
    drag = _Drag.none;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      if (size != area) {
        area = size;
        fitted = false;
      }
      if (s.fitRequest != fitSeen) {
        fitSeen = s.fitRequest;
        fitted = false;
      }
      // Fit right here, before painting: a post-frame fit could run before the board knew its size and never retry.
      if (!fitted && base != null && !area.isEmpty) _fitNow();
      final peeking = s.peek && before != null;
      final sel = peeking || preview != null ? null : selectedElement;
      return Listener(
        onPointerDown: _touch,
        onPointerMove: _slide,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // No double-tap: it would hold every single tap ~300 ms to rule it out. Fit is a button instead.
        onTapUp: (d) => _tap(d.localPosition),
        onScaleStart: _start,
        onScaleUpdate: _update,
        onScaleEnd: _end,
        child: Stack(fit: StackFit.expand, children: [
          RepaintBoundary(child: CustomPaint(
          size: size,
          painter: _BoardPainter(
            base: peeking ? before : (preview ?? base),
            scene: s.project?.scene,
            showScene: preview == null && !peeking,
            arts: arts,
            selected: s.selected,
            scale: scale,
            offset: offset,
            handles: sel == null ? null : handles(sel),
          ),
          )),
          RepaintBoundary(child: CustomPaint(size: size, painter: _DraftPainter(this))),
        ]),
        ),
      );
    });
  }
}

/// Only the line being drawn, over everything else.
class _DraftPainter extends CustomPainter {
  _DraftPainter(this.b) : super(repaint: b._ink);
  final _BoardViewState b;
  @override
  void paint(Canvas c, Size size) {
    final m = b.draft, img = b.base;
    if (m == null || img == null) return;
    c.save();
    c.translate(b.offset.dx, b.offset.dy);
    c.scale(b.scale);
    c.clipRect(Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()));
    paintMark(c, m, b.short);
    c.restore();
  }

  @override
  bool shouldRepaint(_DraftPainter old) => true;
}

class _BoardPainter extends CustomPainter {
  _BoardPainter({required this.base, required this.scene, required this.showScene, required this.arts, required this.selected, required this.scale, required this.offset, this.handles});
  final ui.Image? base;
  final Scene? scene;
  final bool showScene;
  final Map<String, Art> arts;
  final String? selected;
  final double scale;
  final Offset offset;
  final (List<Offset>, Offset)? handles;

  @override
  void paint(Canvas c, Size size) {
    c.drawRect(Offset.zero & size, Paint()..color = paperDeep);
    final b = base;
    if (b == null) return;
    c.save();
    c.translate(offset.dx, offset.dy);
    c.scale(scale);
    final rect = Rect.fromLTWH(0, 0, b.width.toDouble(), b.height.toDouble());
    c.drawRRect(RRect.fromRectAndRadius(rect.inflate(1 / scale), Radius.circular(2 / scale)), Paint()..color = const Color(0x1A000000));
    c.drawImage(b, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
    final short = math.min(b.width, b.height).toDouble();
    final sc = scene;
    if (sc != null && showScene) {
      c.save();
      c.clipRect(rect);
      for (final e in sc.elements) {
        paintElement(c, e, arts[e.url]);
      }
      for (final m in sc.marks) {
        paintMark(c, m, short, selected: m.uid == selected);
      }
      c.restore();
    }
    c.restore();
    // Selection chrome is drawn in screen pixels, so it stays the same size at any zoom.
    final h = handles;
    if (h != null) {
      final (corners, knob) = h;
      final outline = Paint()..color = _accent..style = PaintingStyle.stroke..strokeWidth = 1.5;
      c.drawPath(Path()..addPolygon(corners, true), outline);
      final top = (corners[0] + corners[1]) / 2;
      c.drawLine(top, knob, outline);
      final fill = Paint()..color = Colors.white;
      for (final p in corners) {
        c.drawCircle(p, 8, fill);
        c.drawCircle(p, 8, outline);
      }
      c.drawCircle(knob, 13, Paint()..color = _accent);
      // A small turning arrow, drawn by hand (unused icon glyphs are stripped from web builds).
      final arc = Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 2..strokeCap = StrokeCap.round;
      final r = Rect.fromCircle(center: knob, radius: 6);
      c.drawArc(r, -math.pi * 0.9, math.pi * 1.5, false, arc);
      final tip = knob + Offset(math.cos(math.pi * 0.6) * 6, math.sin(math.pi * 0.6) * 6);
      c.drawPath(Path()..moveTo(tip.dx - 3.5, tip.dy - 1)..lineTo(tip.dx, tip.dy + 2.5)..lineTo(tip.dx + 2.5, tip.dy - 2), arc);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}

Future<String?> _ask(BuildContext context, String label) {
  final field = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: warmPaper,
    showDragHandle: true,
    builder: (c) => Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(c).viewInsets.bottom + 16),
      child: Row(children: [
        Expanded(
          child: TextField(
            controller: field,
            autofocus: true,
            onSubmitted: (v) => Navigator.pop(c, v),
            decoration: InputDecoration(hintText: label, filled: true, fillColor: paperDeep, border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none)),
          ),
        ),
        SizedBox(width: 8),
        IconButton.filled(style: IconButton.styleFrom(backgroundColor: _accent), onPressed: () => Navigator.pop(c, field.text), icon: Icon(Icons.arrow_upward_rounded, color: Colors.white)),
      ]),
    ),
  );
}
