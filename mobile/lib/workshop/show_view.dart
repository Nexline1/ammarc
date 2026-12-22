// Share or export: one sheet for every file a build can leave as. Filming happens off screen, frame by frame.
part of 'workshop_view.dart';

typedef _File = (Uint8List bytes, String name, String mime);

extension on _WorkshopViewState {
  /// The stage as a picture of [size], in the state asked for. State is swapped and put back in one go, so the
  /// screen never shows it.
  Future<ui.Image> _shot(Size size, {double? yaw, double apart = 0, Sim? running, double at = 0, double ratio = 1, required double k, required V3 mid}) {
    final was = (stage: stage, yaw: this.yaw, scale: scale, pan: pan, selected: selected, sim: sim, clock: clock, explode: _explode.value, off: _explodeOff, level: Map.of(level), dark: brand.darkMode);
    final rec = ui.PictureRecorder(), c = Canvas(rec)..scale(ratio);
    try {
      _shooting = true;
      brand.darkMode = false; // others see it in daylight, whatever his own screen is set to
      stage = size;
      this.yaw = yaw ?? this.yaw;
      scale = k;
      selected = null;
      _explodeOff = apart == 0 ? {} : a.explodeOffsets();
      _explode.value = apart;
      pan = Offset(0, size.height * 0.04) - cam.project(mid) * k;
      sim = running;
      clock = at;
      level.clear();
      running?.fills.forEach((uid, way) => level[uid] = ((way < 0 ? 0.8 : 0.2) + way * at * 0.1).clamp(0.0, 1.0));
      _PaperPainter(brand.darkMode).paint(c, size);
      _StagePainter(this).paint(c, size);
    } finally {
      _shooting = false;
      brand.darkMode = was.dark;
      stage = was.stage;
      this.yaw = was.yaw;
      scale = was.scale;
      pan = was.pan;
      selected = was.selected;
      sim = was.sim;
      clock = was.clock;
      _explodeOff = was.off;
      _explode.value = was.explode;
      level
        ..clear()
        ..addAll(was.level);
    }
    return rec.endRecording().toImage((size.width * ratio).round(), (size.height * ratio).round());
  }

  /// The scale and middle that keep the whole build inside [size] from every one of [yaws], and also [apart].
  (double, V3) _frameFor(Size size, List<double> yaws, {bool apart = false}) {
    var lo = const V3(double.infinity, double.infinity, double.infinity), hi = lo * -1;
    for (final p in a.parts.values) {
      final (l, h) = p.worldBox;
      lo = V3(math.min(lo.x, l.x), math.min(lo.y, l.y), math.min(lo.z, l.z));
      hi = V3(math.max(hi.x, h.x), math.max(hi.y, h.y), math.max(hi.z, h.z));
    }
    final mid = (lo + hi) * 0.5, off = apart ? a.explodeOffsets() : const <String, V3>{};
    var w = 1.0, h = 1.0;
    for (final y in yaws) {
      final cam = Camera.angles(y, pitch), c = cam.project(mid);
      for (final p in a.parts.values) {
        for (final shift in [V3.zero, if (off[p.uid] != null) off[p.uid]!]) {
          final b = meshOf(p).projectedBounds(cam).shift(cam.project(p.pos + shift) - c);
          w = math.max(w, math.max(-b.left, b.right));
          h = math.max(h, math.max(-b.top, b.bottom));
        }
      }
    }
    return (math.min(size.width * 0.43 / w, size.height * 0.43 / h).clamp(0.02, 6.0), mid);
  }

  Future<_File> _makeFilm(String kind, String name, void Function(double) progress) async {
    const size = Size(480, 480);
    final n = kind == 'turn' ? 48 : 36, from = yaw;
    final (k, mid) = _frameFor(size, kind == 'turn' ? [for (var i = 0; i < 12; i++) i * math.pi / 6] : [yaw], apart: kind == 'apart');
    final running = kind == 'run' ? simulate(a) : null;
    double ease(double t) => Curves.easeInOutCubic.transform(t.clamp(0.0, 1.0));
    final bytes = await film(
      n,
      (i) => _shot(
        size,
        k: k,
        mid: mid,
        yaw: kind == 'turn' ? from + i / n * 2 * math.pi : from,
        apart: kind == 'apart' ? ease((i - 4) / 10) - ease((i - 22) / 10) : 0,
        running: running,
        at: i / n * 8 * 26 / 70, // eight steps of the flow, so the loop has no jump
      ),
      progress: progress,
    );
    return (bytes, '$name-$kind.gif', 'image/gif');
  }

  Future<ui.Image> _still(Size size, {bool apart = false}) {
    final (k, mid) = _frameFor(size, [yaw], apart: apart);
    return _shot(size, k: k, mid: mid, ratio: 2, apart: apart ? 1 : 0);
  }

  Future<_File> _makeProposal(String title, String name) async {
    final works = simulate(a);
    final bytes = await proposal(
      a,
      title: title,
      arabic: ar,
      picture: await _still(const Size(680, 510)),
      apart: a.joins.isEmpty ? null : await _still(const Size(680, 900), apart: true),
      works: works.ok ? works.story : null,
    );
    return (bytes, '$name.pdf', 'application/pdf');
  }

  Future<void> _openShow() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        constraints: const BoxConstraints(maxWidth: 560),
        builder: (_) => _ShowSheet(this),
      );
}

class _ShowSheet extends StatefulWidget {
  const _ShowSheet(this.s);
  final _WorkshopViewState s;
  @override
  State<_ShowSheet> createState() => _ShowSheetState();
}

class _ShowSheetState extends State<_ShowSheet> {
  _WorkshopViewState get s => widget.s;
  String t(String en, String ar) => s.t(en, ar);
  Color get _soft => brand.graphite.withValues(alpha: 0.66);
  String get _unnamed => t('Workshop build', 'مجسم الورشة');
  late final title = TextEditingController(text: _unnamed);
  late final bool runs = simulate(s.a).turning.isNotEmpty;
  String? making; // which file is being made
  double? done; // how far the film is
  String? note; // what went wrong, or where it was saved
  _File? file;

  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  Future<void> _make(String id) async {
    if (making != null) return;
    final head = title.text.trim().isEmpty ? _unnamed : title.text.trim();
    final clean = head.replaceAll(RegExp(r'[^\w؀-ۿ -]'), '').trim().replaceAll(RegExp(r'\s+'), '-');
    final name = clean.isEmpty ? 'ammarc-build' : clean;
    FocusScope.of(context).unfocus();
    setState(() {
      making = id;
      done = null;
      note = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 60)); // show the row working before the heavy part
    try {
      final f = switch (id) {
        'pdf' => await s._makeProposal(head, name),
        'png' => (await png(await s._still(const Size(800, 600))), '$name.png', 'image/png'),
        'csv' => (partsCsv(s.a, arabic: s.ar), '$name-parts.csv', 'text/csv'),
        'glb' => (glb(s.a), '$name.glb', 'model/gltf-binary'),
        'stl' => (stl(s.a), '$name.stl', 'model/stl'),
        _ => await s._makeFilm(id, name, (v) {
            if (mounted) setState(() => done = v);
          }),
      };
      if (mounted) setState(() => file = f);
    } catch (e) {
      debugPrint('export $id: $e');
      if (mounted) setState(() => note = t('That file didn’t come out. Try again.', 'الملف ما طلع. جرّب مرة ثانية.'));
    } finally {
      if (mounted) setState(() => making = null);
    }
  }

  /// Its own tap: a phone only opens its share sheet straight from a finger, not after seconds of work.
  Future<void> _send() async {
    String? said;
    try {
      if (await give(file!)) said = t('Saved to Downloads.', 'انحفظ في التنزيلات.');
    } catch (_) {
      said = t('Your phone can’t share this kind of file from here. Open Ammarc on a computer to download it.', 'جوالك ما يقدر يشارك هالنوع من هني. افتح عمّارك على الكمبيوتر ونزّله.');
    }
    if (mounted) setState(() => note = said);
  }

  Widget _row(String id, IconData icon, String name, String what) => InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: making == null ? () => _make(id) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          child: Row(children: [
            Container(width: 42, height: 42, decoration: BoxDecoration(color: brand.warmPaper, borderRadius: BorderRadius.circular(12)), child: Icon(icon, size: 21, color: brand.copper)),
            const SizedBox(width: 13),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: brand.ui(15, weight: 650, color: brand.graphite)),
                Text(what, style: brand.ui(12.5, color: _soft)),
              ]),
            ),
            if (making == id) SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, value: done, color: brand.copper)),
          ]),
        ),
      );

  Widget _head(String s) => Padding(padding: const EdgeInsets.fromLTRB(6, 14, 6, 2), child: Text(s, style: brand.mono(11, weight: 600, color: _soft)));

  List<Widget> _choices() => [
        Padding(padding: const EdgeInsets.fromLTRB(6, 0, 6, 6), child: Text(t('Name on the file', 'الاسم على الملف'), style: brand.ui(12.5, weight: 600, color: _soft))),
        TextField(
          controller: title,
          maxLength: 60,
          style: brand.ui(15.5, color: brand.graphite),
          decoration: InputDecoration(counterText: '', filled: true, fillColor: brand.warmPaper, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
        ),
        _head(t('TO SHOW', 'للعرض')),
        _row('pdf', Icons.picture_as_pdf_outlined, t('Proposal (PDF)', 'مقترح (PDF)'), t('Picture, sizes, parts list and how it goes together', 'الصورة والمقاسات وقائمة القطع والتركيب')),
        _row('png', Icons.image_outlined, t('Picture', 'صورة'), t('From where you are looking now', 'من نفس زاويتك الحين')),
        if (runs) _row('run', Icons.play_circle_outline_rounded, t('Film: running', 'فيلم: يشتغل'), t('Plays by itself in WhatsApp and slides', 'يشتغل بروحه في الواتساب والعروض')),
        _row('turn', Icons.threesixty_rounded, t('Film: all the way round', 'فيلم: لفة كاملة'), t('Seen from every side', 'من كل الجهات')),
        if (s.a.joins.isNotEmpty) _row('apart', Icons.open_in_full_rounded, t('Film: coming apart', 'فيلم: يتفكك'), t('Apart and back together', 'يتفكك ويرجع يتركب')),
        _head(t('TO BUILD FROM', 'للتنفيذ')),
        _row('csv', Icons.table_chart_outlined, t('Parts list (Excel)', 'قائمة القطع (إكسل)'), t('Counts, sizes, bolt sets and welds', 'العدد والمقاسات والبراغي واللحامات')),
        _row('glb', Icons.view_in_ar_outlined, t('3D model in colour (GLB)', 'مجسم ملوّن (GLB)'), t('For Blender, SketchUp and PowerPoint', 'لبلندر وسكتش أب وباوربوينت')),
        _row('stl', Icons.architecture_rounded, t('3D model for CAD (STL)', 'مجسم للكاد (STL)'), t('In millimetres, for CAD and 3D printing', 'بالمليمتر، للكاد والطباعة')),
      ];

  List<Widget> _ready(_File f) {
    final (bytes, name, mime) = f;
    final size = bytes.length > 900000 ? '${(bytes.length / 1e6).toStringAsFixed(1)} MB' : '${(bytes.length / 1000).ceil()} KB';
    return [
      if (mime.startsWith('image/'))
        ClipRRect(borderRadius: BorderRadius.circular(16), child: ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.45), child: Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true)))
      else
        Container(
          padding: const EdgeInsets.symmetric(vertical: 30),
          decoration: BoxDecoration(color: brand.warmPaper, borderRadius: BorderRadius.circular(16)),
          child: Icon(switch (mime) { 'application/pdf' => Icons.picture_as_pdf_outlined, 'text/csv' => Icons.table_chart_outlined, _ => Icons.view_in_ar_outlined }, size: 46, color: brand.copper),
        ),
      const SizedBox(height: 10),
      Text('$name · $size', textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: brand.ui(13, color: _soft)),
      const SizedBox(height: 14),
      FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: brand.copper, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(50), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        onPressed: _send,
        icon: Icon(hasMouse ? Icons.download_rounded : Icons.ios_share_rounded),
        label: Text(hasMouse ? t('Download', 'نزّل') : t('Send or save', 'أرسل أو احفظ'), style: brand.ui(15.5, weight: 650, color: Colors.white)),
      ),
      TextButton(
        onPressed: () => setState(() => file = note = null),
        child: Text(t('Make another', 'سوّ غيره'), style: brand.ui(14.5, weight: 600, color: brand.graphite)),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final f = file;
    return SafeArea(
      child: Directionality(
        textDirection: s.ar ? TextDirection.rtl : TextDirection.ltr,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 14 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(f == null ? t('Share this build', 'شارك المجسم') : t('Ready', 'جاهز'), style: brand.display(20, weight: 650))),
            const SizedBox(height: 12),
            if (note != null) Padding(padding: const EdgeInsets.fromLTRB(6, 0, 6, 12), child: Text(note!, style: brand.ui(13.5, weight: 600, color: brand.copper))),
            ...f == null ? _choices() : _ready(f),
          ]),
        ),
      ),
    );
  }
}
