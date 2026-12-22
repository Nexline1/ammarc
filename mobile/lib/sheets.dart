// Bottom sheets: ideas, elements, versions, chat, share — and the full-screen before/after.
import 'dart:math' as math;
import 'dart:ui' as dui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'export.dart';
import 'brand.dart' show warmPaper, paperDeep, paperRaised, paperLine, copperTint, copper, graphite, graphiteSoft, display, ui;
import 'models.dart';
import 'raster.dart' hide ink; // that one is for drawing on pictures and is always dark; text here is graphite
import 'state.dart';
import 'turn.dart';
import 'workshop/workshop_view.dart' show lastExploded;

AppState get _s => AppState.i;

Future<void> _sheet(BuildContext context, String title, Widget Function(BuildContext) body, {double height = 0.85}) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      backgroundColor: warmPaper,
      builder: (c) => ListenableBuilder(
        listenable: _s,
        builder: (c, _) => Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            height: MediaQuery.of(c).size.height * height,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text(title, style: display(22, color: graphite))),
              Expanded(child: body(c)),
            ]),
          ),
        ),
      ),
    );

// ---------- Ideas ----------
Future<void> showIdeas(BuildContext context) {
  _s.refreshProjects().catchError((_) {});
  return _sheet(context, _s.t('ideas'), (c) => ListView(padding: EdgeInsets.symmetric(horizontal: 12), children: [
        ListTile(
          leading: CircleAvatar(backgroundColor: copperTint, child: Icon(Icons.add_rounded, color: graphite)),
          title: Text(_s.t('newIdea'), style: TextStyle(fontWeight: FontWeight.w600)),
          onTap: () {
            Navigator.pop(c);
            _s.open(_s.newProject());
          },
        ),
        for (final p in _s.projects)
          ListTile(
            selected: p.id == _s.project?.id,
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(width: 48, height: 48, child: p.thumb == null ? ColoredBox(color: paperDeep) : Image.network(Api.i.fileUrl(p.thumb!), headers: Api.i.imageHeaders, fit: BoxFit.cover)),
            ),
            title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(_ago(p.updatedAt)),
            onTap: () {
              Navigator.pop(c);
              _s.openId(p.id).catchError((Object e) => _s.oops(e));
            },
          ),
      ]));
}

String _ago(int ms) {
  final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
  if (d.inMinutes < 1) return 'now';
  if (d.inHours < 1) return '${d.inMinutes} min';
  if (d.inDays < 1) return '${d.inHours} h';
  return '${d.inDays} d';
}

// ---------- Elements ----------
List<CatalogItem>? _catalog;
List<Map<String, dynamic>> _cats = [];
List<({String file, String name})> _mine = []; // parts he made ("make it an element"), newest first

Future<void> showElements(BuildContext context, {VoidCallback? onAdded}) async {
  if (_catalog == null) {
    try {
      final j = await Api.i.get('/api/catalog') as Map<String, dynamic>;
      _catalog = [for (final i in j['items'] as List) CatalogItem.fromJson(i)];
      _cats = [for (final c in j['categories'] as List) c as Map<String, dynamic>];
    } catch (e) {
      return _s.oops(e);
    }
  }
  try {
    _mine = [for (final x in (await Api.i.get('/api/parts') as List).reversed) (file: x['file'] as String, name: x['name'] as String)];
  } catch (_) {} // his parts are a bonus; the catalogue still opens
  if (!context.mounted) return;
  return _sheet(context, _s.t('elements'), (c) => _Elements(onPick: (i) {
        Navigator.pop(c);
        addCatalog(i).then((_) => onAdded?.call()).catchError((Object e) => _s.oops(e));
      }, onMine: (file, name) {
        Navigator.pop(c);
        addMyPart(file, name).then((_) => onAdded?.call()).catchError((Object e) => _s.oops(e));
      }));
}

// Arabic-tolerant matching, as on the website: no diacritics/tatweel, one alef/ya/ta-marbuta form, Western digits.
String norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[ً-ٰٟـ]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAllMapped(RegExp('[٠-٩]'), (m) => '${'٠١٢٣٤٥٦٧٨٩'.indexOf(m[0]!)}');

class _Elements extends StatefulWidget {
  const _Elements({required this.onPick, required this.onMine});
  final ValueChanged<CatalogItem> onPick;
  final void Function(String file, String name) onMine;
  @override
  State<_Elements> createState() => _ElementsState();
}

class _ElementsState extends State<_Elements> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final words = norm(q).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final items = _catalog!.where((i) {
      final hay = norm([i.id, i.en, i.ar, ...i.syn].join(' '));
      return words.every(hay.contains);
    }).toList();
    final ar = _s.lang == 'ar';
    return Column(children: [
      Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: TextField(
          onChanged: (v) => setState(() => q = v),
          decoration: InputDecoration(hintText: _s.t('search'), prefixIcon: Icon(Icons.search_rounded), filled: true, fillColor: paperDeep, border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none)),
        ),
      ),
      Expanded(
        child: items.isEmpty
            ? Center(child: Text(_s.t('nothing')))
            : CustomScrollView(slivers: [
                if (_mine.isNotEmpty && words.isEmpty) ...[
                  SliverToBoxAdapter(child: Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 6), child: Text(_s.t('myParts'), style: TextStyle(fontWeight: FontWeight.w700, color: graphite)))),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    sliver: SliverGrid.count(crossAxisCount: 3, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 0.9, children: [
                      for (final m in _mine)
                        Material(
                          color: paperRaised,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: copper.withValues(alpha: 0.35))),
                          clipBehavior: Clip.antiAlias, // a tile paints itself, inside the scrolling list (Ink painted on the sheet and slid over the search bar)
                          child: InkWell(
                          onTap: () => widget.onMine(m.file, m.name),
                            child: Column(children: [
                              Expanded(child: Padding(padding: EdgeInsets.all(8), child: Image.network(Api.i.fileUrl(m.file), headers: Api.i.imageHeaders, fit: BoxFit.contain))),
                              Padding(padding: EdgeInsets.fromLTRB(6, 0, 6, 8), child: Text(m.name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                            ]),
                          ),
                        ),
                    ]),
                  ),
                ],
                for (final cat in _cats)
                  if (items.any((i) => i.cat == cat['id'])) ...[
                    SliverToBoxAdapter(child: Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 6), child: Text((ar ? cat['ar'] : cat['en']) as String, style: TextStyle(fontWeight: FontWeight.w700, color: graphite)))),
                    SliverPadding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      sliver: SliverGrid.count(crossAxisCount: 3, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 0.9, children: [
                        for (final i in items.where((i) => i.cat == cat['id']))
                          Material(
                            color: paperRaised,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: Color(0x14000000))),
                            clipBehavior: Clip.antiAlias, // a tile paints itself, inside the scrolling list (Ink painted on the sheet and slid over the search bar)
                            child: InkWell(
                            onTap: () => widget.onPick(i),
                              child: Column(children: [
                                Expanded(child: Padding(padding: EdgeInsets.all(10), child: SvgPicture.network(Api.i.abs('/elements/${i.id}.svg'), headers: Api.i.cookie))),
                                Padding(padding: EdgeInsets.fromLTRB(6, 0, 6, 8), child: Text(ar ? i.ar : i.en, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                              ]),
                            ),
                          ),
                      ]),
                    ),
                  ],
                SliverToBoxAdapter(child: SizedBox(height: 24)),
              ]),
      ),
    ]);
  }
}

// ---------- Versions ----------
Future<void> showVersions(BuildContext context) => _sheet(context, _s.t('versions'), (c) {
      final p = _s.project!;
      return ListView(padding: EdgeInsets.symmetric(horizontal: 12), children: [
        for (final v in p.versions.reversed)
          ListTile(
            selected: v.id == p.current,
            selectedTileColor: copperTint,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            leading: ClipRRect(borderRadius: BorderRadius.circular(10), child: SizedBox(width: 56, height: 56, child: Image.network(Api.i.fileUrl(v.file), headers: Api.i.imageHeaders, fit: BoxFit.cover))),
            title: Text(v.note == 'photo' || v.note == 'blank' ? _s.t('original') : v.note == 'sketch' ? _s.t('myDrawing') : v.note, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text(_ago(v.at)),
            onTap: () {
              if (_s.busy != null) return;
              _s.edit((p) {
                p.current = v.id;
                p.scene.pxPerCm = null; // another picture, another camera: the scale no longer holds
              });
              Navigator.pop(c);
            },
          ),
      ]);
    });

// ---------- Before / after ----------
Future<void> showCompare(BuildContext context) {
  final p = _s.project!;
  final after = p.version!;
  final before = p.versions.firstWhere((v) => v.id == after.parent);
  return Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => _Compare(before: before, after: after)));
}

class _Compare extends StatefulWidget {
  const _Compare({required this.before, required this.after});
  final Version before, after;
  @override
  State<_Compare> createState() => _CompareState();
}

class _CompareState extends State<_Compare> {
  double split = 0.5;
  @override
  Widget build(BuildContext context) {
    final t = _s.t;
    return Scaffold(
      backgroundColor: Color(0xFF16191D), // a dark room for comparing, day or night
      appBar: AppBar(backgroundColor: Color(0xFF16191D), foregroundColor: Color(0xFFF4EEDF), title: Text(t('compare'))),
      body: FutureBuilder<List<dui.Image>>(
        future: Future.wait([loadImage(Api.i.fileUrl(widget.before.file)), loadImage(Api.i.fileUrl(widget.after.file))]),
        builder: (context, snap) {
          if (!snap.hasData) return Center(child: CircularProgressIndicator());
          final [b, a] = snap.data!;
          return LayoutBuilder(builder: (context, c) {
            final s = math.min(c.maxWidth / a.width, c.maxHeight / a.height);
            final w = a.width * s, h = a.height * s;
            return Center(
              child: GestureDetector(
                onHorizontalDragUpdate: (d) => setState(() => split = (split + d.delta.dx / w).clamp(0.0, 1.0)),
                onTapDown: (d) => setState(() => split = (d.localPosition.dx / w).clamp(0.0, 1.0)),
                child: SizedBox(
                  width: w, height: h,
                  child: Stack(children: [
                    Positioned.fill(child: RawImage(image: a, fit: BoxFit.fill)),
                    Positioned.fill(child: ClipRect(clipper: _Left(split), child: RawImage(image: b, fit: BoxFit.fill))),
                    Positioned(left: w * split - 1, top: 0, bottom: 0, child: Container(width: 2, color: Colors.white)),
                    Positioned(left: w * split - 18, top: h / 2 - 18, child: Container(width: 36, height: 36, decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: Icon(Icons.compare_arrows_rounded, color: Color(0xFF16191D)))),
                    Positioned(left: 10, top: 10, child: _tag(t('before'))),
                    Positioned(right: 10, top: 10, child: _tag(t('after'))),
                  ]),
                ),
              ),
            );
          });
        },
      ),
    );
  }

  Widget _tag(String s) => Container(padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)), child: Text(s, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)));
}

class _Left extends CustomClipper<Rect> {
  _Left(this.f);
  final double f;
  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * f, size.height);
  @override
  bool shouldReclip(_Left old) => old.f != f;
}

// ---------- Chat ----------
Future<void> showChat(BuildContext context, void Function([String?]) send) => _sheet(context, _s.t('assistant'), (c) {
      final msgs = _s.project?.messages ?? [];
      void go(String text) {
        Navigator.pop(c);
        send(text);
      }

      if (msgs.isEmpty) return Center(child: Padding(padding: EdgeInsets.all(24), child: Text(_s.t('emptyChat'), textAlign: TextAlign.center)));
      return ListView(reverse: true, padding: EdgeInsets.fromLTRB(14, 0, 14, 16), children: [
        for (final m in msgs.reversed)
          Align(
            alignment: m.role == 'user' ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
            child: Container(
              margin: EdgeInsets.symmetric(vertical: 4),
              constraints: BoxConstraints(maxWidth: 320),
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: m.role == 'user' ? graphite : paperDeep, borderRadius: BorderRadius.circular(18)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(m.text, style: TextStyle(color: m.role == 'user' ? warmPaper : graphite, height: 1.35)),
                if (m.chips != null || m.fix != null || m.rule != null) SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final ch in m.chips ?? <Chip2>[]) ActionChip(label: Text(ch.label), onPressed: () => go(ch.send)),
                  if (m.fix != null) ActionChip(avatar: Icon(Icons.build_rounded, size: 16), label: Text(_s.t('fixIt')), onPressed: () => go(m.fix!)),
                  if (m.rule != null) ActionChip(avatar: Icon(Icons.bookmark_add_outlined, size: 16), label: Text(_s.t('useRule')), onPressed: () => saveRule(m.rule!)),
                ]),
              ]),
            ),
          ),
      ]);
    });

Future<void> saveRule(String text) async {
  try {
    final mem = await Api.i.get('/api/memory') as Map<String, dynamic>;
    (mem['rules'] as List).add({'id': uid(), 'text': text});
    await Api.i.put('/api/memory', mem);
    _s.say(_s.t('ruleSaved'));
  } catch (e) {
    _s.oops(e);
  }
}

// ---------- Share ----------
Future<dui.Image> _picture() async => compose(await currentBase(), _s.project!.scene, marks: 'annotations');

Future<void> _sharePicture({String? text}) async {
  final bytes = await png(await _picture());
  await SharePlus.instance.share(ShareParams(text: text, files: [XFile.fromData(bytes, mimeType: 'image/png', name: 'ammarc.png')], fileNameOverrides: ['ammarc.png']));
}

Future<void> showShare(BuildContext context) {
  final title = _s.lang == 'ar' ? 'التصدير والمقترح' : 'Export and proposal';
  final screen = MediaQuery.sizeOf(context);
  if (screen.width < 900) return _sheet(context, title, (c) => _Share(wide: false), height: 0.92);
  // A computer has room: the picture on one side, the proposal on the other.
  return showDialog(
    context: context,
    builder: (c) => Dialog(
      backgroundColor: warmPaper,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28), side: BorderSide(color: paperLine)),
      clipBehavior: Clip.antiAlias,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 980,
          height: math.min(700, screen.height * 0.9),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: EdgeInsets.fromLTRB(28, 18, 16, 10),
              child: Row(children: [
                Expanded(child: Text(title, style: display(24, color: graphite))),
                IconButton(tooltip: _s.t('close'), icon: Icon(Icons.close_rounded, color: graphite), onPressed: () => Navigator.pop(c)),
              ]),
            ),
            Expanded(child: _Share(wide: true)),
          ]),
        ),
      ),
    ),
  );
}

class _Share extends StatefulWidget {
  const _Share({required this.wide});
  final bool wide;
  @override
  State<_Share> createState() => _ShareState();
}

class _ShareState extends State<_Share> {
  static const keys = ['title', 'hazard', 'consequence', 'solution'];
  late final fields = {for (final k in keys) k: TextEditingController(text: (_s.project?.pitch?[k] as String?) ?? '')};
  bool drafting = false, mailing = false, sharing = false, saving = false, withMarks = true;
  Format format = Format.png;

  Future<void> save() async {
    setState(() => saving = true);
    try {
      final pic = await compose(await currentBase(), _s.project!.scene, marks: withMarks ? 'annotations' : 'none');
      final saved = await give(await exportAs(format, picture: pic, project: _s.project!, rtl: _s.lang == 'ar', pitch: {for (final k in keys) k: fields[k]!.text}));
      if (saved) _s.say(_s.lang == 'ar' ? 'انحفظ في التنزيلات.' : 'Saved to Downloads.');
    } catch (e) {
      _s.oops(e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void _keep() => _s.edit((p) => p.pitch = {for (final k in keys) k: fields[k]!.text}, undoable: false);

  Future<void> draft() async {
    setState(() => drafting = true);
    try {
      final p = _s.project!;
      var root = p.version!; // the original photo this idea grew from
      for (Version? up = root; up != null; up = p.versions.where((v) => v.id == up!.parent).firstOrNull) {
        root = up;
      }
      final pitch = await Api.i.post('/api/pitch', {
        'lang': _s.lang,
        'history': [for (final m in p.messages.sublist(math.max(0, p.messages.length - 20))) {'role': m.role, 'text': m.text.substring(0, math.min(4000, m.text.length))}],
        'before': root.id == p.current ? null : await forClaude(await loadImage(Api.i.fileUrl(root.file))),
        'after': await forClaude(await _picture()),
      }) as Map<String, dynamic>;
      for (final k in keys) {
        fields[k]!.text = (pitch[k] as String?) ?? '';
      }
      _keep();
    } catch (e) {
      _s.oops(e);
    } finally {
      if (mounted) setState(() => drafting = false);
    }
  }

  String get pitchText => [for (final k in keys) if (fields[k]!.text.trim().isNotEmpty) k == 'title' ? fields[k]!.text.trim() : '${_s.t(k)}: ${fields[k]!.text.trim()}'].join('\n\n');

  Future<void> email() async {
    setState(() => mailing = true);
    try {
      final e = await Api.i.post('/api/email', {'lang': _s.lang, 'pitches': [{for (final k in keys) k: fields[k]!.text}]}) as Map<String, dynamic>;
      final text = '${e['subject']}\n\n${e['body']}';
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(e['subject'] as String),
          content: SingleChildScrollView(child: SelectableText(e['body'] as String)),
          actions: [
            TextButton(onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              _s.say(_s.t('copied'));
            }, child: Text(_s.t('copy'))),
            FilledButton(onPressed: () => _sharePicture(text: text), child: Text(_s.t('shareText'))),
          ],
        ),
      );
    } catch (e) {
      _s.oops(e);
    } finally {
      if (mounted) setState(() => mailing = false);
    }
  }

  late Future<dui.Image> preview = _compose();
  Future<dui.Image> _compose() async => compose(await currentBase(), _s.project!.scene, marks: withMarks ? 'annotations' : 'none');

  bool get _written => fields.values.any((f) => f.text.trim().isNotEmpty);
  String _l(String en, String ar) => _s.lang == 'ar' ? ar : en;
  TextDirection get _dir => _s.lang == 'ar' ? TextDirection.rtl : TextDirection.ltr; // the layout stays left to right; an Arabic sentence with an English word in it can't

  Widget _format(Format f, IconData icon, String label, String hint) {
    final on = format == f;
    return Expanded(
      child: Semantics(
        selected: on,
        button: true,
        child: Material(
          color: on ? copperTint : paperRaised,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: on ? copper : paperLine, width: on ? 1.6 : 1)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => format = f),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 12),
              child: Column(children: [
                Icon(icon, size: 22, color: on ? copper : graphiteSoft),
                SizedBox(height: 6),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ui(14.5, weight: 600, color: graphite)),
                Text(hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: ui(11.5, color: graphiteSoft)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _picturePart() {
    final image = Container(
      decoration: BoxDecoration(color: paperDeep, borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: FutureBuilder<dui.Image>(
        future: preview,
        builder: (c, s) => s.hasData ? RawImage(image: s.data, fit: BoxFit.contain) : s.hasError ? Icon(Icons.image_not_supported_outlined, color: graphiteSoft) : CircularProgressIndicator(strokeWidth: 2),
      ),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      widget.wide ? Expanded(child: image) : SizedBox(height: 210, child: image),
      SizedBox(height: 14),
      Row(children: [
        _format(Format.png, Icons.image_outlined, 'PNG', _l('Best quality', 'أعلى جودة')),
        SizedBox(width: 8),
        _format(Format.jpg, Icons.photo_outlined, 'JPG', _l('Smaller', 'أصغر')),
        SizedBox(width: 8),
        _format(Format.pdf, Icons.picture_as_pdf_outlined, 'PDF', _l('Print', 'طباعة')),
        SizedBox(width: 8),
        _format(Format.slides, Icons.slideshow_outlined, _l('Slides', 'شرائح'), _l('Every step', 'كل الخطوات')),
      ]),
      SizedBox(height: 4),
      SwitchListTile(
        contentPadding: EdgeInsets.symmetric(horizontal: 4),
        title: Text(_l('Include my marks and sizes', 'مع علاماتي والقياسات'), style: ui(15.5, color: graphite)),
        value: withMarks && format != Format.slides,
        onChanged: format == Format.slides
            ? null // the deck shows every step as it was
            : (v) => setState(() {
                  withMarks = v;
                  preview = _compose();
                }),
      ),
      SizedBox(height: 4),
      SizedBox(
        height: 52,
        child: FilledButton.icon(
          onPressed: saving ? null : save,
          icon: saving ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(Icons.download_rounded),
          label: Text(saving ? _l('Preparing…', 'يجهّز…') : _l('Export ${format == Format.slides ? 'slides' : format.name.toUpperCase()}', 'صدّر ${format == Format.slides ? 'الشرائح' : format.name.toUpperCase()}'), textDirection: _dir, style: ui(16, weight: 600, color: Colors.white)),
        ),
      ),
      if (lastExploded != null)
        TextButton.icon(
          onPressed: () => give((lastExploded!, 'assembly-exploded.png', 'image/png')).then((_) {}, onError: (Object e) => _s.oops(e)),
          icon: Icon(Icons.open_in_full_rounded, size: 18),
          label: Text(_s.t('shareExploded')),
        ),
    ]);
  }

  Widget _proposalPart() {
    final t = _s.t;
    final hints = {
      'title': _l('What is the idea?', 'شنو الفكرة؟'),
      'hazard': _l('What is wrong or unsafe today?', 'شنو الغلط أو الخطر الحين؟'),
      'consequence': _l('What happens if nothing changes?', 'شنو يصير لو تركناها؟'),
      'solution': _l('What do you want to change?', 'شنو تبي تغيّر؟'),
    };
    Widget action(IconData i, String label, bool busy, VoidCallback on) => Expanded(
          child: SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: graphite, side: BorderSide(color: paperLine), backgroundColor: paperRaised, padding: EdgeInsets.symmetric(horizontal: 10)),
              onPressed: busy || !_written ? null : on, // nothing written, nothing to send
              icon: busy ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(i, size: 19),
              label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(_l('Proposal for your manager', 'مقترح للمسؤول'), style: display(19, color: graphite)),
      SizedBox(height: 2),
      Text(_l('Write it yourself, or let Claude draft it from this chat.', 'اكتبه بنفسك، أو خل Claude يكتبه من المحادثة.'), textDirection: _dir, textAlign: TextAlign.left, style: ui(14, color: graphiteSoft)),
      SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: copperTint, foregroundColor: copper, elevation: 0),
          onPressed: drafting ? null : draft,
          icon: drafting ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(Icons.auto_awesome_rounded, size: 18),
          label: Text(drafting ? t('drafting') : t('draft'), textDirection: _dir),
        ),
      ),
      for (final k in keys) ...[
        SizedBox(height: 14),
        Text(t(k), style: ui(13.5, weight: 600, color: graphiteSoft)),
        SizedBox(height: 6),
        TextField(
          controller: fields[k],
          minLines: k == 'title' ? 1 : 2,
          maxLines: 5,
          onChanged: (_) => setState(_keep),
          style: ui(16, color: graphite),
          decoration: InputDecoration(
            hintText: hints[k],
            hintStyle: ui(15.5, color: graphiteSoft.withValues(alpha: 0.75)),
            filled: true,
            fillColor: paperDeep,
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: copper, width: 1.6)),
          ),
        ),
      ],
      SizedBox(height: 18),
      Row(children: [
        action(Icons.ios_share_rounded, _l('Share', 'مشاركة'), sharing, () async {
          setState(() => sharing = true);
          await _sharePicture(text: pitchText).catchError((Object e) => _s.oops(e));
          if (mounted) setState(() => sharing = false);
        }),
        SizedBox(width: 10),
        action(Icons.mail_outline_rounded, _l('Write email', 'اكتب إيميل'), mailing, email),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.wide) {
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: Padding(padding: EdgeInsets.fromLTRB(28, 6, 24, 24), child: _picturePart())),
        VerticalDivider(width: 1, color: paperLine),
        Expanded(child: SingleChildScrollView(padding: EdgeInsets.fromLTRB(24, 6, 28, 24), child: _proposalPart())),
      ]);
    }
    return ListView(padding: EdgeInsets.fromLTRB(20, 4, 20, 28 + MediaQuery.viewInsetsOf(context).bottom), children: [
      _picturePart(),
      Padding(padding: EdgeInsets.symmetric(vertical: 22), child: Divider(height: 1, color: paperLine)),
      _proposalPart(),
    ]);
  }
}
