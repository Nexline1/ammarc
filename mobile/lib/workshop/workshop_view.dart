// The Workshop: snap real plant equipment together on engineering paper. One finger on a part drags it (and
// everything joined to it); near a free port the rings glow green (it will snap) or red (with the plain
// reason). One finger on empty paper turns the scene; two fingers zoom and pan. Motion follows Apple's
// fluid-interface rules: 1:1 tracking from the grab point, critically damped springs that start from the
// current value, momentum projected to the nearest view, a haptic tick on the same frame as the snap.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../brand.dart' as brand;
import 'assembly.dart';
import 'builds.dart';
import 'gallery.dart' show PartPainter;
import 'iso.dart';
import 'parts.dart';

const _ink = outlineInk;

class WorkshopView extends StatefulWidget {
  const WorkshopView({super.key, this.arabic = false, this.forPhoto = false});
  final bool arabic;
  final bool forPhoto; // opened from the picture editor: Done puts the assembly on his photo
  @override
  State<WorkshopView> createState() => _WorkshopViewState();
}

/// What Done hands back to the picture editor.
class WorkshopResult {
  const WorkshopResult(this.png, this.prompt, this.sizeCm);
  final Uint8List png; // transparent, drawn at the angle he left it on
  final String prompt; // every part, size, material and join
  final List<double> sizeCm; // the picture's width × height in cm
}

enum _Gesture { none, part, turn, zoom }

class _WorkshopViewState extends State<WorkshopView> with TickerProviderStateMixin {
  final a = Assembly();
  final _undo = <String>[], _redo = <String>[];
  final _meshes = <String, Mesh>{};

  // Camera: yaw turns freely and settles on a view; pitch is iso or straight down.
  double yaw = Camera.yawOf(IsoView.frontRight), pitch = Camera.isoPitch;
  double scale = 1.8; // px per cm
  Offset pan = Offset.zero;
  Size stage = Size.zero;

  String? selected;
  _Gesture g = _Gesture.none;
  String? dragUid;
  Offset lastLocal = Offset.zero, startLocal = Offset.zero;
  // Where the finger first touched: a drag is only recognised after ~18 px, so tracking and hit-testing
  // start here, or the part would trail the finger by that much.
  Offset? downLocal;
  double startYaw = 0, startScale = 1;
  Offset startPan = Offset.zero;
  (End, End, Verdict)? candidate;

  // Springs. All start from the value on screen now, so they can be interrupted and re-aimed.
  late final AnimationController _yawAnim = AnimationController.unbounded(vsync: this)..addListener(() => setState(() => yaw = _yawAnim.value));
  late final AnimationController _settle = AnimationController(vsync: this)..addListener(_onSettle);
  Map<String, V3> _settleFrom = {};
  late final AnimationController _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 420))..addListener(() => setState(() {}));
  V3? _flashAt;
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 320))..addListener(() => setState(() {}));
  String? _shakeUid;

  // Guided builds (plan §4): the open build, how far he is, and what he has run into.
  Build? guide;
  int stepAt = 0; // the step on the card
  bool asking = false; // the check question is showing
  int? picked; // his answer
  bool finished = false;
  Set<int> done = {};
  final refusals = <String>{};
  bool _wasDone = false;

  String? pill;
  bool pillBad = false;
  int _pillSeq = 0;

  bool get ar => widget.arabic;

  @override
  void initState() {
    super.initState();
    loadDone().then((d) {
      if (mounted) setState(() => done = d);
    });
  }

  Progress get progress => Progress(a, refusals);
  bool get stepDone => guide != null && !asking && guide!.steps[stepAt].done(progress);

  void _set(VoidCallback f) => setState(f);

  void startBuild(Build b) {
    _snapshot();
    a.loadJson({'next': 1, 'parts': [], 'joins': []});
    refusals.clear();
    HapticFeedback.selectionClick();
    setState(() {
      guide = b;
      stepAt = 0;
      asking = false;
      picked = null;
      finished = false;
      selected = null;
      _wasDone = false;
    });
  }

  void nextStep() {
    HapticFeedback.selectionClick();
    setState(() {
      if (stepAt < guide!.steps.length - 1) {
        stepAt++;
      } else {
        asking = true;
      }
      _wasDone = false;
    });
  }

  Future<void> answer(int i) async {
    final right = i == guide!.check.answer;
    right ? HapticFeedback.mediumImpact() : HapticFeedback.heavyImpact();
    setState(() {
      picked = i;
      finished = right;
    });
    if (right) {
      await markDone(guide!.n);
      final d = await loadDone();
      if (mounted) setState(() => done = d);
    }
  }

  /// One quiet tick the moment a step becomes true, so he feels the app noticed.
  void _noticeStep() {
    final now = stepDone;
    if (now && !_wasDone) HapticFeedback.lightImpact();
    _wasDone = now;
  }
  String t(String en, String arText) => ar ? arText : en;
  Camera get cam => Camera.angles(yaw, pitch);
  Offset get centre => Offset(stage.width / 2, stage.height * 0.46) + pan;

  @override
  void dispose() {
    _yawAnim.dispose();
    _settle.dispose();
    _flash.dispose();
    _shake.dispose();
    super.dispose();
  }

  // ---------- model helpers ----------

  Mesh meshOf(Placed p) => _meshes.putIfAbsent('${p.partId}|${p.size}|${p.turns}', () {
        final m = p.def.build(p.size);
        if (p.turns == 0) return m;
        return Mesh([
          for (final f in m.faces)
            Face([for (final q in f.pts) q.turn(p.turns)], f.color, normal: f.normal.turn(p.turns), opacity: f.opacity, edge: f.edge, twoSided: f.twoSided, lines: [for (final (x, y) in f.lines) (x.turn(p.turns), y.turn(p.turns))])
        ]);
      });

  V3 _shown(Placed p) {
    // Where a part is drawn: its model position, plus any settling or shaking still under way.
    var v = p.pos;
    final from = _settleFrom[p.uid];
    if (from != null) v = v + (from - p.pos) * (1 - _settle.value);
    if (_shakeUid != null && a.group(_shakeUid!).contains(p.uid)) {
      final k = _shake.value;
      v = v + V3(math.sin(k * math.pi * 6) * (1 - k) * 6 / scale * 2, 0, 0);
    }
    return v;
  }

  Offset toScreen(V3 w) => centre + cam.project(w) * scale;

  void _snapshot() {
    _undo.add(jsonEncode(a.toJson()));
    if (_undo.length > 60) _undo.removeAt(0);
    _redo.clear();
  }

  void _restore(List<String> from, List<String> to) {
    if (from.isEmpty) return;
    to.add(jsonEncode(a.toJson()));
    a.loadJson(jsonDecode(from.removeLast()) as Map<String, dynamic>);
    if (selected != null && !a.parts.containsKey(selected)) selected = null;
    HapticFeedback.selectionClick();
    setState(() {});
  }

  void _say(String text, {bool bad = false}) {
    final seq = ++_pillSeq;
    setState(() {
      pill = text;
      pillBad = bad;
    });
    Future.delayed(const Duration(milliseconds: 3200), () {
      if (mounted && _pillSeq == seq) setState(() => pill = null);
    });
  }

  // ---------- hit testing ----------

  /// The front-most part under [local], tested against its drawn faces.
  String? partAt(Offset local) {
    final order = a.parts.values.toList()..sort((x, y) => _depth(y).compareTo(_depth(x))); // nearest first
    for (final p in order) {
      final origin = toScreen(_shown(p));
      for (final f in meshOf(p).faces) {
        final path = Path()..addPolygon([for (final q in f.pts) origin + cam.project(q) * scale], true);
        if (path.contains(local)) return p.uid;
      }
    }
    return null;
  }

  double _depth(Placed p) {
    final (lo, hi) = meshOf(p).bounds;
    return cam.depth(_shown(p) + (lo + hi) * 0.5);
  }

  /// The nearest free port pair (mover's group → any other part) within 40 px on screen.
  (End, End, Verdict)? _findCandidate(String uid) {
    final group = a.group(uid);
    (End, End, double)? best;
    for (final mu in group) {
      final mp = a.parts[mu]!;
      for (final port in mp.ports) {
        final me = End(mu, port.id);
        if (!a.isFree(me)) continue;
        final ms = toScreen(mp.worldPos(port));
        for (final other in a.parts.values) {
          if (group.contains(other.uid)) continue;
          for (final op in other.ports) {
            final oe = End(other.uid, op.id);
            if (!a.isFree(oe)) continue;
            final d = (toScreen(other.worldPos(op)) - ms).distance;
            if (d < 40 && (best == null || d < best.$3)) best = (me, oe, d);
          }
        }
      }
    }
    if (best == null) return null;
    return (best.$1, best.$2, a.check(best.$1, best.$2));
  }

  // ---------- gestures ----------

  void _start(ScaleStartDetails d) {
    _yawAnim.stop(); // grab it mid-turn: it stays where it is
    lastLocal = startLocal = d.pointerCount == 1 && downLocal != null ? downLocal! : d.localFocalPoint;
    startYaw = yaw;
    startScale = scale;
    startPan = pan;
    if (d.pointerCount > 1) {
      g = _Gesture.zoom;
      return;
    }
    final hit = partAt(startLocal);
    if (hit != null) {
      _snapshot();
      g = _Gesture.part;
      dragUid = hit;
      _settle.stop();
      _settleFrom = {};
      if (selected != hit) HapticFeedback.selectionClick();
      setState(() => selected = hit);
    } else {
      g = _Gesture.turn;
    }
  }

  void _update(ScaleUpdateDetails d) {
    if (d.pointerCount > 1 && g != _Gesture.zoom) {
      g = _Gesture.zoom;
      startScale = scale;
      startPan = pan;
      startLocal = d.localFocalPoint;
      candidate = null;
    }
    switch (g) {
      case _Gesture.part:
        // 1:1 on the floor plane at the part's own height, from where it was grabbed.
        final p = a.parts[dragUid]!;
        final dq = (d.localFocalPoint - lastLocal) / scale;
        lastLocal = d.localFocalPoint;
        final w0 = cam.unproject(Offset.zero, p.pos.y), w1 = cam.unproject(dq, p.pos.y);
        a.moveGroup(dragUid!, w1 - w0);
        final c = _findCandidate(dragUid!);
        // A faint tick when a good match comes into reach.
        if (c != null && c.$3.ok && (candidate == null || c.$2 != candidate!.$2)) HapticFeedback.selectionClick();
        setState(() => candidate = c);
      case _Gesture.turn:
        // The scene turns with the finger: a quarter turn per ~170 px.
        setState(() => yaw = startYaw - (d.localFocalPoint.dx - startLocal.dx) / 170 * (math.pi / 2));
      case _Gesture.zoom:
        setState(() {
          scale = (startScale * d.scale).clamp(0.25, 6.0);
          pan = startPan + (d.localFocalPoint - startLocal);
        });
      case _Gesture.none:
        break;
    }
  }

  void _end(ScaleEndDetails d) {
    switch (g) {
      case _Gesture.part:
        final c = candidate;
        if (c != null) {
          final (mover, target, verdict) = c;
          if (verdict.ok) {
            final group = a.group(mover.uid);
            final before = {for (final u in group) u: a.parts[u]!.pos};
            final turnsBefore = a.parts[mover.uid]!.turns;
            a.join(mover, target);
            // A turned part jumps to its new heading; position settles in on a spring from where it was.
            if (a.parts[mover.uid]!.turns == turnsBefore) {
              _settleFrom = before;
              _settle.value = 0;
              _settle.animateWith(_critical(0.3));
            }
            _flashAt = a.parts[target.uid]!.worldPos(a.parts[target.uid]!.port(target.port));
            _flash.forward(from: 0);
            HapticFeedback.mediumImpact(); // same frame as the snap starts
            _say(t('Joined: ${_label(mover)} to ${_label(target)}', 'تم الوصل'));
          } else {
            _shakeUid = mover.uid;
            _shake.forward(from: 0);
            HapticFeedback.heavyImpact();
            refusals.add(verdict.reason!);
            _say(verdict.reason!, bad: true);
          }
        }
        candidate = null;
        g = _Gesture.none;
        setState(() {});
      case _Gesture.turn:
        // Project the swipe's momentum (Apple's deceleration, d = 0.998), settle on the nearest view.
        final v = -d.velocity.pixelsPerSecond.dx / 170 * (math.pi / 2); // rad/s
        final projected = yaw + (v / 1000) * 0.998 / (1 - 0.998);
        final q = math.pi / 2;
        final target = ((projected - math.pi / 4) / q).round() * q + math.pi / 4;
        _yawAnim.value = yaw;
        _yawAnim.animateWith(SpringSimulation(const SpringDescription(mass: 1, stiffness: 260, damping: 2 * 0.85 * 16.1245), yaw, target, v));
        if ((target - startYaw).abs() > 0.1) HapticFeedback.selectionClick();
        g = _Gesture.none;
      default:
        g = _Gesture.none;
    }
  }

  void _onSettle() {
    if (_settle.isCompleted) _settleFrom = {};
    setState(() {});
  }

  /// Critically damped spring (no bounce) whose "response" is [seconds], like Apple's damping 1.0.
  SpringSimulation _critical(double seconds) {
    final k = math.pow(2 * math.pi / seconds, 2).toDouble();
    return SpringSimulation(SpringDescription(mass: 1, stiffness: k, damping: 2 * math.sqrt(k)), 0, 1, 0);
  }

  void _tap(TapUpDetails d) {
    final hit = partAt(d.localPosition);
    if (hit != selected) HapticFeedback.selectionClick();
    setState(() => selected = hit);
  }

  /// Long-press on a joint: the two parts come apart.
  void _longPress(LongPressStartDetails d) {
    for (final j in [...a.joins]) {
      final p = a.parts[j.a.uid]!;
      if ((toScreen(p.worldPos(p.port(j.a.port))) - d.localPosition).distance < 30) {
        _snapshot();
        a.unjoin(j);
        HapticFeedback.mediumImpact();
        _say(t('Unjoined', 'تم الفصل'));
        setState(() {});
        return;
      }
    }
  }

  String _label(End e) => '${a.parts[e.uid]!.def.en.toLowerCase()} (${a.parts[e.uid]!.port(e.port).type.label})';

  // ---------- actions ----------

  void addPart(String partId, {Offset? at}) {
    _snapshot();
    V3 pos;
    if (at != null) {
      pos = cam.unproject((at - centre) / scale, 0);
    } else {
      // In view, a little above the middle; stepped towards the viewer until it overlaps nothing.
      final (lo, hi) = partById(partId).build(partById(partId).defaultSize).bounds;
      pos = cam.unproject((Offset(stage.width / 2, stage.height * 0.4) - centre) / scale, 0) - (lo + hi) * 0.5 + V3(0, (lo + hi).y * 0.5, 0);
      bool clashes(V3 at) => a.parts.values.any((o) {
            final (olo, ohi) = meshOf(o).bounds;
            return at.x + lo.x < o.pos.x + ohi.x && at.x + hi.x > o.pos.x + olo.x && at.z + lo.z < o.pos.z + ohi.z && at.z + hi.z > o.pos.z + olo.z;
          });
      final step = cam.unproject(const Offset(0, 1), 0) - cam.unproject(Offset.zero, 0); // "down the screen" on the floor
      for (var i = 0; i < 12 && clashes(pos); i++) {
        pos = pos + step.unit * (math.max(hi.z - lo.z, hi.x - lo.x) * 0.5 + 25);
      }
    }
    final p = a.add(partId, pos);
    HapticFeedback.selectionClick();
    setState(() => selected = p.uid);
  }

  void _turnTo(IsoView v) {
    HapticFeedback.selectionClick();
    if (v == IsoView.top) {
      setState(() => pitch = pitch == math.pi / 2 ? Camera.isoPitch : math.pi / 2);
      return;
    }
    _yawAnim.value = yaw;
    var target = Camera.yawOf(v);
    while (target - yaw > math.pi) {
      target -= 2 * math.pi;
    }
    while (yaw - target > math.pi) {
      target += 2 * math.pi;
    }
    _yawAnim.animateWith(SpringSimulation(SpringDescription(mass: 1, stiffness: 260, damping: 2 * math.sqrt(260.0)), yaw, target, 0));
  }

  IsoView get nearestView {
    final k = (((yaw - math.pi / 4) / (math.pi / 2)).round() % 4 + 4) % 4;
    return IsoView.values[k];
  }

  // ---------- build ----------

  @override
  Widget build(BuildContext context) {
    if (guide != null) _noticeStep();
    final sel = selected == null ? null : a.parts[selected];
    return Directionality(
      textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: paper,
        appBar: AppBar(
          backgroundColor: paper,
          surfaceTintColor: paper,
          scrolledUnderElevation: 0,
          leading: IconButton(tooltip: t('Close', 'إغلاق'), icon: const Icon(Icons.close_rounded, color: _ink), onPressed: () => Navigator.maybePop(context)),
          title: Text(t('Workshop', 'الورشة'), style: const TextStyle(fontWeight: FontWeight.w700, color: _ink)),
          actions: [
            if (widget.forPhoto)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: FilledButton(
                  onPressed: a.parts.isEmpty ? null : _toPhoto,
                  style: FilledButton.styleFrom(backgroundColor: brand.copper, foregroundColor: Colors.white, shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 16), minimumSize: const Size(0, 36)),
                  child: Text(t('Done', 'تم')),
                ),
              ),
            if (!widget.forPhoto)
            TextButton.icon(
              onPressed: _showBuilds,
              icon: const Icon(Icons.flag_outlined, color: _ink, size: 20),
              label: Text('${done.length}/5', style: brand.mono(13, weight: 600)),
            ),
            IconButton(tooltip: t('Undo', 'تراجع'), onPressed: _undo.isEmpty ? null : () => _restore(_undo, _redo), icon: const Icon(Icons.undo_rounded, color: _ink)),
            IconButton(tooltip: t('Redo', 'إعادة'), onPressed: _redo.isEmpty ? null : () => _restore(_redo, _undo), icon: const Icon(Icons.redo_rounded, color: _ink)),
            IconButton(
              tooltip: t('Turn', 'لف'),
              onPressed: () => _turnTo(nearestView.next == IsoView.top ? IsoView.frontRight : nearestView.next),
              icon: const Icon(Icons.threesixty_rounded, color: _ink),
            ),
            IconButton(tooltip: t('Top view', 'من فوق'), onPressed: () => _turnTo(IsoView.top), icon: Icon(pitch == math.pi / 2 ? Icons.view_in_ar_rounded : Icons.grid_view_rounded, color: _ink)),
          ],
        ),
        body: Column(children: [
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              stage = Size(c.maxWidth, c.maxHeight);
              return DragTarget<String>(
                onAcceptWithDetails: (d) {
                  final box = context.findRenderObject() as RenderBox;
                  addPart(d.data, at: box.globalToLocal(d.offset) + const Offset(40, 40));
                },
                builder: (context, _, __) => Stack(children: [
                  Positioned.fill(
                    child: Listener(
                      onPointerDown: (e) => downLocal = e.localPosition,
                      child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: _tap,
                      onLongPressStart: _longPress,
                      onScaleStart: _start,
                      onScaleUpdate: _update,
                      onScaleEnd: _end,
                      child: CustomPaint(painter: _StagePainter(this)),
                    ),
                    ),
                  ),
                  if (a.parts.isEmpty && guide == null)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(t('Tap or drag a part from the shelf below.\nBring two parts together: green rings snap, red rings say why not.', 'اضغط أو اسحب قطعة من الرف تحت.\nقرّب قطعتين: الحلقات الخضراء تركب، والحمراء تقول ليش لا.'),
                            textAlign: TextAlign.center, style: TextStyle(color: _ink.withValues(alpha: 0.55), fontSize: 15, height: 1.5)),
                      ),
                    ),
                  if (guide != null) Positioned(top: 8, left: 10, right: 10, child: _card()),
                  if (pill != null)
                    Positioned(
                      top: guide != null ? null : 10, bottom: guide != null ? 34 : null, left: 16, right: 16,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                          decoration: BoxDecoration(color: pillBad ? portBad : _ink, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 14, offset: Offset(0, 5))]),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(pillBad ? Icons.block_rounded : Icons.check_circle_rounded, color: Colors.white, size: 18),
                            const SizedBox(width: 8),
                            Flexible(child: Text(pill!, style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.35, fontWeight: FontWeight.w500))),
                          ]),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 12, bottom: 10,
                    child: Text(pitch == math.pi / 2 ? t('Top', 'من فوق') : (ar ? nearestView.labelAr : nearestView.label), style: TextStyle(color: _ink.withValues(alpha: 0.55), fontWeight: FontWeight.w600)),
                  ),
                ]),
              );
            }),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: sel != null ? _partBar(sel) : _shelf(),
          ),
        ]),
      ),
    );
  }

  Widget _shelf() => Container(
        height: 118,
        decoration: const BoxDecoration(color: Color(0xFFFBF7EC), border: Border(top: BorderSide(color: paperGrid, width: 1.5))),
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
          children: [
            for (final p in guide == null ? parts : [for (final (id, _) in guide!.parts) partById(id)])
              Draggable<String>(
                data: p.id,
                feedback: SizedBox(width: 90, height: 90, child: CustomPaint(painter: PartPainter(p.build(p.defaultSize), IsoView.frontRight))),
                childWhenDragging: Opacity(opacity: 0.35, child: _shelfItem(p)),
                child: GestureDetector(onTap: () => addPart(p.id), child: _shelfItem(p)),
              ),
          ],
        ),
      );

  Widget _shelfItem(PartDef p) => Container(
        width: 86,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(color: paper, borderRadius: BorderRadius.circular(14), border: Border.all(color: paperGrid, width: 1.5)),
        child: Column(children: [
          Expanded(child: Padding(padding: const EdgeInsets.all(8), child: CustomPaint(size: Size.infinite, painter: PartPainter(p.build(p.defaultSize), IsoView.frontRight)))),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 7),
            child: Text(ar ? p.ar : p.en, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _ink)),
          ),
        ]),
      );

  Widget _partBar(Placed p) {
    final sizes = p.def.sizes.length > 1 ? p.def.sizes : const <String>[];
    final allowed = a.allowedSizes(p.uid);
    Widget act(IconData i, String label, VoidCallback on) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              HapticFeedback.selectionClick();
              on();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(i, color: _ink, size: 23), const SizedBox(height: 3), Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _ink))]),
            ),
          ),
        );
    return Container(
      decoration: const BoxDecoration(color: Color(0xFFFBF7EC), border: Border(top: BorderSide(color: paperGrid, width: 1.5))),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: Text('${ar ? p.def.ar : p.def.en} · ${p.def.label(p.size)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, color: _ink))),
          TextButton(onPressed: () => setState(() => selected = null), child: Text(t('Done', 'تم'), style: const TextStyle(color: _ink, fontWeight: FontWeight.w700))),
        ]),
        if (sizes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Wrap(spacing: 8, children: [
              for (final s in sizes)
                ChoiceChip(
                  label: Text(s),
                  selected: p.size == s,
                  onSelected: allowed.contains(s)
                      ? (_) {
                          _snapshot();
                          HapticFeedback.selectionClick();
                          setState(() => p.size = s);
                        }
                      : null,
                  selectedColor: _ink,
                  labelStyle: TextStyle(color: p.size == s ? paper : _ink, fontWeight: FontWeight.w600),
                  backgroundColor: paper,
                  side: const BorderSide(color: paperGrid),
                  showCheckmark: false,
                ),
              if (allowed.length == 1 && sizes.length > 1)
                Padding(padding: const EdgeInsets.only(top: 8), child: Text(t('Unjoin it to change size', 'افصلها عشان تغيّر المقاس'), style: TextStyle(fontSize: 12, color: _ink.withValues(alpha: 0.55)))),
            ]),
          ),
        Row(children: [
          act(Icons.rotate_90_degrees_cw_rounded, t('Rotate 90°', 'لف ٩٠°'), () {
            _snapshot();
            setState(() => a.rotate(p.uid));
          }),
          act(Icons.copy_rounded, t('Copy', 'نسخ'), () {
            _snapshot();
            setState(() => selected = a.copy(p.uid).uid);
          }),
          act(Icons.delete_outline_rounded, t('Delete', 'حذف'), () {
            _snapshot();
            setState(() {
              a.remove(p.uid);
              selected = null;
            });
          }),
        ]),
      ]),
    );
  }
}

class _StagePainter extends CustomPainter {
  _StagePainter(this.s);
  final _WorkshopViewState s;

  @override
  void paint(Canvas canvas, Size size) {
    // Engineering paper: a 24 px grid with a stronger line every 5.
    final grid = Paint()..color = paperGrid.withValues(alpha: 0.55);
    final major = Paint()
      ..color = paperGrid
      ..strokeWidth = 1.2;
    for (var x = 0.0, i = 0; x < size.width; x += 24, i++) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), i % 5 == 0 ? major : grid);
    }
    for (var y = 0.0, i = 0; y < size.height; y += 24, i++) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), i % 5 == 0 ? major : grid);
    }

    final cam = s.cam;
    // Per part, far to near (then per face inside each part, in Mesh.paint).
    final order = s.a.parts.values.toList()..sort((x, y) => s._depth(x).compareTo(s._depth(y)));
    for (final p in order) {
      final origin = s.toScreen(s._shown(p));
      s.meshOf(p).paint(canvas, cam, origin: origin, scale: s.scale);
      if (p.uid == s.selected) {
        final b = s.meshOf(p).projectedBounds(cam);
        final r = Rect.fromLTRB(origin.dx + b.left * s.scale, origin.dy + b.top * s.scale, origin.dx + b.right * s.scale, origin.dy + b.bottom * s.scale).inflate(8);
        _dashed(canvas, RRect.fromRectAndRadius(r, const Radius.circular(10)), const Color(0xFFE8743A)); // copper: the selection
      }
    }

    // Port rings: free ports of what's being dragged (or selected), the candidate pair in green or red,
    // and joined ports as small dark dots.
    final dragging = s.g == _Gesture.part && s.dragUid != null;
    final focus = dragging ? s.a.group(s.dragUid!) : (s.selected == null ? <String>{} : s.a.group(s.selected!));
    final c = s.candidate;
    for (final p in s.a.parts.values) {
      for (final port in p.ports) {
        final e = End(p.uid, port.id);
        final at = s.toScreen(s._shown(p) + port.pos.turn(p.turns));
        if (!s.a.isFree(e)) {
          canvas.drawCircle(at, 3.5, Paint()..color = _ink);
          continue;
        }
        final inPair = c != null && (c.$1 == e || c.$2 == e);
        if (inPair) {
          final col = c.$3.ok ? portOk : portBad;
          canvas.drawCircle(at, 15, Paint()..color = col.withValues(alpha: 0.22));
          canvas.drawCircle(at, 9, Paint()..color = Colors.white);
          canvas.drawCircle(at, 9, Paint()
            ..color = col
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3);
        } else if (focus.contains(p.uid) || dragging) {
          canvas.drawCircle(at, 6, Paint()..color = Colors.white);
          canvas.drawCircle(at, 6, Paint()
            ..color = portIdle
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
        }
      }
    }

    // The snap "clack": a green ring that widens and fades where the two ports met.
    if (s._flash.isAnimating && s._flashAt != null) {
      final k = Curves.easeOut.transform(s._flash.value);
      canvas.drawCircle(s.toScreen(s._flashAt!), 10 + 26 * k, Paint()
        ..color = portOk.withValues(alpha: (1 - k) * 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3);
    }
  }

  void _dashed(Canvas canvas, RRect r, Color c) {
    final path = Path()..addRRect(r);
    final paint = Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 10) {
        canvas.drawPath(m.extractPath(d, math.min(d + 5, m.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => true;
}


extension on _WorkshopViewState {
  void _showBuilds() {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: brand.warmPaper,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => Directionality(
        textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(t('Guided builds', 'تمارين التركيب'), style: brand.display(22)),
              const SizedBox(height: 4),
              Text(t('Five builds from the plant. Each step checks itself.', 'خمس تركيبات من المصنع. كل خطوة تتأكد من نفسها.'), style: brand.ui(14, color: brand.graphiteSoft)),
              const SizedBox(height: 12),
              for (final b in builds)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: guide?.n == b.n ? brand.paperDeep : brand.warmPaper,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: brand.paperLine, width: 1.5)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        Navigator.pop(c);
                        startBuild(b);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(children: [
                          Container(
                            width: 34, height: 34, alignment: Alignment.center,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: done.contains(b.n) ? brand.copper : brand.paperDeep, border: Border.all(color: done.contains(b.n) ? brand.copper : brand.paperLine, width: 1.5)),
                            child: done.contains(b.n) ? const Icon(Icons.check_rounded, color: Colors.white, size: 20) : Text('${b.n}', style: brand.mono(14, weight: 700)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(ar ? b.ar : b.en, style: brand.ui(15, weight: 600)),
                              const SizedBox(height: 2),
                              Text(ar ? b.teachesAr : b.teachesEn, style: brand.ui(12.5, color: brand.graphiteSoft, height: 1.35)),
                            ]),
                          ),
                          Icon(ar ? Icons.chevron_left_rounded : Icons.chevron_right_rounded, color: brand.aluminiumGrey),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  /// The card above the stage: one step at a time, then the check question, then the tick.
  Widget _card() {
    final b = guide!;
    final total = b.steps.length;
    Widget body;
    if (!asking) {
      final ok = stepDone;
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          for (var i = 0; i < total; i++)
            Container(
              width: 18, height: 4, margin: const EdgeInsetsDirectional.only(end: 4),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), color: i < stepAt || (i == stepAt && ok) ? brand.copper : brand.paperLine),
            ),
          const Spacer(),
          Text(t('Step ${stepAt + 1} of $total', 'خطوة ${stepAt + 1} من $total'), style: brand.mono(11.5, color: brand.graphiteSoft)),
        ]),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: Icon(ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, key: ValueKey(ok), color: ok ? brand.copper : brand.aluminiumGrey, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(ar ? b.steps[stepAt].ar : b.steps[stepAt].en, style: brand.ui(15.5, weight: 500, height: 1.4))),
        ]),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FilledButton(
            onPressed: ok ? nextStep : null,
            style: FilledButton.styleFrom(backgroundColor: brand.copper, disabledBackgroundColor: brand.paperLine, foregroundColor: Colors.white, disabledForegroundColor: brand.aluminiumGrey, shape: const StadiumBorder(), minimumSize: const Size(96, 40)),
            child: Text(stepAt == total - 1 ? t('Check', 'تحقق') : t('Next', 'التالي'), style: brand.ui(14.5, weight: 600, color: ok ? Colors.white : brand.aluminiumGrey)),
          ),
        ),
      ]);
    } else {
      final q = b.check;
      final choices = ar ? q.choicesAr : q.choicesEn;
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(finished ? t('Build done', 'خلصت التركيبة') : t('Quick check', 'سؤال سريع'), style: brand.mono(11.5, color: brand.graphiteSoft)),
        const SizedBox(height: 6),
        Text(ar ? q.ar : q.en, style: brand.display(17, weight: 650)),
        const SizedBox(height: 10),
        for (var i = 0; i < choices.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: OutlinedButton(
              onPressed: finished ? null : () => answer(i),
              style: OutlinedButton.styleFrom(
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                side: BorderSide(color: picked == i ? (i == q.answer ? brand.copper : portBad) : brand.paperLine, width: picked == i ? 2 : 1.5),
                backgroundColor: picked == i && i == q.answer ? brand.copper.withValues(alpha: 0.12) : brand.warmPaper,
                foregroundColor: brand.graphite,
              ),
              child: Row(children: [
                Text(String.fromCharCode(65 + i), style: brand.mono(13, weight: 700, color: brand.graphiteSoft)),
                const SizedBox(width: 10),
                Expanded(child: Text(choices[i], style: brand.ui(14.5, weight: 500))),
                if (picked == i) Icon(i == q.answer ? Icons.check_rounded : Icons.close_rounded, size: 18, color: i == q.answer ? brand.copper : portBad),
              ]),
            ),
          ),
        if (picked != null && !finished) Text(t('Not quite. Have another look.', 'مو بالضبط. حاول مرة ثانية.'), style: brand.ui(13.5, color: portBad, weight: 500)),
        if (finished) ...[
          Text(ar ? q.whyAr : q.whyEn, style: brand.ui(13.5, color: brand.graphiteSoft)),
          const SizedBox(height: 4),
          Text(ar ? b.resultAr : b.resultEn, style: brand.ui(13.5, weight: 500)),
          const SizedBox(height: 8),
          Row(children: [
            TextButton(onPressed: () => _set(() => guide = null), child: Text(t('Close', 'إغلاق'), style: brand.ui(14, weight: 600, color: brand.graphite))),
            const Spacer(),
            if (b.n < builds.length)
              FilledButton(
                onPressed: () => startBuild(builds[b.n]),
                style: FilledButton.styleFrom(backgroundColor: brand.copper, shape: const StadiumBorder()),
                child: Text(t('Build ${b.n + 1}', 'التركيبة ${b.n + 1}'), style: brand.ui(14.5, weight: 600, color: Colors.white)),
              ),
          ]),
        ],
      ]);
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: brand.warmPaper, borderRadius: BorderRadius.circular(18), border: Border.all(color: brand.paperLine, width: 1.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: brand.graphite, borderRadius: BorderRadius.circular(8)),
            child: Text(t('BUILD ${b.n}', 'تركيبة ${b.n}'), style: brand.mono(11, weight: 700, color: brand.warmPaper)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(ar ? b.ar : b.en, maxLines: 1, overflow: TextOverflow.ellipsis, style: brand.ui(13.5, weight: 600))),
          InkResponse(onTap: () => _set(() => guide = null), radius: 18, child: const Icon(Icons.close_rounded, size: 20, color: brand.graphiteSoft)),
        ]),
        const SizedBox(height: 10),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: SlideTransition(position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(anim), child: child)),
          child: KeyedSubtree(key: ValueKey('$stepAt/$asking/$finished'), child: body),
        ),
      ]),
    );
  }
}


extension on _WorkshopViewState {
  /// Done from the photo: the whole assembly at the angle he left it, on transparent, plus its description.
  Future<void> _toPhoto() async {
    final cam = this.cam;
    Rect? box;
    for (final p in a.parts.values) {
      final o = cam.project(p.pos);
      final b = meshOf(p).projectedBounds(cam).shift(o);
      box = box == null ? b : box.expandToInclude(b);
    }
    final r = box!; // cm, in the picture plane
    final k = math.min(3.0, 1600 / math.max(r.width, r.height)); // px per cm, at most 1600 px a side
    final w = (r.width * k).ceil(), h = (r.height * k).ceil();
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    final order = a.parts.values.toList()..sort((x, y) => _depth(x).compareTo(_depth(y)));
    for (final p in order) {
      meshOf(p).paint(c, cam, origin: (cam.project(p.pos) - r.topLeft) * k, scale: k);
    }
    final img = await rec.endRecording().toImage(w, h);
    final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    HapticFeedback.mediumImpact();
    if (mounted) Navigator.pop(context, WorkshopResult(png, a.describe(), [r.width, r.height]));
  }
}
