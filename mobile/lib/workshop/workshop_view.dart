// The Workshop: snap real plant equipment together on engineering paper. One finger on a part drags it (and
// everything joined to it); near a free port the rings glow green (it will snap) or red (with the plain
// reason). One finger on empty paper moves the view; two fingers zoom, twist to turn and slide up or down to tilt; the cube, a right-drag or Shift-drag turns it too. Motion follows Apple's
// fluid-interface rules: 1:1 tracking from the grab point, critically damped springs that start from the
// current value, momentum projected to the nearest view, a haptic tick on the same frame as the snap.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerSignalEvent, PointerScrollEvent, PointerScaleEvent, kSecondaryMouseButton, kMiddleMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../brand.dart' as brand;
import '../chat.dart' show ChatHome;
import 'assembly.dart';
import 'builds.dart';
import 'drawn.dart';
import 'flow.dart';
import 'gallery.dart' show PartPainter, thumbMesh;
import 'iso.dart';
import 'my_parts.dart';
import 'parts.dart';
import 'routing.dart';
import 'show.dart';
import 'sketch.dart';
import 'surface.dart';
import '../export.dart' show give, hasMouse;
import '../raster.dart' show dataUrl, decode, forClaude, png;

part 'draw_view.dart';
part 'show_view.dart';

const _ink = outlineInk;

class WorkshopView extends StatefulWidget {
  const WorkshopView({super.key, this.arabic = false, this.forPhoto = false, this.recognise});
  final bool arabic;
  /// Asks Claude which Workshop parts are in his photo: {parts: [{part, size, count, seen}], reply}.
  final Future<Map<String, dynamic>> Function()? recognise;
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

enum _Gesture { none, part, pan, zoom, quickZoom, orbit, link, draw, pull }

/// The pan that keeps the stage point [at] where it is while the scale goes from [s0] to [s1]
/// ([base] is the stage's origin before panning). Pinch, wheel, double-tap and the buttons all use it.
Offset zoomPan({required Offset at, required Offset base, required Offset pan, required double s0, required double s1}) => at - base - (at - base - pan) / s0 * s1;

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
  int _fingers = 0; // on the glass now
  double startYaw = 0, startPitch = 0, startScale = 1;
  double _twist = 0, _lastRotation = 0;
  bool _undecided = false; // two fingers down, not yet clear whether they pinch, twist or tilt
  Offset startPan = Offset.zero;
  (End, End, Verdict)? candidate;

  // Springs. All start from the value on screen now, so they can be interrupted and re-aimed.
  // Smoothness: per-frame changes (a drag, a pinch, a spring) repaint only the stage through [_tick]. The screen
  // around it (strip, inspector, header) is rebuilt only when something it shows changes, like the view's name.
  final _tick = ValueNotifier<int>(0);
  String? _shownView;
  void _ping() {
    if (viewName != _shownView) {
      _shownView = viewName;
      setState(() {});
    } else {
      _tick.value++;
    }
  }

  // Gliding to a standard view: yaw and pitch together, on one spring.
  double _turnY0 = 0, _turnY1 = 0, _turnP0 = 0, _turnP1 = 0;
  late final AnimationController _turnAnim = AnimationController.unbounded(vsync: this)
    ..addListener(() {
      final k = _turnAnim.value;
      _turn(_turnY0 + (_turnY1 - _turnY0) * k, _turnP0 + (_turnP1 - _turnP0) * k);
      _ping();
    })
    ..addStatusListener((s) {
      if (s != AnimationStatus.completed) return;
      _fitAfterTurn ? _fit() : _keepInView();
      _fitAfterTurn = false;
    });
  // Exploded view: 0 = together, 1 = every join slid apart. A critically damped spring, about 400 ms.
  late final AnimationController _explode = AnimationController.unbounded(vsync: this)..addListener(_ping);
  bool exploded = false, _shooting = false; // _shooting: drawing a picture or film off screen, without labels
  bool panelOpen = true, guideOpen = false; // the tray can fold to a handle; the guide shows one line until tapped
  bool _wide = false; // landscape phone or desktop: the tray is a rail at the side
  bool looking = false; // Recognise is reading his photo
  int libTab = 0, inspTab = 0; // bottom strip: parts | builds; inspector: overview | specs | ports
  final find = TextEditingController(); // the shelf's search box
  bool finding = false;
  Family? shelf; // which kind of equipment the parts strip shows (null = all)
  Map<String, V3> _explodeOff = {};
  late final AnimationController _settle = AnimationController(vsync: this)..addListener(_onSettle);
  Map<String, V3> _settleFrom = {};
  late final AnimationController _flash = AnimationController(vsync: this, duration: Duration(milliseconds: 420))..addListener(_ping);
  V3? _flashAt;
  late final AnimationController _shake = AnimationController(vsync: this, duration: Duration(milliseconds: 320))..addListener(_ping);
  String? _shakeUid;
  // Zoom buttons and "fit": scale and pan glide together to the target on one critically damped spring.
  late final AnimationController _view = AnimationController(vsync: this)..addListener(_onView);
  double _viewS0 = 1, _viewS1 = 1;
  Offset _viewP0 = Offset.zero, _viewP1 = Offset.zero;
  void _onView() {
    final k = _view.value;
    scale = _viewS0 + (_viewS1 - _viewS0) * k;
    pan = Offset.lerp(_viewP0, _viewP1, k)!;
    _ping();
  }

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
  (String, VoidCallback)? pillAct; // a button in the pill, e.g. "Add reducer"

  // Measure mode: tap two parts, see the distance between their nearest connection points.
  bool measuring = false;
  String? mA, mB;

  bool get ar => widget.arabic;

  @override
  void initState() {
    super.initState();
    loadDone().then((d) {
      if (mounted) setState(() => done = d);
    });
    // Saving starts only once the draft is in, or a quick open-and-close would save an empty table over it.
    // His own parts go in first (this phone's copy is instant), so a table holding one opens with it.
    loadMyPartsLocal().catchError((_) {}).whenComplete(() {
      _loadDraft();
      loadMyPartsRemote().then((changed) {
        if (!changed || !mounted) return;
        _meshes.clear();
        setState(() => a.loadJson(a.toJson())); // parts that were waiting for their shape now draw
      }).catchError((_) {});
    });
  }

  // ---------- autosave: his build is never lost on close, a crash or a call ----------
  Timer? _autosave;
  final _strip = ScrollController();
  String _saved = '';
  bool _loaded = false;
  String get _draftKey => widget.forPhoto ? 'workshop.draft.photo' : 'workshop.draft';

  String get _slot => widget.forPhoto ? 'photo' : 'free';

  /// This phone's copy opens at once; the server's copy (from another device) replaces it only if it is newer
  /// and he hasn't touched the table in the meantime. A slow or sleeping server never blocks him or his autosave.
  Future<void> _loadDraft() async {
    Map<String, dynamic>? local;
    try {
      final kept = await SharedPreferences.getInstance(), raw = kept.getString(_draftKey);
      ground = grounds.firstWhere((g) => g.id == kept.getString(_groundKey), orElse: () => grounds.first);
      if (raw != null) local = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {}
    if (local != null) _apply(local);
    _loaded = true;
    if (mounted) _autosave = Timer.periodic(const Duration(seconds: 2), (_) => _saveDraft());
    try {
      final remote = await Api.i.get('/api/workshop/$_slot').timeout(const Duration(seconds: 20));
      final untouched = _body() == _saved || (local == null && a.parts.isEmpty);
      if (remote is Map<String, dynamic> && remote['a'] != null && ((remote['at'] as num?) ?? 0) > ((local?['at'] as num?) ?? 0) && untouched) {
        _apply(remote);
      }
    } catch (_) {
      // Offline or slow: this phone's copy will do.
    }
  }

  void _apply(Map<String, dynamic> j) {
    if (!mounted) return;
    try {
      a.loadJson(j['a'] as Map<String, dynamic>);
      yaw = (j['yaw'] as num).toDouble();
      pitch = (j['pitch'] as num).toDouble();
      scale = (j['scale'] as num).toDouble();
      pan = Offset((j['px'] as num).toDouble(), (j['py'] as num).toDouble());
      _saved = _body();
      setState(() {});
    } catch (_) {
      // An unreadable draft: start clean rather than not open.
    }
  }

  String _body() => jsonEncode({'a': a.toJson(), 'yaw': yaw, 'pitch': pitch, 'scale': scale, 'px': pan.dx, 'py': pan.dy});

  Future<void> _saveDraft() async {
    // A guided build is the lesson's table, not his: it never overwrites his own build.
    if (!_loaded || guide != null || _lifts.isNotEmpty) return; // mid-move, its pipes are off the table
    final body = _body();
    if (body == _saved) return;
    _saved = body;
    final j = jsonDecode(body) as Map<String, dynamic>..['at'] = DateTime.now().millisecondsSinceEpoch;
    await (await SharedPreferences.getInstance()).setString(_draftKey, jsonEncode(j));
    // Offline: forget that it was saved, so the 2-second autosave sends it again until the server has it.
    Api.i.put('/api/workshop/$_slot', j).catchError((_) {
      _saved = '';
      return null;
    });
  }

  Progress get progress => Progress(a, refusals);
  bool get stepDone => guide != null && !asking && guide!.steps[stepAt].done(progress);

  void _set(VoidCallback f) => setState(f);

  void startBuild(Build b) {
    if (a.parts.isNotEmpty) _say(t('Fresh table. Undo brings your last build back.', 'طاولة جديدة. «تراجع» يرجّع شغلك السابق.'));
    _snapshot();
    a.loadJson({'next': 1, 'parts': [], 'joins': []});
    refusals.clear();
    HapticFeedback.selectionClick();
    setState(() {
      guide = b;
      libTab = 0; // straight to this build's parts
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
  Camera? _cam;
  Camera get cam => (_cam != null && _cam!.yaw == yaw && _cam!.pitch == pitch) ? _cam! : (_cam = Camera.angles(yaw, pitch));
  Offset get centre => Offset(stage.width / 2, stage.height * 0.46) + pan;

  @override
  void dispose() {
    _autosave?.cancel();
    _wheelRest?.cancel();
    if (_lifts.isNotEmpty) {
      if (a.relay(_lifts) != null) a.loadJson(jsonDecode(_undo.removeLast()) as Map<String, dynamic>);
      _lifts = [];
    }
    _saveDraft();
    _turnAnim.dispose();
    _settle.dispose();
    _view.dispose();
    _explode.dispose();
    _flash.dispose();
    _shake.dispose();
    _ticker.dispose();
    super.dispose();
  }

  // ---------- model helpers ----------

  // The pencil (draw_view.dart).
  _Pen? pen; // what he is drawing now
  String penDn = 'DN100';
  final ink = <V3>[]; // the stroke, on the table
  V3 _penAt = V3.zero, _penN = const V3(0, 1, 0); // the plane he draws on
  (int, V3, V3)? pulling; // the handle in his hand
  Drawn? _pullFrom;
  bool _fitAfterTurn = false;

  // ---------- Run: see the finished build work ----------
  Sim? sim; // non-null while it runs
  final level = <String, double>{}; // how full each tank is, 0..1
  double clock = 0; // seconds it has been running
  double _lastTick = 0;
  bool halted = false; // a tank ran full or empty: it stopped by itself
  late final Ticker _ticker = createTicker((t) {
    final now = t.inMicroseconds / 1e6, dt = (now - _lastTick).clamp(0.0, 0.1);
    _lastTick = now;
    final s = sim;
    if (s == null || s.turning.isEmpty) return;
    clock += dt;
    for (final MapEntry(key: uid, value: way) in s.fills.entries) {
      final v = level[uid] = ((level[uid] ?? (way < 0 ? 0.8 : 0.15)) + way * dt * 0.05).clamp(0.0, 1.0);
      if ((way > 0 && v >= 1) || (way < 0 && v <= 0)) {
        final full = way > 0, p = a.parts[uid]!;
        _ticker.stop();
        HapticFeedback.mediumImpact();
        halted = true;
        setState(() => sim = Sim()
          ..problems.add(full
              ? (en: 'The ${p.en.toLowerCase()} is full, so the pump stopped. Press Run to start again.', ar: '${p.ar} امتلى، فوقفت المضخة. اضغط «شغّل» تعيدها.')
              : (en: 'The ${p.en.toLowerCase()} is empty, so the pump stopped. Press Run to start again.', ar: '${p.ar} فضى، فوقفت المضخة. اضغط «شغّل» تعيدها.')));
        return;
      }
    }
    _tick.value++;
  });

  void toggleRun() {
    HapticFeedback.mediumImpact();
    if (exploded) toggleExplode();
    _ticker.stop();
    setState(() {
      selected = null;
      pill = null;
      measuring = false;
      linkFrom = null;
      if (sim != null && !halted) {
        sim = null;
        return;
      }
      halted = false;
      level.clear();
      clock = 0;
      sim = simulate(a);
    });
    if (sim != null) {
      _lastTick = 0;
      _ticker.start();
    }
  }

  Widget _runCard() {
    final s = sim!, good = s.problems.isEmpty;
    final words = [if (s.story != null) s.story!, ...s.problems].map((w) => ar ? w.ar : w.en).join(' ').trim();
    final hasValve = a.parts.values.any((p) => valves.contains(p.partId));
    return Material(
      color: brand.paperRaised,
      elevation: 3,
      shadowColor: const Color(0x33000000),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(good ? Icons.play_circle_fill_rounded : Icons.error_rounded, size: 20, color: good ? portOk : portBad),
          const SizedBox(width: 9),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(words, textDirection: ar ? TextDirection.rtl : TextDirection.ltr, style: brand.ui(13.5, weight: 600, color: brand.graphite)),
              const SizedBox(height: 2),
              Text(
                [if (hasValve) t('Tap a valve to open or close it.', 'اضغط المحبس تفتحه أو تسكّره.'), t('Shows the path, not real pressures.', 'يوضّح المسار، مو ضغط حقيقي.')].join(' '),
                textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
                style: brand.ui(11.5, color: brand.graphite.withValues(alpha: 0.72)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  // ---------- pipes that lay themselves ----------
  String? linkFrom; // "Connect" was pressed on this part: the next part he taps gets a pipe to it
  End? linkEnd, linkTo; // dragging a pipe out of a joint, and the joint under the finger
  Offset linkAt = Offset.zero;
  List<LiftedRun> _lifts = []; // pipes taken up while an end is being moved

  Offset _joint(End e) {
    final p = a.parts[e.uid]!;
    return toScreen(_shown(p) + p.out(p.port(e.port).pos));
  }

  End? _nearestOpen(Offset at, Iterable<String> uids, double within) {
    End? best;
    for (final e in uids.expand(a.openPipes)) {
      final d = (_joint(e) - at).distance;
      if (d < within) {
        within = d;
        best = e;
      }
    }
    return best;
  }

  String _noRoute(String why) => ar ? (why == tooClose ? 'ما في مجال للأكواع. بعّد القطعتين شوي.' : 'المقاسات بعيدة عن بعض، ما في مسلوب يوصلهم. غيّر مقاس وحدة.') : why;

  void _connect(String from, String to, {End? start, End? end}) {
    linkFrom = null;
    final pair = start != null && end != null ? (start, end) : a.bestPair(from, to, start: start);
    if (pair == null) {
      final open = a.openPipes(from).isNotEmpty && a.openPipes(to).isNotEmpty;
      return _say(open ? _noRoute(tooClose) : t('That part has no open pipe joint.', 'هالقطعة ما فيها وصلة أنبوب فاضية.'), bad: true);
    }
    _snapshot();
    final before = a.parts.length;
    final why = a.connect(pair.$1, pair.$2);
    if (why != null) {
      _undo.removeLast();
      return _say(_noRoute(why), bad: true);
    }
    HapticFeedback.mediumImpact();
    final laid = a.parts.values.skip(before).toList();
    final len = laid.where((p) => p.partId == 'pipe-straight').fold(0.0, (v, p) => v + pipeSpec(p.size).$2);
    final bends = laid.where((p) => p.partId == 'pipe-elbow-90').length;
    _flashAt = a.parts[pair.$2.uid]!.worldPos(a.parts[pair.$2.uid]!.port(pair.$2.port));
    _flash.forward(from: 0);
    _say(t('Connected: ${cm(len)} of pipe, $bends elbows.', 'تم التوصيل: \u2066${cm(len)}\u2069 أنبوب و$bends أكواع.'));
    setState(() => selected = null);
  }

  /// The pipes to a part he moved or turned, laid again; with no room for them it goes back where it was.
  void _relay() {
    final why = a.relay(_lifts);
    _lifts = [];
    if (why == null) return;
    a.loadJson(jsonDecode(_undo.removeLast()) as Map<String, dynamic>);
    HapticFeedback.heavyImpact();
    _say(_noRoute(why), bad: true);
  }

  Mesh meshOf(Placed p) => _meshes.putIfAbsent('${p.partId}|${p.size}|${p.turns}|${p.up}|${p.paint}|${p.wear}', () {
        if (_meshes.length > 400) Future.microtask(_meshes.clear); // pulling a side makes a new one each step
        final m = p.def.build(p.size);
        return dressed(p.turns == 0 && p.up == 0 ? m : Mesh([for (final f in m.faces) f.map(p.out)]), p.paint, p.wear);
      });

  V3 _shown(Placed p) {
    // Where a part is drawn: its model position, plus any settling or shaking still under way.
    var v = p.pos;
    final from = _settleFrom[p.uid];
    if (from != null) v = v + (from - p.pos) * (1 - _settle.value);
    final ex = _explodeOff[p.uid];
    if (ex != null && _explode.value != 0) v = v + ex * _explode.value;
    if (_shakeUid != null && a.group(_shakeUid!).contains(p.uid)) {
      final k = _shake.value;
      v = v + V3(math.sin(k * math.pi * 6) * (1 - k) * 6 / scale * 2, 0, 0);
    }
    return v;
  }

  Offset toScreen(V3 w) => centre + cam.project(w) * scale;

  void _glide(double s, Offset p) {
    _turnAnim.stop(); // both move the pan: one at a time
    _viewS0 = scale;
    _viewP0 = pan;
    _viewS1 = s.clamp(0.25, 6.0);
    _viewP1 = p;
    _view.value = 0;
    _view.animateWith(_critical(0.32));
    HapticFeedback.selectionClick();
  }

  /// Zoom about the middle of the paper, keeping what is there in the middle.
  void _zoomBy(double f, {Offset? at}) {
    final s = (scale * f).clamp(0.25, 6.0);
    _glide(s, zoomPan(at: at ?? _base, base: _base, pan: pan, s0: scale, s1: s));
  }

  bool get isTop => pitch > math.pi / 2 - 0.03;
  bool get isBelow => pitch < -0.03;
  String get viewName => isTop ? t('Top', 'من فوق') : isBelow ? t('From below', 'من تحت') : pitch < 0.12 ? t('Side', 'من الجنب') : (ar ? nearestView.labelAr : nearestView.label);

  /// The point the view turns about: what he is working on, kept where it is on the screen. (It used to turn about
  /// one fixed spot on the floor, so a build standing away from that spot swung right off the screen.)
  V3 _pivot = V3.zero;
  void _pickPivot() {
    V3 middle(Iterable<Placed> ps) {
      var lo = const V3(double.infinity, double.infinity, double.infinity), hi = lo * -1;
      for (final p in ps) {
        final (a, b) = meshOf(p).bounds;
        final o = _shown(p), x = o + a, y = o + b;
        lo = V3(math.min(lo.x, x.x), math.min(lo.y, x.y), math.min(lo.z, x.z));
        hi = V3(math.max(hi.x, y.x), math.max(hi.y, y.y), math.max(hi.z, y.z));
      }
      return (lo + hi) * 0.5;
    }

    if (a.parts.isEmpty) {
      _pivot = V3.zero;
      return;
    }
    final view = Offset.zero & stage;
    final sel = a.parts[selected];
    final all = middle(a.parts.values);
    if (sel != null && view.contains(toScreen(middle([sel])))) {
      _pivot = middle([sel]);
    } else if (view.contains(toScreen(all))) {
      _pivot = all;
    } else {
      // Zoomed in on one corner of a big build: the part nearest the middle of the screen.
      double off(Placed p) => (toScreen(middle([p])) - view.center).distance;
      _pivot = middle([a.parts.values.reduce((x, y) => off(x) <= off(y) ? x : y)]);
    }
  }

  /// Set the camera angle, with [_pivot] staying where it is on the screen. Down to 80° from underneath.
  void _turn(double y, double p) {
    final at = toScreen(_pivot);
    yaw = y;
    pitch = p.clamp(-1.4, math.pi / 2);
    pan += at - toScreen(_pivot);
  }

  /// Turn with the hand, by [d] pixels of drag: the near side follows it sideways, down looks more from above.
  void _orbit(Offset d, [double perPx = 0.008]) {
    _turn(yaw - d.dx * perPx, pitch + d.dy * perPx);
    _ping();
  }

  bool _mouseTurning = false;
  Timer? _wheelRest;

  Offset get _base => Offset(stage.width / 2, stage.height * 0.46);

  /// Where the whole build is on screen now (null: empty table).
  Rect? _screenBox([Iterable<Placed>? only]) {
    Rect? box;
    for (final p in only ?? a.parts.values) {
      final b = meshOf(p).projectedBounds(cam).shift(cam.project(_shown(p)));
      final r = Rect.fromLTRB(b.left * scale, b.top * scale, b.right * scale, b.bottom * scale).shift(centre);
      box = box == null ? r : box.expandToInclude(r);
    }
    return box;
  }

  @visibleForTesting
  Rect? get buildOnScreen => _screenBox();
  @visibleForTesting
  void showAll() => _fit();

  /// "Out in space": after a pan or pinch leaves nothing of the build on the table, glide it back into view.
  void _keepInView() {
    final r = _screenBox();
    if (r != null && !r.overlaps((Offset.zero & stage).deflate(48))) _fit();
  }

  /// Everything he built, centred and as large as fits.
  void _fit() {
    if (a.parts.isEmpty) return _glide(1.8, Offset.zero);
    Rect? box;
    for (final p in a.parts.values) {
      final b = meshOf(p).projectedBounds(cam).shift(cam.project(_shown(p)));
      box = box == null ? b : box.expandToInclude(b);
    }
    final r = box!;
    // Capped, so one small part isn't blown up to fill the phone.
    final s = math.min(stage.width * 0.78 / math.max(r.width, 1), stage.height * 0.55 / math.max(r.height, 1)).clamp(0.25, math.max(3.0, scale)).toDouble();
    _glide(s, -r.center * s);
  }

  void _snapshot() {
    if (exploded) {
      // He is changing the assembly: put it back together first, so nothing is edited in pieces.
      exploded = false;
      _explode.value = 0;
    }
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

  void _say(String text, {bool bad = false, (String, VoidCallback)? act, bool stay = false}) {
    final seq = ++_pillSeq;
    setState(() {
      pill = text;
      pillBad = bad;
      pillAct = act;
    });
    if (stay) return;
    Future.delayed(Duration(milliseconds: act != null ? 6500 : 3200), () {
      if (mounted && _pillSeq == seq) setState(() => pill = null);
    });
  }

  /// The two points measured between: the closest pair of connection points (a pipe end to a pipe end),
  /// or the parts' centres when one has none.
  (V3, V3)? get measurePts {
    final pa = a.parts[mA], pb = a.parts[mB];
    if (pa == null || pb == null) return null;
    List<V3> pts(Placed p) {
      if (p.ports.isNotEmpty) return [for (final x in p.ports) p.worldPos(x)];
      final (lo, hi) = meshOf(p).bounds;
      return [p.pos + (lo + hi) * 0.5];
    }
    (V3, V3)? best;
    for (final x in pts(pa)) {
      for (final y in pts(pb)) {
        if (best == null || (x - y).length < (best.$1 - best.$2).length) best = (x, y);
      }
    }
    return best;
  }

  void _measureTap(String? hit) {
    if (hit == null) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (mA == null || mB != null) {
        mA = hit;
        mB = null;
      } else if (hit != mA) {
        mB = hit;
      }
    });
    final m = measurePts;
    if (m == null) return _say(t('Now tap the second part.', 'الحين اضغط القطعة الثانية.'), stay: true);
    final d = m.$2 - m.$1, across = math.sqrt(d.x * d.x + d.z * d.z);
    String n(double v) => '\u2066${cm(v)}\u2069'; // isolated, so "3.42 m" stays in order inside Arabic
    _say(t('${cm(d.length)} apart · ${cm(across)} across · ${cm(d.y.abs())} up/down', 'المسافة ${n(d.length)} · أفقي ${n(across)} · رأسي ${n(d.y.abs())}'), stay: true);
  }

  // ---------- hit testing ----------

  /// The front-most part under [local], tested against its drawn faces.
  String? partAt(Offset local) {
    final order = _farToNear().reversed; // nearest first
    for (final p in order) {
      final origin = toScreen(_shown(p));
      for (final f in meshOf(p).faces) {
        final path = Path()..addPolygon([for (final q in f.pts) origin + cam.project(q) * scale], true);
        if (path.contains(local)) return p.uid;
      }
    }
    // A finger is wider than a pipe: take the nearest part whose drawn edge is within 24 px.
    String? near;
    var best = 24.0;
    for (final p in order) {
      final origin = toScreen(_shown(p));
      for (final f in meshOf(p).faces) {
        final pts = [for (final q in f.pts) origin + cam.project(q) * scale];
        for (var i = 0; i < pts.length; i++) {
          final d = _segDist(local, pts[i], pts[(i + 1) % pts.length]);
          if (d < best) {
            best = d;
            near = p.uid;
          }
        }
      }
    }
    return near;
  }

  static double _segDist(Offset p, Offset a, Offset b) {
    final ab = b - a, l2 = ab.distanceSquared;
    if (l2 == 0) return (p - a).distance;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / l2).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }

  /// The parts far to near, exactly where a plane separates them (a joint is one).
  List<Placed> _farToNear() {
    final ps = a.parts.values.toList(), at = {for (var i = 0; i < ps.length; i++) ps[i].uid: i};
    return [
      for (final i in drawOrder([
        for (final p in ps)
          () {
            final (lo, hi) = meshOf(p).bounds;
            final o = _shown(p);
            return (o + lo, o + hi);
          }()
      ], cam, joints: {for (final j in a.joins) (at[j.a.uid]!, at[j.b.uid]!): a.parts[j.a.uid]!.worldFacing(a.parts[j.a.uid]!.port(j.a.port))}))
        ps[i]
    ];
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
    if (_mouseTurning) return; // a right-drag: the Listener turns the view
    _twist = _lastRotation = 0;
    _view.stop();
    _turnAnim.stop(); // grab it mid-turn: it stays where it is
    // [downLocal] only belongs to a first finger's own drag. A finger left on the glass when the other lifts
    // off a pinch starts a new gesture: it pans from where it is now and never grabs a part. (It used to start
    // from where a finger first touched, so the view jumped "into space" or the pump came along with it.)
    final fresh = d.pointerCount == 1 && downLocal != null;
    lastLocal = startLocal = fresh ? downLocal! : d.localFocalPoint;
    downLocal = null;
    startYaw = yaw;
    startPitch = pitch;
    startScale = scale;
    startPan = pan;
    _pickPivot();
    if (d.pointerCount > 1) {
      g = _Gesture.zoom;
      _undecided = true;
      return;
    }
    if (HardwareKeyboard.instance.isShiftPressed) {
      g = _Gesture.orbit; // a laptop without an easy right-drag
      return;
    }
    if (pen != null) {
      g = pen == _Pen.joint ? _Gesture.pan : _Gesture.draw;
      if (g == _Gesture.draw) _penDown(startLocal);
      return;
    }
    if (fresh && _grabHandle(startLocal)) return;
    // Double-tap and hold, then slide: zoom with one thumb, as in Maps.
    if (fresh && now().difference(_lastTap).inMilliseconds < 320 && (startLocal - _lastTapAt).distance < 40) {
      g = _Gesture.quickZoom;
      return;
    }
    // From an open joint of the part he picked: pull a pipe out of it.
    final from = fresh && selected != null && a.parts.containsKey(selected) ? _nearestOpen(startLocal, [selected!], 18) : null;
    if (from != null) {
      g = _Gesture.link;
      linkEnd = from;
      linkAt = startLocal;
      HapticFeedback.selectionClick();
      setState(() {});
      return;
    }
    final hit = fresh ? partAt(startLocal) : null;
    if (hit != null) {
      _snapshot();
      g = _Gesture.part;
      dragUid = hit;
      _lifts = a.lift(hit);
      _settle.stop();
      _settleFrom = {};
      if (selected != hit) HapticFeedback.selectionClick();
      setState(() => selected = hit);
    } else {
      g = _Gesture.pan;
      if (selected != null) setState(() => selected = null);
    }
  }

  void _update(ScaleUpdateDetails d) {
    if (_mouseTurning) return;
    // Two fingers side by side: the reported angle can hop by a whole turn on the slightest wobble, which used to
    // spin the build out of sight. Add up the small steps instead.
    final step = d.rotation - _lastRotation;
    _twist += math.atan2(math.sin(step), math.cos(step));
    _lastRotation = d.rotation;
    if (d.pointerCount > 1 && g != _Gesture.zoom) {
      if (g == _Gesture.part && _undo.isNotEmpty) {
        // The first finger landed on a part, but this is a pinch: the part goes back, nothing was edited.
        a.loadJson(jsonDecode(_undo.removeLast()) as Map<String, dynamic>);
        _lifts = [];
      }
      linkEnd = linkTo = null;
      ink.clear();
      if (g == _Gesture.pull) _pullDone();
      if (g != _Gesture.orbit) {
        g = _Gesture.zoom;
        _undecided = true;
        startScale = scale;
        startPan = pan;
        startLocal = lastLocal = d.localFocalPoint;
        candidate = null;
      }
    }
    // Two fingers sliding up or down together, without spreading or twisting: tilt the view, as in Maps.
    if (g == _Gesture.zoom && _undecided) {
      final moved = d.localFocalPoint - startLocal;
      if ((d.scale - 1).abs() > 0.05 || _twist.abs() > 0.1) {
        _undecided = false;
      } else if (moved.distance > 14) {
        _undecided = false;
        if (moved.dy.abs() > moved.dx.abs() * 1.4) {
          g = _Gesture.orbit;
          lastLocal = d.localFocalPoint;
        }
      }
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
        candidate = c;
        _ping();
      case _Gesture.draw:
        _penMove(d.localFocalPoint);
      case _Gesture.pull:
        _pull(d.localFocalPoint);
      case _Gesture.link:
        linkAt = d.localFocalPoint;
        final to = _nearestOpen(linkAt, a.parts.keys.where((u) => u != linkEnd!.uid), 44);
        if (to != null && to != linkTo) HapticFeedback.selectionClick();
        linkTo = to;
        _ping();
      case _Gesture.pan:
        // The paper slides with the finger, like a map. (It used to turn the scene, so a missed grab spun everything.)
        pan = startPan + (d.localFocalPoint - startLocal);
        _ping();
      case _Gesture.zoom:
        // Zoom about the fingers: the point that was under them when the pinch began stays under them
        // (it used to drift towards the middle of the screen), and two fingers moving together pan.
        final ns = (startScale * d.scale).clamp(0.25, 6.0);
        yaw = startYaw;
        pitch = startPitch;
        pan = zoomPan(at: startLocal, base: _base, pan: startPan, s0: startScale, s1: ns) + (d.localFocalPoint - startLocal);
        scale = ns;
        // Two fingers twisting turn the scene with them (a twist under ~6° is just an unsteady pinch).
        if (_twist.abs() > 0.1) _turn(startYaw + (_twist - 0.1 * _twist.sign) * (pitch < 0 ? -1 : 1), startPitch);
        _ping();
      case _Gesture.orbit:
        _orbit(d.localFocalPoint - lastLocal);
        lastLocal = d.localFocalPoint;
      case _Gesture.quickZoom:
        // Down zooms in, up zooms out, about the spot he tapped.
        final ns = (startScale * math.exp((d.localFocalPoint.dy - startLocal.dy) / 150)).clamp(0.25, 6.0);
        pan = zoomPan(at: startLocal, base: _base, pan: startPan, s0: startScale, s1: ns);
        scale = ns;
        _ping();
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
            final pm = a.parts[mover.uid]!.port(mover.port).size, pt = a.parts[target.uid]!.port(target.port).size;
            final (lo, hi) = dnAll.indexOf(pm) < dnAll.indexOf(pt) ? (pm, pt) : (pt, pm);
            final red = '$hi>$lo';
            _say(verdict.reason!, bad: true, act: dnAll.contains(pm) && dnAll.contains(pt) && partById('pipe-reducer').sizes.contains(red) ? (t('Add reducer', 'ركّب مسلوب'), () {
              addPart('pipe-reducer', size: red);
              setState(() => pill = null);
            }) : null);
          }
        }
        candidate = null;
        g = _Gesture.none;
        if (_lifts.isNotEmpty) _relay();
        setState(() {});
      case _Gesture.draw:
        g = _Gesture.none;
        _penUp();
      case _Gesture.pull:
        g = _Gesture.none;
        _pullDone();
      case _Gesture.link:
        final from = linkEnd!, to = linkTo, on = to?.uid ?? partAt(linkAt);
        g = _Gesture.none;
        linkEnd = linkTo = null;
        setState(() {});
        if (on != null && on != from.uid) _connect(from.uid, on, start: from, end: to);
      case _Gesture.pan:
        // A flick carries on a little and settles (projected momentum, critically damped).
        final v = d.velocity.pixelsPerSecond;
        if (v.distance > 200) {
          _view.stop();
          _viewS0 = _viewS1 = scale;
          _viewP0 = pan;
          _viewP1 = pan + v * 0.18;
          _view.value = 0;
          _view.animateWith(_critical(0.35));
        }
        g = _Gesture.none;
        Future.delayed(Duration(milliseconds: 420), () {
          if (mounted && g == _Gesture.none) _keepInView();
        });
      case _Gesture.zoom || _Gesture.quickZoom || _Gesture.orbit:
        g = _Gesture.none; // the view stays exactly as he left it
        _keepInView();
      default:
        g = _Gesture.none;
    }
  }

  void _pullDone() {
    pulling = null;
    if (_lifts.isNotEmpty) _relay();
    setState(() {});
  }

  void _lifted() {
    if (_mouseTurning) {
      _mouseTurning = false;
      _keepInView();
      return;
    }
    _fingers = math.max(0, _fingers - 1);
  }

  /// Which way he is looking, always in the corner: drag it to turn (one thumb is enough), tap it for a straight view.
  Widget _cube() => Tooltip(
        message: t('Drag to turn, tap to straighten', 'اسحبه يلف المنظر، واضغطه يعدّله'),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) {
            _view.stop();
            _turnAnim.stop();
            _pickPivot();
          },
          onPanUpdate: (d) => _orbit(d.delta, 0.016),
          onPanEnd: (_) => _keepInView(),
          onTap: () {
            final straight = (yaw - Camera.yawOf(nearestView)).remainder(2 * math.pi).abs() < 0.02 && (pitch - Camera.isoPitch).abs() < 0.02;
            final next = IsoView.values[(nearestView.index + 1) % 4];
            _turnTo(straight ? next : nearestView);
          },
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(color: brand.paperRaised.withValues(alpha: 0.9), shape: BoxShape.circle, border: Border.all(color: brand.paperLine)),
            child: RepaintBoundary(child: CustomPaint(painter: _CubePainter(this))),
          ),
        ),
      );

  void _onSettle() {
    if (_settle.isCompleted) _settleFrom = {};
    _ping();
  }

  /// Mouse wheel and trackpad pinch (a laptop): zoom about the pointer, like the pinch.
  void _wheel(PointerSignalEvent e) {
    final f = switch (e) {
      PointerScrollEvent(:final scrollDelta) => math.exp(-scrollDelta.dy / 500),
      PointerScaleEvent(:final scale) => scale,
      _ => 1.0,
    };
    if (f == 1.0) return;
    _view.stop();
    final ns = (scale * f).clamp(0.25, 6.0);
    pan = zoomPan(at: e.localPosition, base: _base, pan: pan, s0: scale, s1: ns);
    scale = ns;
    _ping();
    _wheelRest?.cancel();
    _wheelRest = Timer(const Duration(milliseconds: 350), _keepInView);
  }

  /// Critically damped spring (no bounce) whose "response" is [seconds], like Apple's damping 1.0.
  SpringSimulation _critical(double seconds) {
    final k = math.pow(2 * math.pi / seconds, 2).toDouble();
    return SpringSimulation(SpringDescription(mass: 1, stiffness: k, damping: 2 * math.sqrt(k)), 0, 1, 0);
  }

  // Double-tap: zoom in twice as close about that spot; when already close, back out to everything.
  // Timed here, not with onDoubleTap, which would hold every single tap back ~300 ms.
  DateTime Function() now = DateTime.now; // tests bring their own clock
  DateTime _lastTap = DateTime(0);
  Offset _lastTapAt = Offset.zero;
  void _tap(TapUpDetails d) {
    if (pen != null) return pen == _Pen.joint ? _placeJoint(d.localPosition) : null;
    final now = this.now();
    final twice = now.difference(_lastTap).inMilliseconds < 320 && (d.localPosition - _lastTapAt).distance < 40;
    _lastTap = twice ? DateTime(0) : now;
    _lastTapAt = d.localPosition;
    if (twice) {
      scale > 3.2 ? _fit() : _zoomBy(2, at: d.localPosition);
      return;
    }
    final hit = partAt(d.localPosition);
    if (measuring) return _measureTap(hit);
    final link = linkFrom;
    if (link != null && a.parts.containsKey(link)) {
      if (hit != null && hit != link) return _connect(link, hit);
      setState(() {
        linkFrom = null;
        pill = null;
      });
      return;
    }
    if (sim != null && !halted && hit != null && valves.contains(a.parts[hit]!.partId)) {
      _snapshot();
      HapticFeedback.mediumImpact();
      setState(() {
        a.parts[hit]!.closed = !a.parts[hit]!.closed;
        sim = simulate(a);
      });
      if (!_ticker.isActive) {
        _lastTick = 0;
        _ticker.start();
      }
      return;
    }
    if (hit != selected) HapticFeedback.selectionClick();
    setState(() {
      selected = hit;
      if (a.parts[hit]?.partId == 'drawn' && inspTab == 0) inspTab = 1; // what he drew: straight to its sizes
    });
  }

  /// Long-press on a joint: the two parts come apart.
  void _longPress(LongPressStartDetails d) {
    if (pen != null) return;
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

  void _rotateSel(String uid) {
    _snapshot();
    HapticFeedback.selectionClick();
    _lifts = a.lift(uid);
    a.rotate(uid);
    _relay();
    setState(() {});
  }

  void _copySel(String uid) {
    _snapshot();
    HapticFeedback.selectionClick();
    setState(() => selected = a.copy(uid).uid);
  }

  void _deleteSel(String uid) {
    _snapshot();
    HapticFeedback.mediumImpact();
    setState(() {
      a.remove(uid);
      selected = null;
    });
    _say(t('Deleted. Undo brings it back.', 'انحذفت. رجوع يردها.'));
  }

  /// The selected part's own action bar, floating just above it (never under the finger), following it as the
  /// view moves. Hidden while it is being dragged.
  Widget _floatBar() {
    final p = a.parts[selected];
    if (p == null || pen != null || g == _Gesture.part || g == _Gesture.pull || stage == Size.zero) return SizedBox.shrink();
    final b = meshOf(p).projectedBounds(cam).shift(cam.project(_shown(p)));
    final r = Rect.fromLTRB(centre.dx + b.left * scale, centre.dy + b.top * scale, centre.dx + b.right * scale, centre.dy + b.bottom * scale);
    final open = a.openPipes(p.uid).isNotEmpty && a.parts.length > 1;
    final w = (open ? 5 : 4) * 44.0 + 12;
    const h = 48.0;
    final x = (r.center.dx - w / 2).clamp(8.0, math.max(8.0, stage.width - w - 8)).toDouble();
    // Above the part; if that is off the top, below it.
    final top = guide != null ? 66.0 : 8.0; // clear of the one-line guide
    final y = r.top - h - 12 >= top ? r.top - h - 12 : math.max(top, math.min(r.bottom + 12, stage.height - h - 70)).toDouble();
    Widget b2(IconData i, String tip, VoidCallback on) => IconButton(tooltip: tip, onPressed: on, icon: Icon(i, size: 21, color: brand.warmPaper), visualDensity: VisualDensity.compact);
    return Positioned(
      left: x,
      top: y,
      child: Material(
        color: brand.graphite,
        elevation: 6,
        shadowColor: Color(0x55000000),
        shape: StadiumBorder(),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (open)
              b2(Icons.polyline_outlined, t('Connect with pipe', 'وصّل بأنبوب'), () {
                HapticFeedback.selectionClick();
                linkFrom = p.uid;
                _say(t('Now tap the part to connect it to.', 'الحين اضغط القطعة اللي توصلها.'), stay: true);
              }),
            b2(Icons.rotate_90_degrees_cw_rounded, t('Rotate 90°', 'لف ٩٠°'), () => _rotateSel(p.uid)),
            b2(Icons.straighten_rounded, t('Size', 'المقاس'), () => setState(() => inspTab = 1)),
            b2(Icons.copy_rounded, t('Copy', 'نسخ'), () => _copySel(p.uid)),
            b2(Icons.delete_outline_rounded, t('Delete', 'حذف'), () => _deleteSel(p.uid)),
          ]),
        ),
      ),
    );
  }

  String _runText(Placed p) {
    if (p.def.family != Family.pipework || a.group(p.uid).length < 2) return '';
    final (len, fit) = a.run(p.uid);
    return t('\nConnected run: ${cm(len)} of pipe, $fit fittings.', '\nالخط الموصول: ${cm(len)} أنابيب، $fit قطع.');
  }

  Widget _chip(String label, bool on, VoidCallback? tap) => ChoiceChip(
        label: Text(label, style: brand.mono(12.5, weight: 600, color: on ? brand.warmPaper : brand.graphite)),
        selected: on,
        onSelected: tap == null ? null : (_) => tap(),
        selectedColor: brand.graphite,
        backgroundColor: brand.warmPaper,
        side: BorderSide(color: brand.paperLine, width: 1.5),
        showCheckmark: false,
      );

  Widget _rowLabel(String text) => Padding(padding: EdgeInsets.only(top: 10, bottom: 4), child: Text(text, style: brand.mono(10.5, weight: 700, color: brand.aluminiumGrey).copyWith(letterSpacing: 1.2)));

  void _setSize(Placed p, String s) {
    _snapshot();
    HapticFeedback.selectionClick();
    setState(() => p.size = s);
  }

  /// A straight pipe: bore and length chosen apart, and any length typed in.
  List<Widget> _pipeSpecs(Placed p, bool free) {
    final (dn, len) = pipeSpec(p.size);
    return [
      _rowLabel(t('BORE', 'القطر')),
      Wrap(spacing: 8, runSpacing: 6, children: [for (final d in dnAll) _chip(dnLabel(d), d == dn, free ? () => _setSize(p, '$d@${len.round()}') : null)]),
      _rowLabel(t('LENGTH', 'الطول')),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final l in const [50.0, 100.0, 200.0, 300.0, 600.0]) _chip(cm(l), l == len, free ? () => _setSize(p, '$dn@${l.round()}') : null),
        _chip(t('Other…', 'غيره…'), !const [50.0, 100.0, 200.0, 300.0, 600.0].contains(len), free ? () => _typeLength(p, dn, len) : null),
      ]),
      if (!free) Padding(padding: EdgeInsets.only(top: 6), child: Text(t('Unjoin it to change size', 'افصلها عشان تغيّر المقاس'), style: brand.ui(12, color: brand.graphiteSoft))),
    ];
  }

  Future<void> _typeLength(Placed p, String dn, double len) async {
    final c = TextEditingController(text: len.round().toString());
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t('Pipe length (cm)', 'طول الأنبوب (سم)')),
        content: TextField(controller: c, autofocus: true, keyboardType: TextInputType.number, decoration: InputDecoration(suffixText: 'cm', helperText: t('10 to 1200 cm', 'من ١٠ إلى ١٢٠٠ سم'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, double.tryParse(c.text.trim())), child: Text(t('Set', 'تم'))),
        ],
      ),
    );
    if (v == null || !mounted) return;
    _setSize(p, '$dn@${v.clamp(10, 1200).round()}');
  }

  static const _mats = ['Galvanised', 'Carbon steel', 'Stainless 316', 'HDPE'];
  static const _matsAr = ['مجلفن', 'حديد كربوني', 'ستانلس ٣١٦', 'بلاستيك HDPE'];
  static const _schs = ['Sch 10', 'Sch 40', 'Sch 80'];

  /// Material and wall schedule: they go into the picture's description and, later, the parts list.
  List<Widget> _matSpecs(Placed p) => [
        _rowLabel(t('MATERIAL', 'المادة')),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (var i = 0; i < _mats.length; i++)
            _chip(ar ? _matsAr[i] : _mats[i], p.mat == _mats[i], () {
              _snapshot();
              setState(() => p.mat = p.mat == _mats[i] ? null : _mats[i]);
            }),
        ]),
        _rowLabel(t('SCHEDULE', 'سماكة الجدار')),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final x in _schs)
            _chip(x, p.sch == x, () {
              _snapshot();
              setState(() => p.sch = p.sch == x ? null : x);
            }),
        ]),
      ];

  /// Its colour and condition. A thing drawn by hand already has its colour above.
  List<Widget> _lookSpecs(Placed p) {
    void put(VoidCallback f) {
      _snapshot();
      HapticFeedback.selectionClick();
      setState(f);
    }

    return [
      if (p.partId != 'drawn') ...[
        _rowLabel(t('PAINT', 'الصبغ')),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final MapEntry(key: name, value: c) in drawnColours.entries)
            if (!const {'concrete', 'wood', 'brick'}.contains(name)) _dot(name, c, p.paint == name, () => put(() => p.paint = p.paint == name ? null : name)),
        ]),
      ],
      _rowLabel(t('CONDITION', 'الحالة')),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final (id, en, ar) in const [(null, 'New', 'جديد'), ('used', 'Used', 'مستعمل'), ('rust', 'Rusty', 'مصدّي')])
          if (id != 'rust' || p.wear == 'rust' || !grainy(p.def.build(p.size).faces)) // concrete and wood don't rust
            _chip(t(en, ar), p.wear == id, () => put(() => p.wear = id)),
      ]),
      SizedBox(height: 10),
    ];
  }

  Widget _dot(String name, Color c, bool on, VoidCallback tap) => Semantics(
        button: true,
        selected: on,
        label: name,
        child: InkWell(
          customBorder: CircleBorder(),
          onTap: tap,
          child: Container(width: 34, height: 34, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: on ? brand.copper : brand.paperLine, width: on ? 3 : 1.5))),
        ),
      );

  /// What the build stands on. Remembered on this phone.
  Ground ground = grounds.first;
  static const _groundKey = 'workshop.ground';

  Future<void> _pickGround() async {
    final g = await showModalBottomSheet<Ground>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t('Ground', 'الأرضية'), style: brand.display(20, weight: 650)),
            SizedBox(height: 14),
            Wrap(spacing: 12, runSpacing: 14, children: [
              for (final g in grounds)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => Navigator.pop(c, g),
                  child: SizedBox(
                    width: 104,
                    child: Column(children: [
                      Container(
                        height: 72,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14)),
                        foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: g == ground ? brand.copper : brand.paperLine, width: g == ground ? 3 : 1.5)),
                        child: CustomPaint(painter: _SwatchPainter(g, brand.darkMode), child: SizedBox.expand()),
                      ),
                      SizedBox(height: 6),
                      Text(t(g.en, g.ar), textAlign: TextAlign.center, style: brand.ui(12.5, weight: 600, color: brand.graphite)),
                    ]),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
    if (g == null || !mounted) return;
    setState(() => ground = g);
    (await SharedPreferences.getInstance()).setString(_groundKey, g.id);
  }

  String _label(End e) => '${a.parts[e.uid]!.en.toLowerCase()} (${a.parts[e.uid]!.port(e.port).type.label})';

  // ---------- actions ----------

  void addPart(String partId, {Offset? at, String? size}) {
    _snapshot();
    V3 pos;
    if (at != null) {
      pos = cam.unproject((at - centre) / scale, 0);
    } else {
      // In view, a little above the middle; stepped towards the viewer until it overlaps nothing.
      final (lo, hi) = partById(partId).build(partById(partId).defaultSize).bounds;
      pos = cam.unproject((Offset(stage.width / 2, stage.height * (guide != null ? 0.55 : 0.45)) - centre) / scale, 0) - (lo + hi) * 0.5 + V3(0, (lo + hi).y * 0.5, 0);
      bool clashes(V3 at) => a.parts.values.any((o) {
            final (olo, ohi) = meshOf(o).bounds;
            return at.x + lo.x < o.pos.x + ohi.x && at.x + hi.x > o.pos.x + olo.x && at.z + lo.z < o.pos.z + ohi.z && at.z + hi.z > o.pos.z + olo.z;
          });
      final step = cam.unproject(Offset(0, 1), 0) - cam.unproject(Offset.zero, 0); // "down the screen" on the floor
      for (var i = 0; i < 12 && clashes(pos); i++) {
        pos = pos + step.unit * (math.max(hi.z - lo.z, hi.x - lo.x) * 0.5 + 25);
      }
    }
    // Every new part rests on the floor (a hoist hangs from its top hook, so it would sink through it).
    final sz = size ?? partById(partId).defaultSize;
    final low = partById(partId).build(sz).bounds.$1.y;
    final p = a.add(partId, V3(pos.x, -low, pos.z), size: sz);
    // With a part selected, a tapped part joins straight onto its next free joint: no dragging small rings on a phone.
    final to = selected;
    final joined = at == null && to != null && a.parts.containsKey(to) ? a.attach(p.uid, to) : null;
    if (joined != null) {
      _flashAt = a.parts[to]!.worldPos(a.parts[to]!.port(joined.$2.port));
      _flash.forward(from: 0);
      HapticFeedback.mediumImpact();
      _say(t('Joined: ${_label(joined.$1)} to ${_label(joined.$2)}. Tap another part to keep going.', 'تم الوصل. اضغط قطعة ثانية تكمل.'));
    } else {
      HapticFeedback.selectionClick();
      // Didn't fit: say why, from the same rules a drag uses, so he knows what to add in between.
      final free = to == null || !a.parts.containsKey(to) ? null : a.parts[to]!.ports.map((x) => End(to, x.id)).where(a.isFree).firstOrNull;
      if (at == null && free != null && p.ports.isNotEmpty) {
        final why = a.check(End(p.uid, p.ports.first.id), free).reason;
        if (why != null) _say(t('Placed loose. $why', 'انحطت بروحها، ما تركب على القطعة المختارة.'), bad: true, act: a.openPipes(p.uid).isEmpty || a.openPipes(to!).isEmpty ? null : (t('Connect with pipe', 'وصّل بأنبوب'), () => _connect(to, p.uid)));
      }
    }
    setState(() => selected = p.uid);
    // Never out of sight: stepped clear of other parts, it may have landed off the table.
    final box = _screenBox([p]);
    final room = (Offset.zero & stage).deflate(12);
    if (box != null && room.intersect(box) != box) _fit(); // any of it off screen: show it all
  }

  void _turnTo(IsoView v) => v == IsoView.top ? _glideTo(yaw, isTop ? Camera.isoPitch : math.pi / 2) : _glideTo(Camera.yawOf(v), Camera.isoPitch);

  void _glideTo(double target, double toPitch) {
    HapticFeedback.selectionClick();
    _view.stop();
    _pickPivot();
    while (target - yaw > math.pi) {
      target -= 2 * math.pi;
    }
    while (yaw - target > math.pi) {
      target += 2 * math.pi;
    }
    _turnY0 = yaw;
    _turnY1 = target;
    _turnP0 = pitch;
    _turnP1 = toPitch;
    _turnAnim.value = 0;
    _turnAnim.animateWith(SpringSimulation(SpringDescription(mass: 1, stiffness: 260, damping: 2 * math.sqrt(260.0)), 0, 1, 0, snapToEnd: true));
  }

  IsoView get nearestView {
    final k = (((yaw - math.pi / 4) / (math.pi / 2)).round() % 4 + 4) % 4;
    return IsoView.values[k];
  }

  // ---------- build ----------
  // The look follows the reference he picked: warm drafting paper, a quiet technical header, floating controls,
  // a strip of parts and builds along the bottom, and an inspector with tabs for the selected part.

  static String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  static const _signature = {1: 'inspection-door', 2: 'gate-valve', 3: 'ladder', 4: 'chain-hoist', 5: 'grating-panel'};

  @override
  Widget build(BuildContext context) {
    if (guide != null) _noticeStep();
    if (sim != null && !halted) sim = simulate(a); // he may have changed something
    final sel = selected == null ? null : a.parts[selected];
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        backgroundColor: brand.warmPaper,
        body: SafeArea(
          bottom: false,
          child: LayoutBuilder(builder: (context, outer) {
            final wide = outer.maxWidth > outer.maxHeight && outer.maxWidth >= 560;
            _wide = wide;
            final table = Expanded(
              child: LayoutBuilder(builder: (context, c) {
                stage = Size(c.maxWidth, c.maxHeight);
                return DragTarget<String>(
                  onAcceptWithDetails: (d) {
                    final box = context.findRenderObject() as RenderBox;
                    addPart(d.data, at: box.globalToLocal(d.offset) + Offset(40, 40));
                  },
                  builder: (context, _, __) => Stack(children: [
                    Positioned.fill(
                      child: Listener(
                        key: const ValueKey('stage'),
                        onPointerDown: (e) {
                          if (e.buttons & (kSecondaryMouseButton | kMiddleMouseButton) != 0) {
                            _mouseTurning = true; // right-drag turns the view, whatever is under the mouse
                            _view.stop();
                            _turnAnim.stop();
                            _pickPivot();
                            return;
                          }
                          downLocal = ++_fingers == 1 ? e.localPosition : null;
                        },
                        onPointerMove: (e) {
                          if (_mouseTurning) _orbit(e.localDelta);
                        },
                        onPointerUp: (_) => _lifted(),
                        onPointerCancel: (_) => _lifted(),
                        onPointerSignal: _wheel,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: _tap,
                          onLongPressStart: _longPress,
                          onScaleStart: _start,
                          onScaleUpdate: _update,
                          onScaleEnd: _end,
                          // The paper is its own layer, drawn once; the stage repaints on [_tick] without a rebuild.
                          child: Stack(fit: StackFit.expand, children: [
                            RepaintBoundary(child: CustomPaint(painter: _PaperPainter(brand.darkMode))),
                            RepaintBoundary(child: CustomPaint(isComplex: true, willChange: true, painter: _StagePainter(this))),
                          ]),
                        ),
                      ),
                    ),
                    if (a.parts.isEmpty && guide == null && pen == null) _empty(),
                    if (guide != null) Positioned(top: 10, left: 12, right: 12, child: _card()),
                    if (sim != null) Positioned(top: guide != null ? 84 : 14, left: 14, right: 82, child: Align(alignment: Alignment.topLeft, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: _runCard()))),
                    if (pill != null)
                      Positioned(
                        bottom: 74, left: 16, right: 16, // just above the toolbar: never over the part or its action bar
                        child: Center(
                          child: Container(
                            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                            decoration: BoxDecoration(color: pillBad ? portBad : brand.graphite, borderRadius: BorderRadius.circular(18), boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 14, offset: Offset(0, 5))]),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(pillBad ? Icons.block_rounded : Icons.check_circle_rounded, color: pillBad ? Colors.white : brand.warmPaper, size: 18),
                              SizedBox(width: 8),
                              Flexible(child: Text(pill!, textDirection: ar ? TextDirection.rtl : null, style: brand.ui(14, weight: 500, color: pillBad ? Colors.white : brand.warmPaper, height: 1.35))),
                              if (pillAct != null) ...[
                                SizedBox(width: 8),
                                TextButton(
                                  onPressed: pillAct!.$2,
                                  style: TextButton.styleFrom(backgroundColor: Colors.white, foregroundColor: brand.graphite, shape: StadiumBorder(), padding: EdgeInsets.symmetric(horizontal: 12), minimumSize: Size(0, 34)),
                                  child: Text(pillAct!.$1, style: brand.ui(13, weight: 650, color: brand.graphite)),
                                ),
                              ],
                            ]),
                          ),
                        ),
                      ),
                    if (selected != null) Positioned.fill(child: ValueListenableBuilder<int>(valueListenable: _tick, builder: (c, _, __) => Stack(children: [_floatBar()]))),
                    Positioned(left: 0, right: 0, bottom: 14, child: pen != null ? const SizedBox.shrink() : Center(child: _controls())),
                    if (a.parts.isNotEmpty) Positioned(right: 12, top: guide != null ? 84 : 14, child: _cube()),
                    if (a.parts.isNotEmpty && MediaQuery.sizeOf(context).shortestSide >= 600) PositionedDirectional(end: 12, top: guide != null ? 152 : 82, child: _zoomPill()),
                  ]),
                );
              }),
            );
            return Column(children: [
              _header(),
              Expanded(child: wide ? Row(children: [table, _panel(sel, true)]) : Column(children: [table, _panel(sel, false)])),
            ]);
          }),
        ),
      ),
    );
  }

  /// The tray or the selected part's panel. On a phone held upright it sits under the table; on a wide screen it is
  /// a rail at the side. Either way it folds to a slim handle (his ask: "an arrow to hide it and bring it back").
  Widget _panel(Placed? sel, bool wide) {
    final content = pen != null ? _penPanel() : sel != null ? _inspector(sel) : _library();
    final label = sel != null ? (ar ? sel.ar : sel.en) : t('Parts', 'القطع');
    void toggle() {
      HapticFeedback.selectionClick();
      setState(() => panelOpen = !panelOpen);
    }

    if (wide) {
      return AnimatedContainer(
        duration: Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        width: panelOpen ? 340 : 56,
        decoration: BoxDecoration(color: brand.paperRaised, border: Border(left: BorderSide(color: brand.paperLine, width: 1.5))),
        child: ClipRect(
          child: panelOpen
              ? Column(children: [
                  Align(alignment: Alignment.centerLeft, child: IconButton(tooltip: t('Hide', 'إخفاء'), onPressed: toggle, icon: Icon(Icons.chevron_right_rounded, color: brand.graphite))),
                  Expanded(child: SingleChildScrollView(child: content)),
                ])
              : InkWell(
                  onTap: toggle,
                  child: Column(children: [
                    SizedBox(height: 10),
                    Icon(Icons.chevron_left_rounded, color: brand.graphite),
                    SizedBox(height: 10),
                    RotatedBox(quarterTurns: 3, child: Text(label, maxLines: 1, style: brand.ui(14, weight: 600))),
                  ]),
                ),
        ),
      );
    }
    final handle = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: toggle,
      onVerticalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if ((v > 120 && panelOpen) || (v < -120 && !panelOpen)) toggle();
      },
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(16, 6, 12, panelOpen ? 2 : 8 + MediaQuery.paddingOf(context).bottom),
        decoration: BoxDecoration(color: brand.paperRaised, border: Border(top: BorderSide(color: brand.paperLine, width: 1.5))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // One row: the grip in the middle, the fold arrow at the end.
          SizedBox(
            height: panelOpen ? 22 : 6,
            width: double.infinity,
            child: Stack(alignment: Alignment.center, children: [
              Container(width: 36, height: 4, decoration: BoxDecoration(color: brand.paperLine, borderRadius: BorderRadius.circular(2))),
              if (panelOpen) Positioned(right: 0, child: Icon(Icons.keyboard_arrow_down_rounded, color: brand.graphiteSoft, size: 24)),
            ]),
          ),
          if (!panelOpen)
            Padding(
              padding: EdgeInsets.only(top: 8),
              child: Row(children: [
                Icon(Icons.keyboard_arrow_up_rounded, color: brand.copper),
                SizedBox(width: 8),
                Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: brand.ui(15, weight: 600))),
                Text(t('Show', 'اعرض'), style: brand.ui(13, color: brand.graphiteSoft)),
              ]),
            ),
        ]),
      ),
    );
    return AnimatedSize(
      duration: Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: Column(mainAxisSize: MainAxisSize.min, children: [handle, if (panelOpen) content]),
    );
  }

  Widget _header() => Container(
        padding: EdgeInsetsDirectional.fromSTEB(4, _wide ? 2 : 8, 12, _wide ? 2 : 10),
        decoration: BoxDecoration(color: brand.warmPaper, border: Border(bottom: BorderSide(color: brand.paperLine, width: 1.5))),
        child: Row(children: [
          IconButton(tooltip: t('Close', 'إغلاق'), icon: Icon(Icons.close_rounded, color: brand.graphite), onPressed: _close),
          const brand.SnapMark(size: 34),
          SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(t('Workshop', 'الورشة'), maxLines: 1, overflow: TextOverflow.ellipsis, style: brand.display(19, weight: 700)),
              if (MediaQuery.sizeOf(context).shortestSide >= 600) ...[
                SizedBox(height: 2),
                Text(t('MARK · BUILD · PREVIEW', 'علّم · ركّب · شوف'), maxLines: 1, overflow: TextOverflow.fade, softWrap: false, style: brand.mono(9.5, weight: 500, color: brand.graphiteSoft).copyWith(letterSpacing: ar ? 0 : 1.6)),
              ],
            ]),
          ),
          if (widget.forPhoto)
            FilledButton(
              onPressed: a.parts.isEmpty ? null : _toPhoto,
              style: FilledButton.styleFrom(backgroundColor: brand.copper, foregroundColor: Colors.white, disabledBackgroundColor: brand.paperLine, shape: StadiumBorder(), padding: EdgeInsets.symmetric(horizontal: 18), minimumSize: Size(0, 38)),
              child: Text(t('Put on photo', 'على الصورة'), style: brand.ui(14, weight: 600, color: a.parts.isEmpty ? brand.aluminiumGrey : Colors.white)),
            )
          else if (a.parts.isNotEmpty)
            // Built something: one tap takes it to the chat and asks for the real thing.
            FilledButton.icon(
              onPressed: _toChat,
              style: FilledButton.styleFrom(backgroundColor: brand.copper, foregroundColor: Colors.white, shape: StadiumBorder(), padding: EdgeInsetsDirectional.fromSTEB(12, 0, 16, 0), minimumSize: Size(0, 38)),
              icon: Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(t('Make it real', 'خلها حقيقية'), style: brand.ui(14, weight: 600, color: Colors.white)),
            )
          else
            InkWell(
              onTap: _showBuilds,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: EdgeInsets.fromLTRB(10, 7, 10, 8),
                decoration: BoxDecoration(border: Border.all(color: brand.paperLine, width: 1.5), borderRadius: BorderRadius.circular(12)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.menu_book_rounded, size: 18, color: brand.graphite),
                  SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(t('BUILDS', 'تركيبات'), style: brand.mono(11, weight: 700).copyWith(letterSpacing: 1.2)),
                    SizedBox(height: 4),
                    SizedBox(
                      width: 58, height: 4,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(value: done.length / builds.length, backgroundColor: brand.paperLine, valueColor: AlwaysStoppedAnimation(brand.copper)),
                      ),
                    ),
                  ]),
                  SizedBox(width: 8),
                  Text('${done.length}/${builds.length}', style: brand.mono(12.5, weight: 700)),
                ]),
              ),
            ),
        ]),
      );

  // Arabic reads right to left here (so the full stop lands at the end), and it scrolls, so on a small phone
  // nothing slides under the toolbar.
  Widget _empty() => Directionality(textDirection: ar ? TextDirection.rtl : TextDirection.ltr, child: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(24, 20, 24, 104),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (widget.recognise != null) ...[
              FilledButton.icon(
                onPressed: looking ? null : _fromPhoto,
                style: FilledButton.styleFrom(backgroundColor: brand.copper, foregroundColor: Colors.white, disabledBackgroundColor: brand.copper.withValues(alpha: 0.7), shape: StadiumBorder(), padding: EdgeInsets.symmetric(horizontal: 20, vertical: 14)),
                icon: looking ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Icon(Icons.document_scanner_outlined),
                label: Text(looking ? t('Looking at your photo…', 'أشوف صورتك…') : t('Start from my photo', 'ابدأ من صورتي'), style: brand.ui(15.5, weight: 600, color: Colors.white)),
              ),
              SizedBox(height: 18),
            ],
            OutlinedButton.icon(
              onPressed: () => startDraw(_Pen.shape),
              style: OutlinedButton.styleFrom(side: BorderSide(color: brand.copper, width: 1.5), shape: StadiumBorder(), padding: EdgeInsets.symmetric(horizontal: 20, vertical: 13)),
              icon: Icon(Icons.draw_rounded, color: brand.copper),
              label: Text(t('Draw it by hand', 'ارسمها بإيدك'), style: brand.ui(15.5, weight: 600, color: brand.graphite)),
            ),
            SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _bringIn,
              style: OutlinedButton.styleFrom(side: BorderSide(color: brand.copper, width: 1.5), shape: StadiumBorder(), padding: EdgeInsets.symmetric(horizontal: 20, vertical: 13)),
              icon: Icon(Icons.add_a_photo_outlined, color: brand.copper),
              label: Text(t('Turn a sketch into 3D', 'حوّل رسمة إلى ثلاثي الأبعاد'), style: brand.ui(15.5, weight: 600, color: brand.graphite)),
            ),
            SizedBox(height: 18),
            Text(t('Or tap or drag a part from below.', 'أو اضغط أو اسحب قطعة من تحت.'), textAlign: TextAlign.center, style: brand.display(17, weight: 600)),
            SizedBox(height: 6),
            Text(t('Bring two parts together: green rings snap,\nred rings say why not.', 'قرّب قطعتين: الحلقات الخضراء تركب،\nوالحمراء تقول ليش لا.'), textAlign: TextAlign.center, style: brand.ui(14, color: brand.graphiteSoft, height: 1.45)),
            SizedBox(height: 22),
            // Real jobs from the plant: one tap starts the guided build, step by step.
            Text(t('OR BUILD A REAL JOB', 'أو ابنِ شغلة حقيقية'), style: brand.mono(11, weight: 700, color: brand.graphiteSoft).copyWith(letterSpacing: 1.4)),
            SizedBox(height: 10),
            Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
              for (final n in const [8, 9, 10, 11, 12])
                if (builds.where((b) => b.n == n).firstOrNull case final b?)
                  ActionChip(
                    onPressed: () => startBuild(b),
                    avatar: SizedBox(width: 22, height: 22, child: CustomPaint(painter: PartPainter(thumbMesh(partById(b.parts.first.$1), b.parts.first.$2), IsoView.frontRight))),
                    label: Text(ar ? b.ar : b.en),
                    labelStyle: brand.ui(13, weight: 600, color: brand.graphite),
                    backgroundColor: brand.paperRaised,
                    side: BorderSide(color: brand.copper.withValues(alpha: 0.55)),
                    shape: StadiumBorder(),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
            ]),
          ]),
        ),
      ));

  /// The floating control pill over the paper: undo, redo, turn, top view, explode (and share while exploded).
  Widget _controls() {
    Widget b(IconData i, String tip, VoidCallback? on, {bool hot = false}) => IconButton(
          tooltip: tip,
          onPressed: on,
          visualDensity: VisualDensity.compact,
          icon: Icon(i, size: 21, color: on == null ? brand.aluminiumGrey : (hot ? brand.copper : brand.graphite)),
        );
    Widget gap() => Container(width: 1, height: 22, color: brand.paperLine, margin: EdgeInsets.symmetric(horizontal: 2));
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: brand.paperRaised,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: brand.paperLine, width: 1.5),
        boxShadow: [BoxShadow(color: Color(0x1A3A2A14), blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        b(Icons.undo_rounded, t('Undo', 'تراجع'), _undo.isEmpty ? null : () => _restore(_undo, _redo)),
        b(Icons.redo_rounded, t('Redo', 'إعادة'), _redo.isEmpty ? null : () => _restore(_redo, _undo)),
        gap(),
        b(sim == null || halted ? Icons.play_arrow_rounded : Icons.stop_rounded, sim == null || halted ? t('Run', 'شغّل') : t('Stop', 'وقّف'), a.parts.isEmpty ? null : toggleRun, hot: a.parts.isNotEmpty),
        b(Icons.center_focus_strong_outlined, t('Show all', 'اعرض الكل'), a.parts.isEmpty ? null : _fit),
        b(Icons.straighten_rounded, t('Measure', 'قيس'), a.parts.length < 2 ? null : () {
          HapticFeedback.selectionClick();
          setState(() {
            measuring = !measuring;
            mA = mB = null;
            selected = null;
          });
          measuring ? _say(t('Tap the first part.', 'اضغط القطعة الأولى.'), stay: true) : setState(() => pill = null);
        }, hot: measuring),
        if (exploded) ...[
          gap(),
          b(Icons.unfold_less_rounded, t('Put back together', 'رجّعها'), toggleExplode, hot: true),
          b(Icons.ios_share_rounded, t('Share', 'مشاركة'), shareExploded),
        ],
        gap(),
        // The rest, one tap away instead of always on screen.
        PopupMenuButton<int>(
          tooltip: t('More', 'المزيد'),
          icon: Icon(Icons.more_horiz_rounded, size: 22, color: brand.graphite),
          color: brand.paperRaised,
          onSelected: (i) {
            switch (i) {
              case 0:
                _turnTo(nearestView.next == IsoView.top ? IsoView.frontRight : nearestView.next);
              case 1:
                _turnTo(IsoView.top);
              case 4:
                _glideTo(yaw, isBelow ? Camera.isoPitch : -Camera.isoPitch);
              case 2:
                toggleExplode();
              case 5:
                _pickGround();
              case 6:
                _openShow();
              case 3:
                _snapshot();
                a.loadJson({'next': 1, 'parts': [], 'joins': []});
                HapticFeedback.mediumImpact();
                setState(() => selected = null);
                _say(t('Table cleared. Undo brings it back.', 'فضّيت الطاولة. «تراجع» يرجّعها.'));
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 6, enabled: a.parts.isNotEmpty, child: ListTile(dense: true, leading: Icon(Icons.ios_share_rounded), title: Text(t('Share or export', 'شارك أو صدّر')))),
            PopupMenuItem(value: 0, child: ListTile(dense: true, leading: Icon(Icons.threesixty_rounded), title: Text(t('Turn the view', 'لف المنظر')))),
            PopupMenuItem(value: 1, child: ListTile(dense: true, leading: Icon(isTop ? Icons.view_in_ar_rounded : Icons.grid_view_rounded), title: Text(isTop ? t('3D view', 'منظر ثلاثي') : t('Top view', 'من فوق')))),
            PopupMenuItem(value: 4, child: ListTile(dense: true, leading: Icon(Icons.flip_camera_android_outlined), title: Text(isBelow ? t('3D view', 'منظر ثلاثي') : t('From below', 'من تحت')))),
            PopupMenuItem(value: 2, enabled: a.joins.isNotEmpty && !exploded, child: ListTile(dense: true, leading: Icon(Icons.open_in_full_rounded), title: Text(t('Explode', 'فكّك')))),
            PopupMenuItem(value: 5, child: ListTile(dense: true, leading: Icon(Icons.texture_rounded), title: Text(t('Ground', 'الأرضية')))),
            PopupMenuItem(value: 3, enabled: a.parts.isNotEmpty && guide == null, child: ListTile(dense: true, leading: Icon(Icons.layers_clear_outlined), title: Text(t('Clear the table', 'فضّي الطاولة')))),
          ],
        ),
      ]),
    );
  }

  /// Map-style zoom on the side: always there, for when two fingers are busy or clumsy.
  Widget _zoomPill() {
    Widget b(IconData i, String tip, VoidCallback on) => SizedBox(
          width: 44,
          height: 44,
          child: IconButton(tooltip: tip, onPressed: on, icon: Icon(i, size: 21, color: brand.graphite)),
        );
    return Container(
      decoration: BoxDecoration(
        color: brand.paperRaised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: brand.paperLine, width: 1.5),
        boxShadow: [BoxShadow(color: Color(0x1A3A2A14), blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        b(Icons.add_rounded, t('Zoom in', 'كبّر'), () => _zoomBy(1.4)),
        Container(width: 22, height: 1, color: brand.paperLine),
        b(Icons.remove_rounded, t('Zoom out', 'صغّر'), () => _zoomBy(1 / 1.4)),
        Container(width: 22, height: 1, color: brand.paperLine),
        b(Icons.center_focus_strong_outlined, t('Show all', 'اعرض الكل'), _fit),
      ]),
    );
  }

  /// Bottom strip: the parts to build with, or the five guided builds.
  Widget _library() {
    Widget tab(int i, String label) => InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => libTab = i);
          },
          child: Padding(
            padding: EdgeInsets.fromLTRB(4, 12, 18, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: brand.mono(12.5, weight: 700, color: libTab == i ? brand.graphite : brand.aluminiumGrey).copyWith(letterSpacing: 1.4)),
              SizedBox(height: 4),
              AnimatedContainer(duration: Duration(milliseconds: 200), height: 2, width: libTab == i ? 28 : 0, color: brand.copper),
            ]),
          ),
        );
    return Container(
      decoration: BoxDecoration(color: brand.paperRaised, border: Border(top: BorderSide(color: brand.paperLine, width: 1.5))),
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: Center(
        // The same middle column as the chat and the editor: on a wide screen the tray doesn't run edge to edge.
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 760), child: Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            tab(0, t('PARTS', 'القطع')),
            tab(1, t('BUILDS', 'التركيبات')),
            Spacer(),
            Text(libTab == 0 ? '${guide == null ? parts.length + myParts.length : guide!.parts.length}' : '${done.length}/${builds.length}', style: brand.mono(11, color: brand.graphiteSoft)),
          ]),
        ),
        _shelf(libTab),
      ])),
      ),
    );
  }

  /// The parts strip (with its filters) or the builds strip: under the table, and inside a selected part's panel,
  /// so he can keep adding parts without closing the panel first.
  Widget _shelf(int tab) => Column(mainAxisSize: MainAxisSize.min, children: [
        // ~55 parts: one row of filters by kind of equipment, so he finds the valve without scrolling past ladders.
        if (tab == 0 && guide == null) ...[
          SizedBox(height: 4),
          SizedBox(
            height: 38,
            child: finding ? _findBox() : ListView(scrollDirection: Axis.horizontal, padding: EdgeInsets.symmetric(horizontal: 12), children: [
              Padding(
                padding: EdgeInsetsDirectional.only(end: 6),
                child: ActionChip(
                  avatar: Icon(Icons.search_rounded, size: 17, color: brand.copper),
                  label: Text(t('Find', 'دوّر')),
                  onPressed: () => setState(() => finding = true),
                  visualDensity: VisualDensity.compact,
                  labelStyle: brand.ui(12, weight: 600, color: brand.graphite),
                  backgroundColor: brand.paperRaised,
                  side: BorderSide(color: brand.paperLine),
                  shape: StadiumBorder(),
                ),
              ),
              for (final (f, en, ar) in <(Family?, String, String)>[
                (null, 'All', 'الكل'),
                (Family.pipework, 'Pipes & valves', 'أنابيب ومحابس'),
                (Family.ductwork, 'Ducts & fume', 'دكت وأبخرة'),
                (Family.platform, 'Platforms', 'منصات'),
                (Family.structure, 'Steelwork', 'حديد إنشائي'),
                (Family.lifting, 'Lifting', 'رفع'),
                (Family.equipment, 'Machines', 'مكاين'),
                (Family.electric, 'Electrical', 'كهرباء'),
                (Family.building, 'Building & site', 'مبنى وموقع'),
              ])
                Padding(
                  padding: EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(t(en, ar)),
                    selected: shelf == f,
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => shelf = f);
                      if (_strip.hasClients) _strip.jumpTo(0);
                    },
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    labelStyle: brand.ui(12, weight: 600, color: shelf == f ? brand.graphite : brand.graphiteSoft),
                    selectedColor: brand.copperTint,
                    backgroundColor: brand.paperRaised,
                    side: BorderSide(color: shelf == f ? brand.copper : brand.paperLine),
                    shape: StadiumBorder(),
                  ),
                ),
            ]),
          ),
          SizedBox(height: 12), // breathing room between the filters and the parts
        ],
        if (_wide)
          Padding(padding: EdgeInsets.fromLTRB(10, 2, 10, 12), child: Wrap(runSpacing: 8, children: [for (final w in _shelfItems(tab)) SizedBox(height: 108, child: w)]))
        else
        SizedBox(
          height: 116,
          // A laptop mouse wheel only goes up and down: turn it into sideways scrolling here.
          child: Listener(
           onPointerSignal: (e) {
            if (e is PointerScrollEvent && e.scrollDelta.dx == 0 && _strip.hasClients) {
              _strip.jumpTo((_strip.offset + e.scrollDelta.dy).clamp(0.0, _strip.position.maxScrollExtent));
            }
           },
           child: ListView(
            controller: _strip,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.fromLTRB(10, 2, 10, 12),
            children: _shelfItems(tab),
          ),
          ),
        ),
      ]);

  Widget _findBox() => Padding(
        padding: EdgeInsets.symmetric(horizontal: 12),
        child: TextField(
          controller: find,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: (_) {
            setState(() {});
            if (_strip.hasClients) _strip.jumpTo(0);
          },
          style: brand.ui(14.5, color: brand.graphite),
          decoration: InputDecoration(
            hintText: t('Pump, valve, crane…', 'مضخة، محبس، كرين…'),
            isDense: true,
            filled: true,
            fillColor: brand.paperRaised,
            contentPadding: EdgeInsets.symmetric(vertical: 8),
            prefixIcon: Icon(Icons.search_rounded, size: 19, color: brand.copper),
            suffixIcon: IconButton(
              padding: EdgeInsets.zero,
              tooltip: t('Close search', 'سكّر البحث'),
              icon: Icon(Icons.close_rounded, size: 18, color: brand.graphiteSoft),
              onPressed: () => setState(() {
                find.clear();
                finding = false;
              }),
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: brand.paperLine)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: brand.paperLine)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide(color: brand.copper, width: 1.5)),
          ),
        ),
      );

  /// What the shelf shows: his search if he is searching, else the chosen kind.
  List<PartDef> get _onShelf => finding && find.text.trim().isNotEmpty
      ? findParts(find.text, [...myParts, ...parts])
      : [for (final p in [...myParts, ...parts]) if (finding || shelf == null || p.family == shelf) p];

  List<Widget> _shelfItems(int tab) => tab == 0
                ? [
                    if (guide == null && !finding) _drawTile(),
                    // A part we don't have: he describes it, and it is built.
                    if (guide == null && (!finding || _onShelf.isEmpty)) _myPartTile(),
                    // In a guided build each tile carries the size that step needs (a DN50 stand, a cover held open).
                    for (final (p, sz) in guide == null
                        ? [for (final d in _onShelf) (d, null)]
                        : [for (final (id, s) in guide!.parts) (partById(id), s)])
                      Draggable<String>(
                        data: p.id,
                        affinity: Axis.vertical, // sideways = scroll the strip; upwards = carry the part onto the paper
                        feedback: SizedBox(width: 90, height: 90, child: CustomPaint(painter: PartPainter(thumbMesh(p), IsoView.frontRight))),
                        childWhenDragging: Opacity(opacity: 0.35, child: _tile(p.id, ar ? p.ar : p.en)),
                        child: GestureDetector(onTap: () => addPart(p.id, size: sz), onLongPress: p.id.startsWith('my-') ? () => _removeMyPart(p) : null, child: _tile(p.id, ar ? p.ar : p.en)),
                      ),
                  ]
                : [
                    for (final b in builds)
                      GestureDetector(
                        onTap: () => startBuild(b),
                        child: _tile(_signature[b.n] ?? b.parts.last.$1, '${b.n}. ${ar ? b.ar : b.en}', width: 132, ticked: done.contains(b.n), on: guide?.n == b.n),
                      ),
                  ];

  // ---------- his own parts, from a photo ----------
  Widget _myPartTile() => GestureDetector(
        onTap: _bringIn,
        child: Container(
          width: 88,
          margin: EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(color: brand.copper.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: brand.copper, width: 1.5)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.add_a_photo_outlined, color: brand.copper, size: 28),
            SizedBox(height: 6),
            Text(t('To 3D', 'ثلاثي'), style: brand.ui(11, weight: 700, color: brand.copper)),
            Text(t('from a sketch', 'من رسمة'), style: brand.ui(10, color: brand.graphiteSoft)),
          ]),
        ),
      );

  /// Photo → Claude reads it as Workshop shapes + its pipe connections → he sees it → Keep adds it to his tray.
  Future<void> _makeMyPart() async {
    final src = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text(t('Add your own part', 'أضف قطعتك'), style: brand.ui(16, weight: 700)), subtitle: Text(t('A photo of one machine: a pump, motor, fan, tank. It becomes a part you can connect pipes to.', 'صورة لماكينة وحدة: مضخة، موتور، مروحة، خزان. تصير قطعة تقدر توصل فيها أنابيب.'))),
        ListTile(leading: Icon(Icons.photo_camera_outlined), title: Text(t('Take a photo', 'صوّر')), onTap: () => Navigator.pop(c, ImageSource.camera)),
        ListTile(leading: Icon(Icons.photo_outlined), title: Text(t('Choose a photo', 'اختر صورة')), onTap: () => Navigator.pop(c, ImageSource.gallery)),
      ])),
    );
    if (src == null || !mounted) return;
    final x = await ImagePicker().pickImage(source: src);
    if (x == null || !mounted) return;
    final hint = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('How big is it?', 'كم حجمها؟')),
        content: TextField(controller: hint, autofocus: true, decoration: InputDecoration(hintText: t('e.g. about 2 m long, 1 m tall (optional)', 'مثلاً طولها ٢ متر وارتفاعها متر (اختياري)'))),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('Cancel', 'إلغاء'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('Make part', 'سوّ القطعة')))],
      ),
    );
    if (go != true || !mounted) return;
    _say(t('Making your part…', 'أسوي قطعتك…'));
    Map<String, dynamic> spec;
    try {
      final image = await forClaude(await decode(await x.readAsBytes(), maxEdge: 1536));
      spec = Map<String, dynamic>.from(await Api.i.post('/api/part-from-photo', {'image': image, 'hint': hint.text.trim(), 'lang': ar ? 'ar' : 'en'}) as Map);
    } catch (e) {
      if (mounted) _say(t("Couldn't make it. Check the connection and try again.", 'ما قدرت أسويها. تأكد من الاتصال وجرّب مرة ثانية.'), bad: true);
      return;
    }
    if (!mounted) return;
    if (spec['can_make'] != true || (spec['shapes'] as List).isEmpty) return _say(spec['reply'] as String? ?? '', bad: true);
    spec
      ..remove('can_make')
      ..['id'] = 'my-${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
      ..['hidden'] = false;
    final def = customPart(spec);
    final keep = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(ar ? def.ar : def.en),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 260, height: 200, child: CustomPaint(painter: PartPainter(thumbMesh(def), IsoView.frontRight))),
          SizedBox(height: 8),
          Text(def.label(def.defaultSize), style: brand.mono(12, color: brand.graphiteSoft)),
          SizedBox(height: 6),
          Text(spec['reply'] as String? ?? '', style: brand.ui(14)),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('Try again', 'جرّب مرة ثانية'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('Keep', 'احفظها')))],
      ),
    );
    if (keep != true || !mounted) {
      if (keep == false && mounted) _makeMyPart();
      return;
    }
    await saveMyPart(spec);
    if (!mounted) return;
    setState(() {});
    addPart(def.id);
    _say(t('Added to your parts. Pipes snap to its green rings.', 'انضافت لقطعك. الأنابيب تركب على الحلقات.'));
  }

  /// Long-press one of his parts: hide it from the tray. It stays defined, so any already on a table still draws.
  Future<void> _removeMyPart(PartDef p) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(t('Remove "${p.en}" from your parts?', 'تشيل «${p.ar}» من قطعك؟')),
        content: Text(t('Any already on a table stay.', 'اللي على الطاولة تبقى.')),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('Cancel', 'إلغاء'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('Remove', 'شيل')))],
      ),
    );
    final spec = specOf(p.id);
    if (yes != true || spec == null) return;
    await saveMyPart({...spec, 'hidden': true});
    if (mounted) setState(() {});
  }

  Widget _tile(String partId, String label, {double width = 88, bool ticked = false, bool on = false}) {
    final p = partById(partId);
    return Container(
      width: width,
      margin: EdgeInsets.symmetric(horizontal: 4),
      decoration: BoxDecoration(
        color: brand.paperRaised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: on ? brand.copper : brand.paperLine, width: on ? 2 : 1.5),
      ),
      child: Stack(children: [
        Column(children: [
          Expanded(child: Padding(padding: EdgeInsets.fromLTRB(10, 8, 10, 2), child: RepaintBoundary(child: CustomPaint(size: Size.infinite, painter: PartPainter(thumbMesh(p), IsoView.frontRight))))),
          Padding(
            padding: EdgeInsets.fromLTRB(6, 0, 6, 8),
            child: Text(label, maxLines: width > 100 ? 2 : 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: brand.ui(11, weight: 600, height: 1.2)),
          ),
        ]),
        if (ticked)
          PositionedDirectional(
            top: 6, end: 6,
            child: CircleAvatar(radius: 9, backgroundColor: brand.copper, child: Icon(Icons.check_rounded, size: 13, color: Colors.white)),
          ),
      ]),
    );
  }

  /// The selected part: name, then OVERVIEW / SPECS / PORTS / PARTS / BUILDS, then its actions.
  Widget _inspector(Placed p) {
    final sizes = p.def.sizes.length > 1 ? p.def.sizes : <String>[];
    final allowed = a.allowedSizes(p.uid);
    Widget tab(int i, String label) => InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => inspTab = i);
          },
          child: Padding(
            padding: EdgeInsets.fromLTRB(0, 12, 18, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: brand.mono(12.5, weight: 700, color: inspTab == i ? brand.graphite : brand.aluminiumGrey).copyWith(letterSpacing: 1.3)),
              SizedBox(height: 4),
              AnimatedContainer(duration: Duration(milliseconds: 200), height: 2, width: inspTab == i ? 24 : 0, color: brand.copper),
            ]),
          ),
        );
    final joined = p.ports.where((x) => !a.isFree(End(p.uid, x.id))).length;
    final body = switch (inspTab) {
      0 when p.partId == 'drawn' && p.ports.isEmpty => Text(t('You drew this. Pull its copper handles, or set exact sizes under Specs.', 'هذا من رسمك. اسحب مقابضه النحاسية، أو حط المقاس بالضبط من «المقاسات».'), textDirection: ar ? TextDirection.rtl : null, style: brand.ui(13.5, color: brand.graphiteSoft, height: 1.45)),
      0 => Text('${ar ? '' : '${_cap(materialOf(p.def))}. '}${t('$joined of ${p.ports.length} joints connected.', '$joined من ${p.ports.length} وصلات مركبة.')}${_runText(p)}', textDirection: ar ? TextDirection.rtl : null, style: brand.ui(13.5, color: brand.graphiteSoft, height: 1.45)),
      1 => ConstrainedBox(constraints: BoxConstraints(maxHeight: 230), child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (p.partId != 'drawn') Text(p.def.label(p.size), style: brand.mono(13, weight: 600)),
          if (p.partId == 'drawn') ..._drawnSpecs(p)
          else if (p.partId == 'pipe-straight') ..._pipeSpecs(p, allowed.length > 1)
          else if (sizes.isNotEmpty) ...[
            SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final s in sizes)
                ChoiceChip(
                  label: Text(dnAll.contains(s) ? dnLabel(s) : s, style: brand.mono(12.5, weight: 600, color: p.size == s ? brand.warmPaper : brand.graphite)),
                  selected: p.size == s,
                  onSelected: allowed.contains(s)
                      ? (_) {
                          _snapshot();
                          HapticFeedback.selectionClick();
                          setState(() => p.size = s);
                        }
                      : null,
                  selectedColor: brand.graphite,
                  backgroundColor: brand.warmPaper,
                  side: BorderSide(color: brand.paperLine, width: 1.5),
                  showCheckmark: false,
                ),
              if (allowed.length == 1 && sizes.length > 1) Text(t('Unjoin it to change size', 'افصلها عشان تغيّر المقاس'), style: brand.ui(12, color: brand.graphiteSoft)),
            ]),
          ],
          if (p.def.family == Family.pipework) ..._matSpecs(p),
          ..._lookSpecs(p),
        ]))),
      3 => _shelf(0),
      4 => _shelf(1),
      _ => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
          for (final x in p.ports)
            Container(
              margin: EdgeInsetsDirectional.only(end: 8),
              padding: EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: brand.paperLine, width: 1.5)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.circle, size: 8, color: a.isFree(End(p.uid, x.id)) ? brand.aluminiumGrey : brand.copper),
                SizedBox(width: 6),
                Text('${ar ? x.type.ar : x.type.label} · ${x.size}', style: brand.mono(11.5)),
              ]),
            ),
        ])),
    };
    return Container(
      decoration: BoxDecoration(color: brand.paperRaised, border: Border(top: BorderSide(color: brand.paperLine, width: 1.5))),
      padding: EdgeInsets.fromLTRB(16, 10, 8, 4 + MediaQuery.paddingOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: Text(ar ? p.ar : p.en, maxLines: 1, overflow: TextOverflow.ellipsis, style: brand.display(19, weight: 650))),
          IconButton(tooltip: t('Done', 'تم'), visualDensity: VisualDensity.compact, onPressed: () => setState(() => selected = null), icon: Icon(Icons.check_rounded, color: brand.graphite)),
        ]),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [tab(0, t('OVERVIEW', 'نظرة')), tab(1, t('SPECS', 'المقاسات')), tab(2, t('PORTS', 'الوصلات')), tab(3, t('PARTS', 'القطع')), tab(4, t('BUILDS', 'التركيبات'))]),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(0, 6, 8, 6),
          child: AnimatedSwitcher(duration: Duration(milliseconds: 180), child: KeyedSubtree(key: ValueKey(inspTab), child: inspTab >= 3 ? body : Align(alignment: AlignmentDirectional.centerStart, child: body))),
        ),
        SizedBox(height: 4),
      ]),
    );
  }
}

class _PaperPainter extends CustomPainter {
  _PaperPainter(this.dark);
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    // A soft light falls on the middle of the sheet, so the paper has depth instead of a flat fill.
    final r = Offset.zero & size;
    canvas.drawRect(r, Paint()
      ..shader = RadialGradient(center: Alignment(0, -0.15), radius: 0.95, colors: [brand.paperRaised, brand.warmPaper, brand.paperDeep], stops: [0, 0.6, 1]).createShader(r));
    // One quiet frame round the sheet. The only grid is the floor's, because that one measures something.
    canvas.drawRRect(RRect.fromRectAndRadius(r.deflate(10), Radius.circular(6)), Paint()
      ..color = brand.gridFrame.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1);
  }

  @override
  bool shouldRepaint(_PaperPainter old) => old.dark != dark;
}

class _SwatchPainter extends CustomPainter {
  _SwatchPainter(this.g, this.dark);
  final Ground g;
  final bool dark;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = dark ? g.night : g.day);
    canvas.drawRect(Offset.zero & size, Paint()..shader = skinShader(g.skin)..blendMode = BlendMode.multiply);
  }

  @override
  bool shouldRepaint(_SwatchPainter old) => old.g != g || old.dark != dark;
}

class _CubePainter extends CustomPainter {
  _CubePainter(this.s) : super(repaint: s._tick);
  final _WorkshopViewState s;
  static final _mesh = Mesh([...box(V3.zero, const V3(10, 10, 10), galvanised), ...box(const V3(0, 5.4, 0), const V3(10, 0.8, 10), brand.copper)]); // copper is up
  @override
  void paint(Canvas canvas, Size size) => _mesh.paint(canvas, s.cam, origin: size.center(Offset.zero), scale: 2.1, shadow: false);
  @override
  bool shouldRepaint(_CubePainter old) => true;
}

class _StagePainter extends CustomPainter {
  _StagePainter(this.s) : super(repaint: s._tick);
  final _WorkshopViewState s;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 10.0;
    final frame = Rect.fromLTRB(inset, inset, size.width - inset, size.height - inset);
    canvas.clipRect(Offset.zero & size); // a CustomPaint is not clipped: the floor would spill over the header
    final floorY = _floor(canvas);
    final view = s.viewName.toUpperCase();
    final gridCm = (60 / s.scale).round();
    final tp = TextPainter(
      text: TextSpan(text: s.ar ? '$view · المربع $gridCm سم' : '$view · GRID $gridCm CM', style: brand.mono(10, weight: 600, color: s.ground.wide ? (brand.darkMode ? Color(0xFFE9E3D5) : Color(0xFF2A2D31)) : Color(0xFF8A8172)).copyWith(letterSpacing: 1)),
      textDirection: s.ar ? TextDirection.rtl : TextDirection.ltr,
    )..layout();
    if (s.a.parts.isNotEmpty && s.sim == null && !s._shooting) tp.paint(canvas, Offset(frame.left + 14, frame.top + 12)); // an empty table shows the welcome instead

    final cam = s.cam;
    if (s.pitch > 0.03) s._shadowsUnder(canvas, (p) => s.toScreen(s._shown(p)), s.scale, Mesh.shadowOpacity); // from below the floor is glass
    final drawn = <String>{};
    for (final p in s._farToNear()) {
      final origin = s.toScreen(s._shown(p));
      final m = s.meshOf(p);
      m.paintCached(canvas, cam, origin: origin, scale: s.scale, drop: ((s._shown(p).y + m.bounds.$1.y) - floorY).clamp(0.0, 400.0).roundToDouble());
      if (s.sim != null) _running(canvas, cam, p, origin);
      // A weld goes on with the nearer of its two parts, so anything in front of the joint covers it.
      drawn.add(p.uid);
      for (final j in s.a.joins) {
        if ((j.a.uid != p.uid && j.b.uid != p.uid) || !drawn.contains(j.a.uid) || !drawn.contains(j.b.uid)) continue;
        final q = s.a.parts[j.a.uid]!, port = q.port(j.a.port);
        if (port.type == PortType.pipeEnd) _weld(canvas, cam, s._shown(q) + q.out(port.pos), q.worldFacing(port), od(port.size) / 2 + 0.35);
      }
      if (p.uid == s.selected) {
        final b = s.meshOf(p).projectedBounds(cam);
        final r = Rect.fromLTRB(origin.dx + b.left * s.scale, origin.dy + b.top * s.scale, origin.dx + b.right * s.scale, origin.dy + b.bottom * s.scale).inflate(8);
        if (s._handles.isEmpty || p.set != null) _dashed(canvas, RRect.fromRectAndRadius(r, Radius.circular(10)), Color(0xFFE8743A)); // copper: the selection
      }
    }

    if (s._explode.value > 0.02) drawJointLines(canvas, s.a, s._shown, (v) => s.toScreen(v));

    // Port rings: free ports of what's being dragged (or selected), the candidate pair in green or red,
    // and joined ports as small dark dots.
    final dragging = s.g == _Gesture.part && s.dragUid != null;
    final focus = dragging ? s.a.group(s.dragUid!) : (s.selected == null ? <String>{} : s.a.group(s.selected!));
    final c = s.candidate;
    final linking = s.linkFrom != null || s.g == _Gesture.link;
    for (final p in s.a.parts.values) {
      for (final port in p.ports) {
        final e = End(p.uid, port.id);
        final at = s.toScreen(s._shown(p) + p.out(port.pos));
        if (!s.a.isFree(e)) {
          if (port.type != PortType.pipeEnd && focus.contains(p.uid)) {
            canvas.drawCircle(at, 3.5, Paint()..color = _ink); // other joins: a small mark, only on what he is handling
          }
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
        } else if (focus.contains(p.uid) || dragging || (linking && port.type.family == Family.pipework)) {
          canvas.drawCircle(at, 6, Paint()..color = Colors.white);
          canvas.drawCircle(at, 6, Paint()
            ..color = portIdle
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
        }
      }
    }

    // A pipe being pulled out of a joint, and pipes waiting to be laid again: a dashed copper line.
    final lines = <(Offset, Offset)>[
      if (s.linkEnd != null) (s._joint(s.linkEnd!), s.linkTo == null ? s.linkAt : s._joint(s.linkTo!)),
      for (final r in s._lifts) (s._joint(r.from), s._joint(r.to)),
    ];
    for (final (p, q) in lines) {
      final n = math.max(1, ((q - p).distance / 11).floor());
      for (var i = 0; i < n; i++) {
        canvas.drawLine(Offset.lerp(p, q, i / n)!, Offset.lerp(p, q, (i + 0.55) / n)!, Paint()
          ..color = brand.copper
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round);
      }
    }
    if (s.linkTo != null) {
      canvas.drawCircle(s._joint(s.linkTo!), 15, Paint()..color = portOk.withValues(alpha: 0.3));
      canvas.drawCircle(s._joint(s.linkTo!), 9, Paint()..color = portOk);
    }

    // Measure: a dimension line with end ticks between the two measured points.
    final m = s.measuring ? s.measurePts : null;
    if (m != null) {
      final p0 = s.toScreen(m.$1), p1 = s.toScreen(m.$2);
      final line = Paint()
        ..color = brand.copper
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(p0, p1, line);
      for (final q in [p0, p1]) {
        canvas.drawCircle(q, 5, Paint()..color = Colors.white);
        canvas.drawCircle(q, 5, line..style = PaintingStyle.stroke);
      }
      final tp = TextPainter(text: TextSpan(text: cm((m.$2 - m.$1).length), style: brand.mono(12.5, weight: 700, color: Colors.white)), textDirection: TextDirection.ltr)..layout();
      final mid = (p0 + p1) / 2, box = Rect.fromCenter(center: mid, width: tp.width + 14, height: tp.height + 8);
      canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(8)), Paint()..color = brand.copper);
      tp.paint(canvas, box.topLeft + Offset(7, 4));
    }

    s._paintDrawing(canvas);

    // The snap "clack": a green ring that widens and fades where the two ports met.
    if (s._flash.isAnimating && s._flashAt != null) {
      final k = Curves.easeOut.transform(s._flash.value);
      canvas.drawCircle(s.toScreen(s._flashAt!), 10 + 26 * k, Paint()
        ..color = portOk.withValues(alpha: (1 - k) * 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3);
    }
  }

  /// What this part is doing while the build runs, drawn as if you could see into it.
  void _running(Canvas canvas, Camera cam, Placed p, Offset origin) {
    final sim = s.sim!;
    Offset at(V3 v) => origin + cam.project(p.out(v)) * s.scale;
    final air = p.def.family == Family.ductwork || sim.air.contains(p.uid);
    final water = air ? const Color(0xFFFFB45C) : const Color(0xFF39A9FF);
    for (final leg in sim.legs) {
      if (leg.uid != p.uid) continue;
      final a = p.port(leg.from), b = p.port(leg.to);
      final gap = (b.pos - a.pos).length, h = gap * (a.facing.dot(b.facing) > 0.5 ? 0.667 : 0.39);
      final c1 = a.pos - a.facing * h, c2 = b.pos - b.facing * h;
      V3 on(double t) {
        final u = 1 - t;
        return a.pos * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + b.pos * (t * t * t);
      }

      final straight = a.facing.dot(b.facing) < -0.5;
      final n = straight ? 1 : 10;
      final path = Path();
      for (var i = 0; i <= n; i++) {
        final q = at(on(i / n));
        i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
      }
      final r = (air ? 30.0 : od(a.size)) * s.scale;
      Paint line(double w, Color c) => Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.5, w)
        ..strokeCap = StrokeCap.butt
        ..color = c;
      canvas.drawPath(path, line(r * 0.62, const Color(0xCC0B2740)));
      canvas.drawPath(path, line(r * 0.5, water.withValues(alpha: 0.85)));
      // Bright slugs riding along it, in step from part to part.
      const every = 26.0, slug = 9.0, speed = 70.0;
      if (gap < 0.5) continue;
      for (var d = (s.clock * speed - leg.at) % every - every; d < gap; d += every) {
        final x0 = d.clamp(0.0, gap) / gap, x1 = (d + slug).clamp(0.0, gap) / gap;
        if (x1 <= x0) continue;
        canvas.drawLine(at(on(x0)), at(on(x1)), line(r * 0.3, Colors.white.withValues(alpha: 0.9))..strokeCap = StrokeCap.round);
      }
    }
    if (p.partId == 'centrifugal-pump' || p.partId == 'duct-fan') {
      final pump = p.partId == 'centrifugal-pump', on = sim.turning.contains(p.uid);
      final c = pump ? const V3(24, 32, 0) : const V3(0, 46, 0), r = pump ? 24.0 : 17.0;
      final u = pump ? const V3(0, 1, 0) : const V3(1, 0, 0), v = const V3(0, 0, 1);
      for (var k = 0; k < 3; k++) {
        final t0 = (on ? s.clock * 9 : 0) + k * 2 * math.pi / 3;
        Offset? last;
        for (var i = 0; i <= 8; i++) {
          final w = t0 + i * 0.16, d = u * math.cos(w) + v * math.sin(w);
          final q = at(c + d * r);
          final front = cam.toCam(p.out(d)).z > -0.1; // the back of the ring is behind the motor
          if (front && last != null) {
            canvas.drawLine(last, q, Paint()
              ..strokeWidth = math.max(2, s.scale * (0.8 + i * 0.28))
              ..strokeCap = StrokeCap.round
              ..color = on ? Colors.white.withValues(alpha: 0.35 + i * 0.08) : portBad);
          }
          last = front ? q : null;
        }
      }
    }
    final fill = s.level[p.uid];
    if (fill != null) {
      // A sight glass on the side he is looking at.
      final (lo, hi) = p.worldBox;
      final x = math.sin(cam.yaw), z = math.cos(cam.yaw);
      final round = p.partId == 'air-receiver', cx = (lo.x + hi.x) / 2, cz = (lo.z + hi.z) / 2;
      final t = round ? 51.0 : math.min(x.abs() < 1e-3 ? 1e9 : (hi.x - lo.x) / 2 / x.abs(), z.abs() < 1e-3 ? 1e9 : (hi.z - lo.z) / 2 / z.abs());
      final y0 = lo.y + (round ? 50 : 14), y1 = lo.y + (round ? 215 : 106);
      Offset g(double k) => s.toScreen(V3((round ? p.pos.x : cx) + x * t, y0 + (y1 - y0) * k, (round ? p.pos.z : cz) + z * t));
      final w = (s.scale * 9).clamp(7.0, 22.0);
      Paint bar(double w, Color c) => Paint()
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..color = c;
      canvas.drawLine(g(0), g(1), bar(w + 4, const Color(0xFFE9EDF1)));
      canvas.drawLine(g(0), g(1), bar(w, const Color(0xFF14202B)));
      if (fill > 0.01) canvas.drawLine(g(0), g(fill), bar(w * 0.8, const Color(0xFF39A9FF)));
      final tp = TextPainter(text: TextSpan(text: '${(fill * 100).round()}%', style: brand.mono(11.5, weight: 700, color: Colors.white)), textDirection: TextDirection.ltr)..layout();
      final box = Rect.fromLTWH(g(fill).dx + w / 2 + 6, g(fill).dy - tp.height / 2 - 3, tp.width + 12, tp.height + 6);
      canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(7)), Paint()..color = const Color(0xE614202B));
      tp.paint(canvas, box.topLeft + const Offset(6, 3));
    }
    if (valves.contains(p.partId)) {
      // Open: a tick. Shut: a cross.
      final (_, hi) = p.worldBox;
      final q = s.toScreen(V3(p.pos.x, hi.y, p.pos.z)) - const Offset(0, 16);
      canvas.drawCircle(q, 12, Paint()..color = Colors.white);
      canvas.drawCircle(q, 10, Paint()..color = p.closed ? portBad : portOk);
      final mark = Path();
      for (final l in p.closed ? const [[Offset(-4, -4), Offset(4, 4)], [Offset(4, -4), Offset(-4, 4)]] : const [[Offset(-4.5, 0.5), Offset(-1.2, 3.8), Offset(4.8, -3.4)]]) {
        mark.addPolygon([for (final o in l) q + o], false);
      }
      canvas.drawPath(mark, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white);
    }
  }

  /// A weld bead round a welded pipe joint: only its front half (the back is behind the pipe), a dark
  /// bead with a thin light ridge, so a welded joint reads as welded instead of as two parts touching.
  void _weld(Canvas canvas, Camera cam, V3 c, V3 f, double r) {
    final u = f.cross(f.y.abs() < 0.9 ? const V3(0, 1, 0) : const V3(1, 0, 0)).unit, v = f.cross(u);
    const n = 24;
    final bead = Path(), ridge = Path();
    var open = false;
    for (var i = 0; i <= n; i++) {
      final t = 2 * math.pi * i / n;
      final d = u * math.cos(t) + v * math.sin(t);
      if (cam.toCam(d).z < -0.15) {
        open = false;
        continue;
      }
      final q = s.toScreen(c + d * r);
      open ? bead.lineTo(q.dx, q.dy) : bead.moveTo(q.dx, q.dy);
      open ? ridge.lineTo(q.dx, q.dy) : ridge.moveTo(q.dx, q.dy);
      open = true;
    }
    final w = (s.scale * 1.1).clamp(1.6, 6.0);
    canvas.drawPath(bead, Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w
      ..color = const Color(0xFF5E5547));
    canvas.drawPath(ridge, Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w * 0.35
      ..color = const Color(0xFFB9B0A0));
  }

  /// The workshop floor: a ruled plane in true perspective, under the lowest part, that turns with the view.
  /// Lines every 50 cm (every metre stronger) fade out towards the edge, under a soft pool of light, so the
  /// parts stand on something instead of floating on paper.
  double _floor(Canvas canvas) {
    var lo = const V3(-150, 0, -150), hi = const V3(150, 0, 150);
    var floorY = 0.0, first = true;
    for (final p in s.a.parts.values) {
      final (plo, phi) = s.meshOf(p).bounds;
      final o = s._shown(p);
      final a = o + plo, b = o + phi;
      if (first) {
        lo = a;
        hi = b;
        floorY = a.y;
        first = false;
      } else {
        lo = V3(math.min(lo.x, a.x), 0, math.min(lo.z, a.z));
        hi = V3(math.max(hi.x, b.x), 0, math.max(hi.z, b.z));
        floorY = math.min(floorY, a.y);
      }
    }
    final half = (math.max(hi.x - lo.x, hi.z - lo.z) / 2 + 200).clamp(300.0, 1500.0);
    final step = math.max(50.0, (half / 10 / 50).ceil() * 50.0); // at most ~10 lines each side, whatever the size
    final cx = ((lo.x + hi.x) / 2 / step).round() * step, cz = ((lo.z + hi.z) / 2 / step).round() * step;
    final n = (half / step).ceil();
    final r = n * step;
    V3 at(double x, double z) => V3(cx + x, floorY, cz + z);
    // Concrete, lit from above: a disc of rings that melts into the paper, with a tiled grain that stays put on the
    // floor when he pans, zooms and turns.
    final g = s.ground, tone = brand.darkMode ? g.night : g.day;
    // Real ground runs to the edges of the screen (and to a horizon when he looks from the side).
    final reach = g.wide ? math.max(r, (s.stage.longestSide / s.scale / math.sin(math.max(s.pitch.abs(), 0.25))).clamp(0.0, 20000.0)) : r;
    final xy = <Offset>[], uv = <Offset>[], col = <Color>[];
    final rings = g.wide ? const [(0.0, 1.0), (0.45, 1.0), (0.75, 1.0), (1.0, 0.0)] : const [(0.0, 1.0), (0.45, 0.95), (0.75, 0.45), (1.0, 0.0)];
    void corner(int ring, int k) {
      final (d, alpha) = rings[ring];
      final x = reach * d * math.cos(k * math.pi / 18), z = reach * d * math.sin(k * math.pi / 18);
      xy.add(s.toScreen(at(x, z)));
      uv.add(Offset(cx + x, cz + z) * (skinPx / skinCm(g.skin)));
      col.add(tone.withValues(alpha: alpha));
    }

    for (var ring = 0; ring < 3; ring++) {
      for (var k = 0; k < 36; k++) {
        for (final (a, b) in [(0, 0), (1, 0), (1, 1), (0, 0), (1, 1), (0, 1)]) {
          corner(ring + a, k + b);
        }
      }
    }
    if (s.pitch > 0.03) {
    final v = ui.Vertices(VertexMode.triangles, xy, textureCoordinates: uv, colors: col);
    canvas.drawVertices(v, BlendMode.modulate, Paint()..shader = skinShader(g.skin));
    v.dispose();
    }
    final line = Paint()..strokeWidth = 1;
    final ink = brand.darkMode ? Color(0xFFF1EBDD) : Color(0xFF6B5E48);
    for (var i = -n; i <= n; i++) {
      final k = i * step;
      final fade = 1 - (i.abs() / n);
      final strong = i % 2 == 0;
      line.strokeWidth = strong ? 1.1 : 0.7;
      // Each line in six pieces, each fading with its own distance from the middle (cheap enough per frame).
      for (var j = 0; j < 6; j++) {
        final t0 = -r + j * r / 3, t1 = t0 + r / 3;
        final fj = 1 - math.max(t0.abs(), t1.abs()) / r * 0.999;
        if (fj <= 0.01) continue;
        final p = line..color = ink.withValues(alpha: (strong ? 0.17 : 0.07) * fade * math.sqrt(fj));
        canvas.drawLine(s.toScreen(at(k, t0)), s.toScreen(at(k, t1)), p);
        canvas.drawLine(s.toScreen(at(t0, k)), s.toScreen(at(t1, k)), p);
      }
    }
    return floorY;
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
        textDirection: TextDirection.ltr,
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(t('Guided builds', 'تمارين التركيب'), style: brand.display(22)),
              SizedBox(height: 4),
              Text(t('Five builds from the plant. Each step checks itself.', 'خمس تركيبات من المصنع. كل خطوة تتأكد من نفسها.'), style: brand.ui(14, color: brand.graphiteSoft)),
              SizedBox(height: 12),
              for (final b in builds)
                Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: guide?.n == b.n ? brand.paperDeep : brand.warmPaper,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: brand.paperLine, width: 1.5)),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        Navigator.pop(c);
                        startBuild(b);
                      },
                      child: Padding(
                        padding: EdgeInsets.all(12),
                        child: Row(children: [
                          Container(
                            width: 34, height: 34, alignment: Alignment.center,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: done.contains(b.n) ? brand.copper : brand.paperDeep, border: Border.all(color: done.contains(b.n) ? brand.copper : brand.paperLine, width: 1.5)),
                            child: done.contains(b.n) ? Icon(Icons.check_rounded, color: Colors.white, size: 20) : Text('${b.n}', style: brand.mono(14, weight: 700)),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(ar ? b.ar : b.en, style: brand.ui(15, weight: 600)),
                              SizedBox(height: 2),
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
    if (!asking && !guideOpen) {
      final ok = stepDone;
      return Material(
        color: brand.warmPaper,
        shape: StadiumBorder(side: BorderSide(color: brand.paperLine, width: 1.5)),
        child: InkWell(
          customBorder: StadiumBorder(),
          onTap: () => _set(() => guideOpen = true),
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, 6, 6, 6),
            child: Row(children: [
              Icon(ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: ok ? brand.copper : brand.aluminiumGrey, size: 20),
              SizedBox(width: 8),
              Text('${stepAt + 1}/$total', style: brand.mono(12, weight: 700, color: brand.graphiteSoft)),
              SizedBox(width: 8),
              Expanded(child: Text(ar ? b.steps[stepAt].ar : b.steps[stepAt].en, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: ar ? TextDirection.rtl : null, style: brand.ui(14, weight: 500))),
              SizedBox(width: 6),
              FilledButton(
                onPressed: ok ? nextStep : null,
                style: FilledButton.styleFrom(backgroundColor: brand.copper, disabledBackgroundColor: brand.paperLine, foregroundColor: Colors.white, shape: StadiumBorder(), minimumSize: Size(64, 36), padding: EdgeInsets.symmetric(horizontal: 12)),
                child: Text(stepAt == total - 1 ? t('Check', 'تحقق') : t('Next', 'التالي'), style: brand.ui(13.5, weight: 600, color: ok ? Colors.white : brand.aluminiumGrey)),
              ),
            ]),
          ),
        ),
      );
    }
    if (!asking) {
      final ok = stepDone;
      body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          for (var i = 0; i < total; i++)
            Container(
              width: 18, height: 4, margin: EdgeInsetsDirectional.only(end: 4),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), color: i < stepAt || (i == stepAt && ok) ? brand.copper : brand.paperLine),
            ),
          Spacer(),
          Text(t('Step ${stepAt + 1} of $total', 'خطوة ${stepAt + 1} من $total'), style: brand.mono(11.5, color: brand.graphiteSoft)),
        ]),
        SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AnimatedSwitcher(
            duration: Duration(milliseconds: 220),
            child: Icon(ok ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, key: ValueKey(ok), color: ok ? brand.copper : brand.aluminiumGrey, size: 22),
          ),
          SizedBox(width: 10),
          Expanded(child: Text(ar ? b.steps[stepAt].ar : b.steps[stepAt].en, style: brand.ui(15, weight: 500, height: 1.4))),
          SizedBox(width: 10),
          FilledButton(
            onPressed: ok ? nextStep : null,
            style: FilledButton.styleFrom(backgroundColor: brand.copper, disabledBackgroundColor: brand.paperLine, foregroundColor: Colors.white, disabledForegroundColor: brand.aluminiumGrey, shape: StadiumBorder(), minimumSize: Size(76, 38), padding: EdgeInsets.symmetric(horizontal: 14)),
            child: Text(stepAt == total - 1 ? t('Check', 'تحقق') : t('Next', 'التالي'), style: brand.ui(14, weight: 600, color: ok ? Colors.white : brand.aluminiumGrey)),
          ),
        ]),
      ]);
    } else {
      final q = b.check;
      final choices = ar ? q.choicesAr : q.choicesEn;
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(finished ? t('Build done', 'خلصت التركيبة') : t('Quick check', 'سؤال سريع'), style: brand.mono(11.5, color: brand.graphiteSoft)),
        SizedBox(height: 6),
        Text(ar ? q.ar : q.en, style: brand.display(17, weight: 650)),
        SizedBox(height: 10),
        for (var i = 0; i < choices.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: OutlinedButton(
              onPressed: finished ? null : () => answer(i),
              style: OutlinedButton.styleFrom(
                alignment: AlignmentDirectional.centerStart,
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                side: BorderSide(color: picked == i ? (i == q.answer ? brand.copper : portBad) : brand.paperLine, width: picked == i ? 2 : 1.5),
                backgroundColor: picked == i && i == q.answer ? brand.copper.withValues(alpha: 0.12) : brand.warmPaper,
                foregroundColor: brand.graphite,
              ),
              child: Row(children: [
                Text(String.fromCharCode(65 + i), style: brand.mono(13, weight: 700, color: brand.graphiteSoft)),
                SizedBox(width: 10),
                Expanded(child: Text(choices[i], style: brand.ui(14.5, weight: 500))),
                if (picked == i) Icon(i == q.answer ? Icons.check_rounded : Icons.close_rounded, size: 18, color: i == q.answer ? brand.copper : portBad),
              ]),
            ),
          ),
        if (picked != null && !finished) Text(t('Not quite. Have another look.', 'مو بالضبط. حاول مرة ثانية.'), style: brand.ui(13.5, color: portBad, weight: 500)),
        if (finished) ...[
          Text(ar ? q.whyAr : q.whyEn, style: brand.ui(13.5, color: brand.graphiteSoft)),
          SizedBox(height: 4),
          Text(ar ? b.resultAr : b.resultEn, style: brand.ui(13.5, weight: 500)),
          SizedBox(height: 8),
          Row(children: [
            TextButton(onPressed: () => _set(() => guide = null), child: Text(t('Close', 'إغلاق'), style: brand.ui(14, weight: 600, color: brand.graphite))),
            Spacer(),
            if (b.n < builds.length)
              FilledButton(
                onPressed: () => startBuild(builds[b.n]),
                style: FilledButton.styleFrom(backgroundColor: brand.copper, shape: StadiumBorder()),
                child: Text(t('Build ${b.n + 1}', 'التركيبة ${b.n + 1}'), style: brand.ui(14.5, weight: 600, color: Colors.white)),
              ),
          ]),
        ],
      ]);
    }
    return Container(
      padding: EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: brand.warmPaper, borderRadius: BorderRadius.circular(18), border: Border.all(color: brand.paperLine, width: 1.5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: brand.graphite, borderRadius: BorderRadius.circular(8)),
            child: Text(t('BUILD ${b.n}', 'تركيبة ${b.n}'), style: brand.mono(11, weight: 700, color: brand.warmPaper)),
          ),
          SizedBox(width: 8),
          Expanded(child: Text(ar ? b.ar : b.en, maxLines: 1, overflow: TextOverflow.ellipsis, style: brand.ui(13.5, weight: 600))),
          if (!asking) InkResponse(onTap: () => _set(() => guideOpen = false), radius: 18, child: Icon(Icons.keyboard_arrow_up_rounded, size: 22, color: brand.graphiteSoft)),
          SizedBox(width: 6),
          InkResponse(onTap: () => _set(() => guide = null), radius: 18, child: Icon(Icons.close_rounded, size: 20, color: brand.graphiteSoft)),
        ]),
        SizedBox(height: 10),
        AnimatedSwitcher(
          duration: Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, anim) => FadeTransition(opacity: anim, child: SlideTransition(position: Tween(begin: Offset(0.06, 0), end: Offset.zero).animate(anim), child: child)),
          child: KeyedSubtree(key: ValueKey('$stepAt/$asking/$finished'), child: body),
        ),
      ]),
    );
  }
}


extension on _WorkshopViewState {
  /// Done from the photo: the whole assembly at the angle he left it, on transparent, plus its description.
  Future<void> _toPhoto() async {
    final (png, r) = await _renderPng();
    HapticFeedback.mediumImpact();
    if (mounted) Navigator.pop(context, WorkshopResult(png, a.describe(), [r.width, r.height]));
  }

  /// Done on its own: the assembly on paper, back to the chat as his new picture.
  Future<void> _toChat() async {
    final (png, r) = await _renderPng(paper: true);
    HapticFeedback.mediumImpact();
    if (mounted) Navigator.pop(context, WorkshopResult(png, a.describe(), [r.width, r.height]));
  }

  /// Close goes back where he came from; opened straight by address, that is the chat.
  void _close() {
    if (Navigator.canPop(context)) {
      Navigator.pop(context);
    } else {
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => ChatHome()));
    }
  }

  /// The whole assembly as drawn now (exploded or not), on transparent; also its size in cm.
  /// Every part's shadow, merged in one layer so two that overlap don't turn twice as dark.
  void _shadowsUnder(Canvas canvas, Offset Function(Placed) at, double k, double opacity) {
    if (a.parts.isEmpty) return;
    final floorY = a.parts.values.map((p) => _shown(p).y + meshOf(p).bounds.$1.y).reduce(math.min);
    canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
    for (final p in a.parts.values) {
      final m = meshOf(p);
      m.paintShadow(canvas, cam, origin: at(p), scale: k, drop: (_shown(p).y + m.bounds.$1.y - floorY).clamp(0.0, 400.0).roundToDouble());
    }
    canvas.restore();
  }

  Future<(Uint8List, Rect)> _renderPng({bool paper = false}) async {
    final cam = this.cam;
    Rect? box;
    for (final p in a.parts.values) {
      final o = cam.project(_shown(p));
      final b = meshOf(p).projectedBounds(cam).shift(o);
      box = box == null ? b : box.expandToInclude(b);
    }
    final r = box!; // cm, in the picture plane
    final k = math.min(3.0, 1600 / math.max(r.width, r.height)); // px per cm, at most 1600 px a side
    final m = paper ? (0.15 * math.max(r.width, r.height) * k).round() : 0; // margin of paper round it
    final w = (r.width * k).ceil() + 2 * m, h = (r.height * k).ceil() + 2 * m;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    if (paper) {
      c.drawColor(const Color(0xFFF4EEDF), BlendMode.src); // always light paper: this picture goes to the AI
      c.translate(m.toDouble(), m.toDouble());
    }
    Offset at(Placed p) => (cam.project(_shown(p)) - r.topLeft) * k;
    if (paper) _shadowsUnder(c, at, k, 0.5);
    for (final p in _farToNear()) {
      meshOf(p).paint(c, cam, origin: at(p), scale: k, shadow: false); // on his photo the AI casts the real shadow; a drawn one would be cut at the edges
    }
    if (_explode.value > 0.02) drawJointLines(c, a, _shown, (v) => (cam.project(v) - r.topLeft) * k);
    final img = await rec.endRecording().toImage(w, h);
    return ((await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List(), r);
  }

  /// Recognise: the parts Claude sees in his photo go onto the stage, ready for him to join and change.
  Future<void> _fromPhoto() async {
    _set(() => looking = true);
    try {
      final r = await widget.recognise!();
      for (final item in (r['parts'] as List).cast<Map<String, dynamic>>()) {
        final id = item['part'] as String, size = item['size'] as String;
        for (var i = 0; i < (item['count'] as num).toInt(); i++) {
          addPart(id);
          final p = a.parts[selected]!;
          if (size != 'default' && p.def.sizes.contains(size)) p.size = size;
          if (id == 'pipe-straight' && dnAll.contains(size)) p.size = '$size@200';
        }
      }
      _set(() => selected = null);
      HapticFeedback.mediumImpact();
      _say(r['reply'] as String);
    } catch (e) {
      _say(t('Could not read the photo. Try again.', 'ما قدرت أقرأ الصورة. حاول مرة ثانية.'), bad: true);
    } finally {
      if (mounted) _set(() => looking = false);
    }
  }

  void toggleExplode() {
    HapticFeedback.selectionClick();
    _set(() {
      exploded = !exploded;
      selected = null;
      if (exploded) _explodeOff = a.explodeOffsets();
    });
    _explode.animateWith(SpringSimulation(SpringDescription(mass: 1, stiffness: 225, damping: 30), _explode.value, exploded ? 1 : 0, _explode.velocity));
    // Once it has settled apart, keep the picture so the chat's Share sheet can offer it.
    if (exploded) {
      Future.delayed(Duration(milliseconds: 500), () async {
        if (mounted && exploded) lastExploded = (await _renderPng()).$1;
      });
    }
  }

  /// The exploded picture, for his supervisor.
  Future<void> shareExploded() async {
    final (png, _) = await _renderPng();
    lastExploded = png;
    await SharePlus.instance.share(ShareParams(files: [XFile.fromData(png, mimeType: 'image/png', name: 'assembly-exploded.png')], fileNameOverrides: ['assembly-exploded.png']));
  }
}


/// The last exploded picture he made, so the chat's Share sheet can offer it too.
Uint8List? lastExploded;

/// Thin dashed lines between the two ports of every join: where the parts meet when put back together.
void drawJointLines(Canvas canvas, Assembly a, V3 Function(Placed) shown, Offset Function(V3) toScreen) {
  final paint = Paint()
    ..color = outlineInk.withValues(alpha: 0.7)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.2;
  for (final j in a.joins) {
    final pa = a.parts[j.a.uid]!, pb = a.parts[j.b.uid]!;
    final p0 = toScreen(shown(pa) + pa.out(pa.port(j.a.port).pos)), p1 = toScreen(shown(pb) + pb.out(pb.port(j.b.port).pos));
    final d = p1 - p0, len = d.distance;
    if (len < 2) continue;
    for (var t = 0.0; t < len; t += 8) {
      canvas.drawLine(p0 + d * (t / len), p0 + d * (math.min(t + 4, len) / len), paint);
    }
    canvas.drawCircle(p0, 2.5, Paint()..color = brand.copper);
    canvas.drawCircle(p1, 2.5, Paint()..color = brand.copper);
  }
}
