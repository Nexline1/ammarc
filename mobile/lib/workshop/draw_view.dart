// The pencil: he draws on the floor seen from above (or straight onto a shape), and it stands up as a solid whose
// sides he pulls. Tools, gestures and drawing of it; the shapes themselves are in drawn.dart.
part of 'workshop_view.dart';

enum _Pen { shape, wall, pipe, beam, hole, joint }

extension _DrawView on _WorkshopViewState {
  // ---------- the pencil ----------
  void startDraw(_Pen p) {
    HapticFeedback.selectionClick();
    final cutting = p == _Pen.hole || p == _Pen.joint;
    final on = cutting ? a.parts[selected] : null;
    if (cutting && (on == null || on.partId != 'drawn')) return;
    if (exploded) toggleExplode();
    _ticker.stop();
    _set(() {
      sim = null;
      measuring = false;
      linkFrom = null;
      pill = null;
      pen = p;
      ink.clear();
      panelOpen = true;
      if (!cutting) selected = null;
    });
    if (p == _Pen.joint) return; // he taps the side it goes on, from wherever he is looking
    _view.stop();
    if (on != null) {
      // Straight onto the face the hole goes through, from the side he is already on.
      final n = on.out(const V3(0, 1, 0));
      if (n.y.abs() > 0.5) return _glideTo(_level(yaw), math.pi / 2);
      final to = math.atan2(n.x, n.z), other = to + math.pi;
      return _glideTo(math.cos(to - yaw) >= math.cos(other - yaw) ? to : other, 0);
    }
    if (a.parts.isEmpty) {
      scale = switch (p) { _Pen.wall => 0.5, _Pen.beam || _Pen.pipe => 0.8, _ => 1.7 } * (stage.shortestSide / 390).clamp(0.8, 2.0);
      pan = Offset.zero;
    }
    _glideTo(_level(yaw), math.pi / 2); // paper: seen from above and square to the table
  }

  double _level(double y) => (y / (math.pi / 2)).round() * math.pi / 2;

  void stopDraw() {
    final flat = pen != _Pen.joint;
    _set(() {
      pen = null;
      ink.clear();
    });
    if (flat) _backTo3D();
  }

  double get _isoYaw => _level(yaw - math.pi / 4) + math.pi / 4;

  void _backTo3D() {
    _fitAfterTurn = true;
    _glideTo(_isoYaw, Camera.isoPitch);
  }

  /// The point under the finger on the plane through [p0] square to [n].
  V3 _onPlane(Offset local, V3 p0, V3 n) {
    final q = (local - centre) / scale;
    final c = math.cos(yaw), s = math.sin(yaw), cp = math.cos(pitch), sp = math.sin(pitch);
    final base = V3(c, 0, -s) * q.dx + V3(-s * sp, cp, -c * sp) * -q.dy, to = V3(s * cp, sp, c * cp);
    final k = n.dot(to);
    return base + to * (n.dot(p0 - base) / (k.abs() < 0.08 ? (k < 0 ? -0.08 : 0.08) : k));
  }

  void _penDown(Offset at) {
    if (pen == _Pen.hole) {
      final p = a.parts[selected]!, n = p.out(const V3(0, 1, 0)), h = Drawn.of(p.size).h;
      _penN = n;
      _penAt = p.pos + (cam.depth(n) > 0 ? n * h : V3.zero);
    } else {
      // On top of something he drew, or on the floor.
      final under = a.parts[partAt(at)];
      _penN = const V3(0, 1, 0);
      _penAt = V3(0, under != null && under.partId == 'drawn' ? under.worldBox.$2.y : 0, 0);
    }
    ink
      ..clear()
      ..add(_onPlane(at, _penAt, _penN));
  }

  void _penMove(Offset at) {
    if (ink.isEmpty) return;
    final q = _onPlane(at, _penAt, _penN);
    if ((q - ink.last).length * scale < 2) return;
    ink.add(q);
    _ping();
  }

  void _penUp() {
    if (pen == null || ink.length < 3) return _set(ink.clear);
    if (pen == _Pen.hole) return _cutHole();
    final line = [for (final p in ink) Offset(p.x, p.z)], y = _penAt.y, mode = pen!;
    Placed? made;
    _snapshot();
    switch (mode) {
      case _Pen.shape when closes(line) || (line.first - line.last).distance < lengthOf(line) * 0.3:
        final s = readShape(line);
        if (s != null) made = a.addShape(s, y, h: (boxOf(s).shortestSide * 0.6).clamp(5, 60).roundToDouble());
      case _Pen.pipe:
        final r = readLine(line, shortest: elbowA(penDn) * 2 + 2);
        if (r != null) made = a.layAlong([for (final p in r.pts) V3(p.dx, y + math.max(od(penDn) / 2, 40), p.dy)], penDn);
      case _Pen.beam:
        final r = readLine(line);
        if (r != null) made = a.addBeams(r.pts, y).lastOrNull;
      default:
        final r = readLine(line);
        final walls = r == null ? const <Placed>[] : a.addWalls(r.pts, y, loop: r.loop);
        final eye = Camera.angles(_isoYaw, Camera.isoPitch); // pick the one nearest him, not one at the back
        if (walls.isNotEmpty) made = walls.reduce((p, q) => eye.depth(p.pos) >= eye.depth(q.pos) ? p : q);
    }
    if (made == null) {
      _undo.removeLast();
      HapticFeedback.heavyImpact();
      _set(ink.clear);
      return _say(mode == _Pen.shape ? t('Draw round it and come back to where you began.', 'ارسم حوله وارجع لنقطة البداية.') : t('Draw one longer line.', 'ارسم خط أطول.'), bad: true);
    }
    HapticFeedback.mediumImpact();
    _set(() {
      pen = null;
      ink.clear();
      selected = made!.uid;
      inspTab = 1;
    });
    _say(made.partId == 'drawn' ? t('Pull the copper handles to size it.', 'اسحب المقابض النحاسية تغيّر حجمه.') : t('Pipe laid with its elbows.', 'تم الأنبوب مع أكواعه.'));
    _backTo3D();
  }

  /// A point on the table as (x, z) of the drawn part [p].
  Offset _flatten(Placed p, V3 w) {
    final d = w - p.pos;
    return Offset(d.dot(p.out(const V3(1, 0, 0))), d.dot(p.out(const V3(0, 0, 1))));
  }

  void _cutHole() {
    final p = a.parts[selected]!;
    final shape = readShape([for (final q in ink) _flatten(p, q)]);
    _set(ink.clear);
    if (shape == null) return _say(t('Draw round the opening and come back to where you began.', 'ارسم حول الفتحة وارجع لنقطة البداية.'), bad: true);
    _cut(p, shape, then: true);
  }

  void _cut(Placed p, List<Offset> hole, {bool then = false}) {
    final next = Drawn.of(p.size).cut(hole);
    if (next == null) {
      HapticFeedback.heavyImpact();
      return _say(t('The opening has to fit inside the shape, clear of the others.', 'لازم الفتحة تكون داخل الشكل وبعيدة عن غيرها.'), bad: true);
    }
    _snapshot();
    HapticFeedback.mediumImpact();
    _set(() {
      p.size = next.size;
      pen = null;
    });
    if (then) _backTo3D();
  }

  /// A standard door or window in a wall, in the free place nearest its middle.
  void _opening(Placed p, double w, double h, double sill) {
    final d = Drawn.of(p.size), up = p.out(const V3(0, 0, 1)).y > 0;
    final room = d.box.width - w - 20;
    for (var i = 0; i <= 12 && room >= 0; i++) {
      final x = d.box.center.dx + (i.isEven ? 1 : -1) * ((i + 1) ~/ 2) * room / 12;
      final r = Rect.fromLTWH(x - w / 2, up ? d.box.top + sill : d.box.bottom - sill - h, w, h);
      final hole = [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft];
      if (d.cut(hole) != null) return _cut(p, hole);
    }
    _say(t('No room for it in this wall. Make the wall bigger.', 'ما في مجال في هالجدار. كبّره شوي.'), bad: true);
  }

  /// Tapped a side of the shape: a flanged pipe joint goes there.
  void _placeJoint(Offset local) {
    final p = a.parts[selected];
    if (p == null) return stopDraw();
    final origin = toScreen(_shown(p));
    Face? on;
    V3? at;
    var near = double.negativeInfinity;
    for (final f in p.def.build(p.size).faces) {
      final n = p.out(f.normal);
      if (cam.toCam(n).z < 0.05) continue;
      final path = Path()..addPolygon([for (final q in f.pts) origin + cam.project(p.out(q)) * scale], true);
      if (!path.contains(local)) continue;
      final w = _onPlane(local, p.pos + p.out(f.pts.first), n), depth = cam.depth(w);
      if (depth > near) {
        near = depth;
        on = f;
        at = w;
      }
    }
    if (on == null) return _say(t('Tap a side of the shape.', 'اضغط على جنب الشكل.'), bad: true, stay: true);
    final n = on.normal, m = [n.x.abs(), n.y.abs(), n.z.abs()].reduce(math.max);
    if (m < 0.7) return _say(t('A pipe joint needs a side that faces straight out.', 'الوصلة تبي جنب مستقيم.'), bad: true, stay: true);
    final dir = n.x.abs() == m ? V3(n.x.sign, 0, 0) : n.y.abs() == m ? V3(0, n.y.sign, 0) : V3(0, 0, n.z.sign);
    final d = at! - p.pos, shape = Drawn.of(p.size);
    V3 along(V3 v) => p.out(v);
    final here = V3(d.dot(along(const V3(1, 0, 0))), d.dot(along(const V3(0, 1, 0))), d.dot(along(const V3(0, 0, 1))));
    _snapshot();
    HapticFeedback.mediumImpact();
    _set(() {
      p.size = shape.change(nozzles: [...shape.nozzles, (at: here, dir: dir, dn: penDn)]).size;
      pen = null;
    });
    _say(t('Pipe joint added. Pull a pipe out of its ring.', 'انضافت الوصلة. اسحب أنبوب من حلقتها.'));
  }

  // ---------- pulling a side ----------

  /// The handles of the drawn shape he picked: (side, where, which way), only those he can see and pull.
  List<(int, V3, V3)> get _handles {
    final p = a.parts[selected];
    if (p == null || p.partId != 'drawn' || pen != null || sim != null || exploded || g == _Gesture.part) return const [];
    final d = Drawn.of(p.size), b = d.box, m = d.h / 2;
    return [
      for (final (i, at, dir) in <(int, V3, V3)>[
        (0, V3(b.center.dx, d.h, b.center.dy), const V3(0, 1, 0)),
        (1, V3(b.right, m, b.center.dy), const V3(1, 0, 0)),
        (2, V3(b.left, m, b.center.dy), const V3(-1, 0, 0)),
        (3, V3(b.center.dx, m, b.bottom), const V3(0, 0, 1)),
        (4, V3(b.center.dx, m, b.top), const V3(0, 0, -1)),
      ])
        if (!(d.en == 'Wall' && i == 0) && !(d.en == 'Steel beam' && i != 0))
          if (p.out(dir) case final w when w.y > -0.5 && cam.depth(w) > (w.y > 0.5 ? -0.75 : -0.02) && cam.project(w).distance > 0.3) (i, _shown(p) + p.out(at), w)
    ];
  }

  /// Where a handle is drawn: a little out from the side, so it never hides it.
  Offset _handleAt((int, V3, V3) h) {
    final o = cam.project(h.$3);
    return toScreen(h.$2) + o / o.distance * 26;
  }

  bool _grabHandle(Offset at) {
    (int, V3, V3)? best;
    var near = 26.0;
    for (final h in _handles) {
      final d = (_handleAt(h) - at).distance;
      if (d < near) {
        near = d;
        best = h;
      }
    }
    if (best == null) return false;
    final p = a.parts[selected]!;
    _snapshot();
    _lifts = a.lift(p.uid);
    if (a.joinsOf(p.uid).isNotEmpty) {
      _relay();
      _undo.removeLast();
      g = _Gesture.none;
      _say(t('Unjoin it to change size.', 'افصلها عشان تغيّر المقاس.'), bad: true);
      return true;
    }
    HapticFeedback.selectionClick();
    pulling = best;
    _pullFrom = Drawn.of(p.size);
    g = _Gesture.pull;
    _set(() {});
    return true;
  }

  void _pull(Offset at) {
    final (side, _, dir) = pulling!;
    final p = a.parts[selected]!, d = at - startLocal;
    final o = cam.project(dir) * scale, by = (d.dx * o.dx + d.dy * o.dy) / o.distanceSquared;
    final was = _sideLen(_pullFrom!, side), raw = was + by, step = raw > 40 ? 5.0 : 1.0;
    final next = _pullFrom!.stretch(side, math.max(1.0, (raw / step).round() * step) - was);
    if (next == null || next.size == p.size) return;
    HapticFeedback.selectionClick();
    p.size = next.size;
    _ping();
  }

  double _sideLen(Drawn d, int side) => side == 0 ? d.h : side < 3 ? d.box.width : d.box.height;

  // ---------- panels ----------
  Widget _penPanel() {
    final cutting = pen == _Pen.hole || pen == _Pen.joint;
    final (title, hint) = switch (pen!) {
      _Pen.shape => (t('Draw a shape', 'ارسم شكل'), t('Round, square, any outline. It stands up when you lift your finger.', 'دائري، مربع، أي شكل. يوقف مجسم لما ترفع إصبعك.')),
      _Pen.wall => (t('Draw walls', 'ارسم جدران'), t('One line is one wall. Come back to the start and it is a room.', 'خط واحد جدار. ارجع للبداية تصير غرفة.')),
      _Pen.pipe => (t('Draw a pipe', 'ارسم أنبوب'), t('Draw the way it goes. The elbows go in by themselves.', 'ارسم مساره. الأكواع تركب بروحها.')),
      _Pen.beam => (t('Draw beams', 'ارسم جسور حديد'), t('Each straight line is a steel beam.', 'كل خط مستقيم جسر حديد.')),
      _Pen.hole => (t('Cut an opening', 'افتح فتحة'), t('Draw round the opening. It goes right through.', 'ارسم حول الفتحة. تخترق للجهة الثانية.')),
      _Pen.joint => (t('Add a pipe joint', 'أضف وصلة أنبوب'), t('Pick the size, then tap the side it goes on.', 'اختر المقاس، بعدين اضغط الجنب اللي تبيها عليه.')),
    };
    Widget tool(_Pen p, IconData i, String label) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => startDraw(p),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(color: pen == p ? brand.copperTint : brand.warmPaper, borderRadius: BorderRadius.circular(14), border: Border.all(color: pen == p ? brand.copper : brand.paperLine, width: 1.5)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(i, size: 24, color: pen == p ? brand.copper : brand.graphite),
                const SizedBox(height: 4),
                Text(label, maxLines: 1, style: brand.ui(12.5, weight: 600, color: brand.graphite)),
              ]),
            ),
          ),
        );
    return Container(
      color: brand.paperRaised,
      padding: EdgeInsets.fromLTRB(13, 8, 13, 14 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const SizedBox(width: 3),
          Expanded(child: Text(title, style: brand.display(18, weight: 650))),
          TextButton(onPressed: stopDraw, child: Text(t('Cancel', 'إلغاء'), style: brand.ui(14, weight: 600, color: brand.graphiteSoft))),
        ]),
        Padding(padding: const EdgeInsets.fromLTRB(3, 0, 3, 12), child: Text(hint, textDirection: ar ? TextDirection.rtl : TextDirection.ltr, style: brand.ui(13.5, color: brand.graphiteSoft, height: 1.35))),
        if (!cutting)
          Row(children: [
            tool(_Pen.shape, Icons.gesture_rounded, t('Shape', 'شكل')),
            tool(_Pen.wall, Icons.meeting_room_outlined, t('Walls', 'جدران')),
            tool(_Pen.pipe, Icons.route_outlined, t('Pipe', 'أنبوب')),
            tool(_Pen.beam, Icons.horizontal_rule_rounded, t('Beam', 'جسر')),
          ]),
        if (pen == _Pen.pipe || pen == _Pen.joint)
          Padding(
            padding: EdgeInsets.fromLTRB(3, cutting ? 0 : 12, 3, 0),
            child: Wrap(spacing: 8, runSpacing: 6, children: [for (final d in dnAll) _chip(dnLabel(d), d == penDn, () => _set(() => penDn = d))]),
          ),
      ]),
    );
  }

  /// The drawn shape's own settings, under Specs.
  List<Widget> _drawnSpecs(Placed p) {
    final d = Drawn.of(p.size), wall = d.en == 'Wall', beam = d.en == 'Steel beam', free = a.joinsOf(p.uid).isEmpty;
    void put(Drawn? n) {
      if (n == null) return _say(t("That doesn't fit with its openings.", 'هالمقاس ما يناسب الفتحات.'), bad: true);
      _snapshot();
      HapticFeedback.selectionClick();
      _set(() => p.size = n.size);
    }

    Widget number(String label, int side) {
      final len = _sideLen(d, side);
      return OutlinedButton(
        onPressed: !free
            ? null
            : () async {
                final v = await _askCm(label, len);
                if (v != null && mounted) put(d.stretch(side, v - len));
              },
        style: OutlinedButton.styleFrom(side: BorderSide(color: brand.paperLine, width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), minimumSize: const Size(0, 48)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: brand.ui(11.5, color: brand.graphiteSoft)),
          Text(cm(len), style: brand.mono(14, weight: 700, color: brand.graphite)),
        ]),
      );
    }

    Widget act(IconData i, String label, VoidCallback on) => ActionChip(
          onPressed: on,
          avatar: Icon(i, size: 18, color: brand.copper),
          label: Text(label),
          labelStyle: brand.ui(13, weight: 600, color: brand.graphite),
          backgroundColor: brand.warmPaper,
          side: BorderSide(color: brand.paperLine, width: 1.5),
          shape: const StadiumBorder(),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
    return [
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (!beam) number(wall ? t('Length', 'الطول') : t('Width', 'العرض'), 1),
        if (!beam) number(wall ? t('Height', 'الارتفاع') : t('Depth', 'العمق'), wall && p.out(const V3(0, 0, 1)).y < -0.5 ? 4 : 3),
        number(wall ? t('Thickness', 'السماكة') : beam ? t('Length', 'الطول') : t('Height', 'الارتفاع'), 0),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (wall) act(Icons.door_front_door_outlined, t('Door', 'باب'), () => _opening(p, 90, 210, 1)),
        if (wall) act(Icons.window_outlined, t('Window', 'نافذة'), () => _opening(p, 120, 100, 100)),
        if (wall && p.set != null && !a.parts.values.any((q) => q.set == p.set && q.en == 'Roof'))
          act(Icons.roofing_rounded, t('Roof', 'سقف'), () {
            _snapshot();
            HapticFeedback.mediumImpact();
            _set(() => a.addRoof(p.uid));
            _fit();
          }),
        if (!beam && d.top == 1) act(Icons.content_cut_rounded, t('Cut an opening', 'افتح فتحة'), () => startDraw(_Pen.hole)),
        if (!beam && !wall) act(Icons.adjust_rounded, t('Pipe joint', 'وصلة أنبوب'), () => startDraw(_Pen.joint)),
        if (!wall && free)
          act(Icons.flip_camera_android_outlined, beam != (p.up == 0) ? t('Lay it down', 'نوّمه') : t('Stand it up', 'وقّفه'), () {
            _snapshot();
            final low = p.worldBox.$1.y;
            _set(() {
              p.up = p.up == 0 ? 1 : 0;
              p.pos = p.pos + V3(0, low - p.worldBox.$1.y, 0);
            });
          }),
        if (p.set != null)
          act(Icons.call_split_rounded, t('Move on its own', 'حرّكه بروحه'), () {
            _snapshot();
            _set(() => p.set = null);
          }),
        if (d.holes.isNotEmpty) act(Icons.format_paint_outlined, t('Fill the openings', 'سكّر الفتحات'), () => put(d.change(holes: const []))),
      ]),
      if (!beam && !wall && d.holes.isEmpty && d.nozzles.isEmpty) ...[
        _rowLabel(t('TOP', 'من فوق')),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final (v, en, arText) in const [(1.0, 'Straight', 'مستقيم'), (0.5, 'Narrower', 'أضيق'), (0.0, 'Point', 'مدبب')]) _chip(t(en, arText), d.top == v, () => put(d.change(top: v))),
        ]),
      ],
      _rowLabel(t('COLOUR', 'اللون')),
      Wrap(spacing: 10, runSpacing: 10, children: [
        for (final MapEntry(key: name, value: c) in drawnColours.entries)
          Semantics(
            button: true,
            label: name,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => put(d.change(colour: name)),
              child: Container(width: 34, height: 34, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: d.colour == name ? brand.copper : brand.paperLine, width: d.colour == name ? 3 : 1.5))),
            ),
          ),
      ]),
      const SizedBox(height: 8),
    ];
  }

  Future<double?> _askCm(String title, double now) async {
    final text = now.round().toString();
    final c = TextEditingController(text: text)..selection = TextSelection(baseOffset: 0, extentOffset: text.length);
    double? read() => double.tryParse(c.text.trim())?.clamp(1, 3000).toDouble();
    return showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$title (${t('cm', 'سم')})'),
        content: TextField(controller: c, autofocus: true, keyboardType: TextInputType.number, onSubmitted: (_) => Navigator.pop(ctx, read()), decoration: const InputDecoration(suffixText: 'cm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, read()), child: Text(t('Set', 'تم'))),
        ],
      ),
    );
  }

  Widget _drawTile() => GestureDetector(
        onTap: () => startDraw(_Pen.shape),
        child: Container(
          width: 88,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(color: brand.copper, borderRadius: BorderRadius.circular(12)),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.draw_rounded, color: Colors.white, size: 28),
            const SizedBox(height: 6),
            Text(t('Draw it', 'ارسمها'), style: brand.ui(12, weight: 700, color: Colors.white)),
            Text(t('by hand', 'بإيدك'), style: brand.ui(10.5, color: Colors.white)),
          ]),
        ),
      );

  // ---------- a sketch, a photo or words into 3D ----------
  Future<void> _bringIn() async {
    final pick = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: brand.paperRaised,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) {
        Widget row(int i, IconData icon, String title, String sub) => ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              leading: Container(width: 44, height: 44, decoration: BoxDecoration(color: brand.copperTint, borderRadius: BorderRadius.circular(12)), child: Icon(icon, color: brand.copper)),
              title: Text(title, style: brand.ui(15.5, weight: 650, color: brand.graphite)),
              subtitle: Text(sub, style: brand.ui(13, color: brand.graphiteSoft, height: 1.3)),
              onTap: () => Navigator.pop(c, i),
            );
        return SafeArea(
          child: Directionality(
            textDirection: ar ? TextDirection.rtl : TextDirection.ltr,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text(t('Turn it into 3D', 'حوّلها ثلاثي الأبعاد'), style: brand.display(20, weight: 650))),
                row(0, Icons.photo_camera_outlined, t('Photograph a sketch', 'صوّر رسمة'), t('A drawing on paper, a bracket, a house. You can edit every piece after.', 'رسمة على ورق، حامل، بيت. وتقدر تعدّل كل قطعة بعدين.')),
                row(1, Icons.photo_library_outlined, t('Choose a sketch or photo', 'اختر رسمة أو صورة'), t('From your phone or computer.', 'من جوالك أو كمبيوترك.')),
                row(2, Icons.short_text_rounded, t('Describe it', 'اوصفها'), t('"A steel table 2 m long with a shelf under it."', '«طاولة حديد طولها ٢ متر وتحتها رف.»')),
                row(3, Icons.precision_manufacturing_outlined, t('One machine, as a part', 'ماكينة وحدة كقطعة'), t('A pump, motor or tank you can connect pipes to and use again.', 'مضخة أو موتور أو خزان توصل فيه أنابيب وتستخدمه مرة ثانية.')),
                const SizedBox(height: 12),
              ]),
            ),
          ),
        );
      },
    );
    if (pick == null || !mounted) return;
    if (pick == 3) return _makeMyPart();
    XFile? photo;
    if (pick < 2) {
      photo = await ImagePicker().pickImage(source: pick == 0 ? ImageSource.camera : ImageSource.gallery);
      if (photo == null || !mounted) return;
    }
    final said = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(photo == null ? t('What should I build?', 'وش أبني لك؟') : t('Anything to add?', 'تبي تضيف شي؟')),
        content: TextField(
          controller: said,
          autofocus: photo == null,
          minLines: 2,
          maxLines: 5,
          maxLength: 600,
          textDirection: ar ? TextDirection.rtl : null,
          decoration: InputDecoration(hintText: photo == null ? t('What it is, and its sizes if you know them', 'شنو هي، ومقاساتها إذا تعرفها') : t('What it is, or a size (optional)', 'شنو هي، أو مقاس (اختياري)')),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: Text(t('Cancel', 'إلغاء'))), FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(t('Build it', 'ابنها')))],
      ),
    );
    final words = said.text.trim();
    if (go != true || !mounted || (photo == null && words.isEmpty)) return;

    var stopped = false;
    final stage = ValueNotifier(t('Reading it…', 'أقراها…'));
    final nav = Navigator.of(context);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        content: Row(children: [
          SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: brand.copper)),
          const SizedBox(width: 18),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              ValueListenableBuilder(valueListenable: stage, builder: (_, v, __) => Text(v, style: brand.ui(15.5, weight: 600, color: brand.graphite))),
              Text(t('This can take a minute or two.', 'ممكن تاخذ دقيقة أو دقيقتين.'), style: brand.ui(13, color: brand.graphiteSoft)),
            ]),
          ),
        ]),
        actions: [TextButton(onPressed: () { stopped = true; Navigator.pop(c); }, child: Text(t('Cancel', 'إلغاء')))],
      ),
    );
    Map<String, dynamic>? model;
    try {
      final image = photo == null ? null : await forClaude(await decode(await photo.readAsBytes(), maxEdge: 1536), max: 1536);
      final ask = {'image': image, 'hint': words, 'lang': ar ? 'ar' : 'en'};
      model = Map<String, dynamic>.from(await Api.i.post('/api/sketch', ask) as Map);
      if (!stopped && model['can_make'] == true) {
        // Let it see what it built, next to the sketch, and put its own mistakes right.
        stage.value = t('Checking it against yours…', 'أقارنها برسمتك…');
        try {
          final draft = Assembly()..build3D(model);
          if (draft.parts.isNotEmpty) {
            final better = Map<String, dynamic>.from(await Api.i.post('/api/sketch', {...ask, 'draft': model, 'render': await _picture(draft)}) as Map);
            if (better['can_make'] == true && (Assembly()..build3D(better)).parts.isNotEmpty) model = better;
          }
        } catch (_) {
          // The first one stands.
        }
      }
    } catch (_) {
      model = null;
    }
    if (stopped || !mounted) return;
    nav.pop();
    if (model == null) return _say(t("Couldn't build it. Check the connection and try again.", 'ما قدرت أبنيها. تأكد من الاتصال وجرّب مرة ثانية.'), bad: true);
    final trial = Assembly()..build3D(model);
    if (model['can_make'] != true || trial.parts.isEmpty) return _say(model['reply'] as String? ?? t("I couldn't make out a shape in it.", 'ما قدرت أميّز شكل فيها.'), bad: true);
    final k = await _confirmModel(model, trial);
    if (k == null || !mounted) return;
    _snapshot();
    // Clear of what is already on the table.
    final (lo, hi) = trial.bounds;
    final at = a.parts.isEmpty ? V3.zero : V3(a.bounds.$2.x - lo.x * k + 40, 0, (a.bounds.$1.z + a.bounds.$2.z) / 2 - (lo.z + hi.z) / 2 * k);
    HapticFeedback.mediumImpact();
    _set(() {
      a.build3D(model!, k: k, at: at);
      selected = null;
    });
    _fit();
    _say(t('Built. Tap any piece to change it.', 'انبنت. اضغط أي قطعة تعدلها.'));
  }

  Future<String> _picture(Assembly m) async {
    final rec = ui.PictureRecorder();
    const size = Size(900, 700);
    final c = Canvas(rec)..drawRect(Offset.zero & size, Paint()..color = Colors.white);
    PartPainter(m.whole, IsoView.frontRight).paint(c, size);
    return dataUrl(await rec.endRecording().toImage(900, 700));
  }

  /// He sees it first, and can put right the one size everything hangs on. Returns how much to scale it.
  Future<double?> _confirmModel(Map<String, dynamic> model, Assembly trial) {
    final (lo, hi) = trial.bounds;
    final d = hi - lo, wide = math.max(d.x, d.z), mesh = trial.whole;
    final size = TextEditingController(text: wide.round().toString());
    double? scaleBy() => switch (double.tryParse(size.text.trim())) { final v? when v >= 1 && v <= 6000 => (v / wide - 1).abs() < 0.006 ? 1 : v / wide, _ => null };
    return showDialog<double>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text((ar ? model['ar'] : model['en']) as String? ?? ''),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 320,
              height: 240,
              decoration: BoxDecoration(color: brand.warmPaper, borderRadius: BorderRadius.circular(14)),
              child: CustomPaint(painter: PartPainter(mesh, IsoView.frontRight)),
            ),
            const SizedBox(height: 12),
            Text(model['reply'] as String? ?? '', textDirection: ar ? TextDirection.rtl : null, style: brand.ui(14.5, color: brand.graphite, height: 1.35)),
            const SizedBox(height: 12),
            TextField(
              controller: size,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: t('Longest side', 'أطول جنب'),
                suffixText: 'cm',
                helperText: model['sizes'] == 'his' ? t('From the sizes you gave.', 'من المقاسات اللي عطيتني.') : t('My guess. Put the real size and the rest follows.', 'هذا تخميني. حط المقاس الصحيح والباقي يتبعه.'),
                helperMaxLines: 2,
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(t('Not this', 'مو هذي'))),
          FilledButton(onPressed: () { final k = scaleBy(); if (k != null) Navigator.pop(c, k); }, child: Text(t('Put on the table', 'حطها على الطاولة'))),
        ],
      ),
    );
  }

  // ---------- on the table ----------
  void _paintDrawing(Canvas canvas) {
    void tag(String text, Offset at) {
      final tp = TextPainter(text: TextSpan(text: text, style: brand.mono(13, weight: 700, color: Colors.white)), textDirection: TextDirection.ltr)..layout();
      final x = (at.dx - tp.width / 2 - 8).clamp(6.0, math.max(6.0, stage.width - tp.width - 22)).toDouble(), y = (at.dy - tp.height / 2 - 4).clamp(6.0, math.max(6.0, stage.height - tp.height - 14)).toDouble();
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, tp.width + 16, tp.height + 8), const Radius.circular(8)), Paint()..color = brand.copper);
      tp.paint(canvas, Offset(x + 8, y + 4));
    }

    if (ink.length > 1) {
      final path = Path()..addPolygon([for (final p in ink) toScreen(p)], false);
      for (final (w, c) in [(9.0, Colors.white.withValues(alpha: 0.75)), (4.5, brand.copper)]) {
        canvas.drawPath(path, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = c);
      }
      final part = pen == _Pen.hole ? a.parts[selected] : null;
      final flat = [for (final p in ink) part == null ? Offset(p.x, p.z) : _flatten(part, p)], b = boxOf(flat);
      if (pen != _Pen.pipe && pen != _Pen.beam && closes(flat)) canvas.drawCircle(toScreen(ink.first), 13, Paint()..color = portOk.withValues(alpha: 0.45));
      tag('${cm(b.width)} × ${cm(b.height)}', toScreen(ink.last) - const Offset(0, 46));
    }
    for (final h in _handles) {
      final on = g == _Gesture.pull && pulling?.$1 == h.$1;
      if (g == _Gesture.pull && !on) continue;
      final q = _handleAt(h), o = cam.project(h.$3), u = o / o.distance, side = Offset(-u.dy, u.dx);
      canvas.drawLine(toScreen(h.$2), q, Paint()
        ..color = brand.copper
        ..strokeWidth = 2.5);
      canvas.drawCircle(q, on ? 16 : 13, Paint()..color = Colors.white);
      canvas.drawCircle(q, on ? 14 : 11, Paint()..color = brand.copper);
      for (final s in [1.0, -1.0]) {
        final tip = q + u * 7 * s; // a two-way arrow: pull out or push in
        canvas.drawPath(Path()..addPolygon([tip, tip - u * 4.5 * s + side * 4, tip - u * 4.5 * s - side * 4], true), Paint()..color = Colors.white);
      }
      if (on) tag(cm(_sideLen(Drawn.of(a.parts[selected]!.size), h.$1)), q - const Offset(0, 40));
    }
  }
}
