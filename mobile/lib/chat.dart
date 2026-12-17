// The home screen: one conversation, like ChatGPT. His photos and every picture Ammarc makes live inside it;
// tapping a picture opens the editor to mark it. Ideas are the conversations in the side menu.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'clip.dart';
import 'brand.dart';
import 'editor.dart';
import 'mic.dart';
import 'models.dart';
import 'projects.dart';
import 'raster.dart' hide ink;
import 'settings.dart';
import 'sheets.dart';
import 'state.dart';
import 'turn.dart';
import 'workshop/gallery.dart';
import 'workshop/workshop_view.dart';

// The brand's four inks (brand.dart): graphite text on warm paper, copper only where he acts.
Color get ink => graphite;
Color get muted => graphiteSoft;
Color get line => paperLine;
Color get bubble => paperDeep;
const accent = copper;

AppState get _s => AppState.i;
final navKey = GlobalKey<NavigatorState>();

// Each message reads in its own direction: an English reply stays left-to-right inside the Arabic app.
TextDirection dirOf(String t) => RegExp(r'[؀-ۿ]').hasMatch(t) ? TextDirection.rtl : TextDirection.ltr;

Future<void> pickPhoto(ImageSource src) async {
  final x = await ImagePicker().pickImage(source: src);
  if (x == null) return;
  try {
    await newBase(await normalizePhoto(await x.readAsBytes()), 'photo');
  } catch (e) {
    _s.oops(e);
  }
}

/// One door to the Workshop from anywhere in the chat. With a picture open, what he builds goes onto it
/// (in the picture editor); without one, the assembly itself becomes the picture he talks about.
Future<void> openWorkshop(BuildContext context) async {
  final onPhoto = _s.project?.current != null;
  final r = await Navigator.of(context).push<WorkshopResult>(MaterialPageRoute(
    builder: (_) => WorkshopView(arabic: _s.lang == 'ar', forPhoto: onPhoto, recognise: onPhoto ? recogniseParts : null),
  ));
  if (r == null) return;
  try {
    if (onPhoto) {
      await addWorkshop(r.png, r.prompt, r.sizeCm);
      if (context.mounted) openEditor(context);
    } else {
      // His drawing becomes the picture, and the AI is asked for the real thing straight away. The exact parts
      // and joins go with it, so nothing is invented; the server already treats a drawn assembly as exact.
      await newBase(r.png, 'workshop');
      final ar = _s.lang == 'ar';
      await runTurn(
        ar
            ? 'حوّل رسمة الورشة هذي لصورة حقيقية: نفس التركيبة بالضبط، مركّبة في مصنع ألمنيوم شغّال، بمواد وتشطيب حقيقي. لا تغيّر أي قطعة أو مقاس أو وصلة. ${r.prompt}'
            : 'Photoreal: turn this Workshop drawing into a real photo of exactly this assembly, installed in a working aluminium plant, real materials and finish. Keep every piece, size and join exactly as drawn. ${r.prompt}',
        shown: ar ? 'خلها حقيقية' : 'Make it real',
      );
    }
  } catch (e) {
    _s.oops(e);
  }
}

void openEditor(BuildContext context, {String? version}) {
  if (version != null && _s.project?.current != version && _s.busy == null) {
    _s.edit((p) {
      p.current = version;
      p.scene.pxPerCm = null;
    });
  }
  // Through the app's navigator: the screen that asked may already be gone (the welcome screen disappears
  // the moment a picture exists).
  navKey.currentState?.push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => Editor()));
}

class ChatHome extends StatefulWidget {
  const ChatHome({super.key});
  @override
  State<ChatHome> createState() => _ChatHomeState();
}

class _ChatHomeState extends State<ChatHome> {
  final input = TextEditingController();

  @override
  void initState() {
    super.initState();
    _s.addListener(_toast);
    input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _s.removeListener(_toast);
    super.dispose();
  }

  void _toast() {
    final msg = _s.toast;
    if (msg == null) return;
    _s.toast = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
    });
  }

  void send([String? text]) {
    final v = (text ?? input.text).trim();
    if (v.isEmpty || _s.busy != null) return;
    input.clear();
    FocusScope.of(context).unfocus();
    runTurn(v);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _s,
      builder: (context, _) {
        final t = _s.t;
        final p = _s.project;
        final msgs = p?.messages ?? <Message>[];
        // "Tap where": the answer is a mark on the picture, so take him straight there.
        if (_s.awaiting != null && _s.hint != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _s.awaiting != null && ModalRoute.of(context)?.isCurrent == true) openEditor(context);
          });
        }
        return Scaffold(
          backgroundColor: warmPaper,
          drawer: _Ideas(),
          appBar: AppBar(
            backgroundColor: warmPaper,
            surfaceTintColor: warmPaper,
            scrolledUnderElevation: 0,
            leading: Builder(builder: (c) => IconButton(tooltip: t('ideas'), icon: Icon(Icons.menu_rounded, color: ink), onPressed: () => Scaffold.of(c).openDrawer())),
            centerTitle: true,
            title: Text(p == null || msgs.isEmpty ? 'Ammarc' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(17, weight: 600)),
            actions: [
              IconButton(tooltip: t('workshop'), icon: Icon(Icons.view_in_ar_rounded, color: ink, size: 24), onPressed: _s.busy == null ? () => openWorkshop(context) : null),
              IconButton(tooltip: t('newIdea'), icon: Icon(Icons.edit_square, color: ink, size: 22), onPressed: _s.busy == null ? () => _s.open(_s.newProject()) : null),
            ],
          ),
          body: SafeArea(
            top: false,
            // On a computer screen the chat stays a readable column in the middle, like a phone held up, not stretched edge to edge.
            child: Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 760), child: Column(children: [
              Expanded(
                child: msgs.isEmpty && _s.busy == null
                    ? _Welcome(onSend: send)
                    : ListView(
                        reverse: true,
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
                        children: [
                          if (_s.busy != null) _Working(text: _s.busy!, preview: _s.preview),
                          for (var i = msgs.length - 1; i >= 0; i--) _Bubble(m: msgs[i], latestImage: msgs[i].version != null && msgs[i].version == p?.current, onSend: send),
                        ],
                      ),
              ),
              _OnPicture(),
              _Composer(input: input, onSend: send),
            ]))),
          ),
        );
      },
    );
  }
}

/// What a new idea opens on: a greeting and four ways to start.
/// The Workshop is the main thing, so it gets the full-width dark card above the photo choices.
class _WorkshopBanner extends StatelessWidget {
  const _WorkshopBanner({required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = _s.t;
    return Material(
      color: const Color(0xFF16191D), // the brand graphite in both themes: the main feature stays the dark card
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: darkMode ? BorderSide(color: paperLine, width: 1.5) : BorderSide.none),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: copper.withValues(alpha: 0.18),
        child: CustomPaint(
          painter: _GridPainter(),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(16, 18, 14, 18),
            child: Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: const Color(0xFFF4EEDF), borderRadius: BorderRadius.circular(14)),
                child: Icon(Icons.view_in_ar_rounded, color: copper, size: 30),
              ),
              SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(t('workshop').toUpperCase(), style: TextStyle(fontFamily: 'Space Grotesk', fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: 1.6, color: const Color(0xFFF4EEDF))),
                  SizedBox(height: 4),
                  Text(t('workshopCard'), style: TextStyle(fontSize: 13.5, height: 1.35, color: const Color(0xFFF4EEDF).withValues(alpha: 0.72))),
                ]),
              ),
              SizedBox(width: 8),
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: copper, shape: BoxShape.circle),
                child: Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 20),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Faint engineering-paper squares on the dark card, the Workshop's own floor.
class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0x12F4EEDF)..strokeWidth = 1;
    for (double x = 14; x < size.width; x += 14) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (double y = 14; y < size.height; y += 14) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => false;
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onSend});
  final void Function([String?]) onSend;
  @override
  Widget build(BuildContext context) {
    final t = _s.t;
    Widget card(IconData i, String label, VoidCallback on) => Expanded(
          child: Material(
            color: warmPaper,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: line)),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: on,
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(i, size: 22, color: ink),
                  SizedBox(height: 10),
                  // Every card keeps room for two lines, so a label that wraps on a narrow phone or with large text
                  // ("Choose a photo") no longer makes its card taller than its neighbour's.
                  Text('$label\n', maxLines: 2, overflow: TextOverflow.clip, style: TextStyle(fontSize: 14, height: 1.3, color: ink, fontWeight: FontWeight.w500)),
                ]),
              ),
            ),
          ),
        );
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              SizedBox(height: 40),
              _Mark(size: 44),
              SizedBox(height: 16),
              Text(t('hello${DateTime.now().weekday}'), textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -0.5, color: ink, height: 1.2)),
              SizedBox(height: 8),
              Text(t('helloSub'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: muted, height: 1.4)),
              SizedBox(height: 32),
              _WorkshopBanner(onTap: () => openWorkshop(context)),
              SizedBox(height: 10),
              Row(children: [
                card(Icons.photo_camera_outlined, t('camera'), () => pickPhoto(ImageSource.camera)),
                SizedBox(width: 10),
                card(Icons.photo_outlined, t('gallery'), () => pickPhoto(ImageSource.gallery)),
              ]),
              SizedBox(height: 10),
              Row(children: [
                card(Icons.crop_square_rounded, t('blankShort'), () async => newBase(await blankBoard('4:3'), 'blank')),
                SizedBox(width: 10),
                card(Icons.grid_view_rounded, t('elements'), () => showElements(context, onAdded: () => openEditor(context))),
              ]),

              SizedBox(height: 20),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark({this.size = 28});
  final double size;
  @override
  Widget build(BuildContext context) => SnapMark(size: size * 1.25);
}

/// One message. His: a grey bubble on the right. Ammarc's: plain text on the left, like ChatGPT.
class _Bubble extends StatelessWidget {
  const _Bubble({required this.m, required this.latestImage, required this.onSend});
  final Message m;
  final bool latestImage;
  final void Function([String?]) onSend;

  @override
  Widget build(BuildContext context) {
    final t = _s.t;
    final v = m.version == null ? null : _s.project?.versions.where((x) => x.id == m.version).firstOrNull;
    final mine = m.role == 'user';
    // Answers to Ammarc are copper (the brand's "you act here"), so they read as buttons, not text to retype.
    final pill = (IconData? i, String label, VoidCallback on, {bool answer = true}) => OutlinedButton.icon(
          onPressed: _s.busy == null ? on : null,
          icon: i == null ? SizedBox.shrink() : Icon(i, size: 16),
          label: Text(label),
          style: OutlinedButton.styleFrom(
            foregroundColor: ink,
            backgroundColor: answer ? copperTint : null,
            side: BorderSide(color: answer ? copper.withValues(alpha: 0.55) : line, width: answer ? 1.3 : 1),
            shape: StadiumBorder(),
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            visualDensity: VisualDensity.compact,
            textStyle: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
          ),
        );

    if (mine) {
      return Padding(
        padding: EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (v != null) _Picture(v: v, width: 230),
          if (m.text.isNotEmpty)
            Container(
              margin: EdgeInsets.only(top: v != null ? 6 : 0, left: 48),
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(color: bubble, borderRadius: BorderRadius.circular(22)),
              child: SelectableText(m.text, textDirection: dirOf(m.text), style: TextStyle(fontSize: 16, height: 1.4, color: ink)),
            ),
        ]),
      );
    }
    final views = {'viewSide': 'sendSide', 'viewCut': 'sendCut', 'viewExploded': 'sendExploded', 'view3d': 'send3d'};
    return Padding(
      padding: EdgeInsets.only(top: 18),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: EdgeInsets.only(top: 2), child: _Mark(size: 26)),
        SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (m.text.isNotEmpty) SelectableText(m.text, textDirection: dirOf(m.text), style: TextStyle(fontSize: 16, height: 1.5, color: ink)),
            if (m.peek != null) ...[
              // "This one?": his picture with the object Ammarc thinks he means outlined. Nothing is drawn until he answers.
              SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  constraints: BoxConstraints(maxHeight: 320),
                  color: bubble,
                  child: Image.network(Api.i.fileUrl(m.peek!), headers: Api.i.imageHeaders, fit: BoxFit.contain),
                ),
              ),
            ],
            if (v != null) ...[
              SizedBox(height: 10),
              _Picture(v: v),
              SizedBox(height: 6),
              SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
                _Action(Icons.draw_outlined, t('markIt'), () => openEditor(context, version: v.id)),
                if (v.parent != null) _Action(Icons.compare_rounded, t('compare'), () => _compare(context, v)),
                // Any earlier picture is one tap away: the next request edits it, not the broken one after it.
                if (_s.project?.current != v.id) _Action(Icons.restore_rounded, t('useThis'), () => _useThis(v)),
                _Action(Icons.ios_share_rounded, t('export'), () => _share(context, v)),
              ])),
            ],
            if (m.chips != null || m.fix != null || m.rule != null || (latestImage && v != null)) SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in m.chips ?? <Chip2>[]) pill(null, c.label, () => onSend(c.send)),
              if (m.fix != null) pill(Icons.build_outlined, t('fixIt'), () => onSend(m.fix)),
              if (m.rule != null) pill(Icons.bookmark_add_outlined, t('useRule'), () => saveRule(m.rule!)),
            ]),
            if (latestImage && v != null) ...[
              SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final e in views.entries) Padding(padding: EdgeInsetsDirectional.only(end: 8), child: pill(Icons.view_in_ar_outlined, t(e.key), () => onSend(t(e.value)), answer: false)),
                ]),
              ),
            ],
          ]),
        ),
      ]),
    );
  }

  void _useThis(Version v) {
    HapticFeedback.selectionClick();
    _s.edit((p) {
      p.current = v.id;
      p.scene.marks.removeWhere((m) => m.type != 'dimension' && m.type != 'text'); // marks were for the other picture
    });
    _s.say(_s.t('usingThis'));
  }

  void _compare(BuildContext context, Version v) {
    if (_s.project?.current != v.id) _s.edit((p) => p.current = v.id);
    showCompare(context);
  }

  void _share(BuildContext context, Version v) {
    if (_s.project?.current != v.id) _s.edit((p) => p.current = v.id);
    showShare(context);
  }
}

class _Action extends StatelessWidget {
  const _Action(this.icon, this.label, this.on);
  final IconData icon;
  final String label;
  final VoidCallback on;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsetsDirectional.only(end: 6),
        child: TextButton.icon(
          onPressed: on,
          icon: Icon(icon, size: 17),
          label: Text(label),
          style: TextButton.styleFrom(
            foregroundColor: ink,
            backgroundColor: paperDeep,
            shape: StadiumBorder(),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            textStyle: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      );
}

/// A picture in the conversation. Tap it to mark it.
class _Picture extends StatelessWidget {
  const _Picture({required this.v, this.width});
  final Version v;
  final double? width;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => openEditor(context, version: v.id),
        onLongPress: () => _pictureMenu(context, v), // hold it (or right-click on a computer): copy, share, save
        onSecondaryTap: () => _pictureMenu(context, v),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Container(
            width: width,
            constraints: BoxConstraints(maxHeight: 420),
            color: bubble,
            foregroundDecoration: BoxDecoration(border: Border.all(color: line), borderRadius: BorderRadius.circular(18)), // a white sketch still has an edge
            child: Image.network(Api.i.fileUrl(v.file), headers: Api.i.imageHeaders, fit: BoxFit.contain, gaplessPlayback: true,
                loadingBuilder: (c, child, prog) => prog == null ? child : SizedBox(height: 220, child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: muted)))),
          ),
        ),
      );
}

/// Copy or share any picture in the chat, his own photos and sketches as much as Ammarc's.
void _pictureMenu(BuildContext context, Version v) {
  final ar = _s.lang == 'ar';
  Future<Uint8List> get() => Api.i.bytes(Api.i.fileUrl(v.file));
  Future<void> share() async {
    final name = 'ammarc-${v.id.substring(0, 8)}.${v.file.split('.').last}';
    final mime = name.endsWith('.png') ? 'image/png' : name.endsWith('.webp') ? 'image/webp' : name.endsWith('.svg') ? 'image/svg+xml' : 'image/jpeg';
    await SharePlus.instance.share(ShareParams(files: [XFile.fromData(await get(), mimeType: mime, name: name)], fileNameOverrides: [name]));
  }

  showModalBottomSheet<void>(
    context: context,
    backgroundColor: warmPaper,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: Icon(Icons.copy_rounded, color: ink),
          title: Text(ar ? 'انسخ الصورة' : 'Copy picture', style: TextStyle(color: ink, fontWeight: FontWeight.w600)),
          onTap: () async {
            Navigator.pop(c);
            try {
              // The clipboard takes PNG only: a photo is redrawn as PNG first.
              final ok = !v.file.endsWith('.svg') && await copyImage(get().then((b) async => v.file.endsWith('.png') ? b : png(await decode(b))));
              ok ? _s.say(ar ? 'انسخت.' : 'Copied.') : await share();
            } catch (e) {
              _s.oops(e);
            }
          },
        ),
        ListTile(
          leading: Icon(Icons.ios_share_rounded, color: ink),
          title: Text(ar ? 'شارك أو احفظ' : 'Share or save', style: TextStyle(color: ink, fontWeight: FontWeight.w600)),
          onTap: () {
            Navigator.pop(c);
            share().catchError((Object e) => _s.oops(e));
          },
        ),
        ListTile(
          leading: Icon(Icons.draw_outlined, color: ink),
          title: Text(_s.t('markIt'), style: TextStyle(color: ink, fontWeight: FontWeight.w600)),
          onTap: () {
            Navigator.pop(c);
            openEditor(context, version: v.id);
          },
        ),
      ]),
    ),
  );
}

/// While a turn runs: what Ammarc is doing, and the picture as it streams in.
class _Working extends StatelessWidget {
  const _Working({required this.text, this.preview});
  final String text;
  final Uint8List? preview;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: 18),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: EdgeInsets.only(top: 2), child: _Mark(size: 26)),
          SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: muted)),
                SizedBox(width: 10),
                Text(text, style: TextStyle(fontSize: 15, color: muted)),
              ]),
              if (preview != null) ...[
                SizedBox(height: 10),
                ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.memory(preview!, gaplessPlayback: true)),
              ],
            ]),
          ),
        ]),
      );
}

/// What he marked on the picture, waiting for his sentence.
class _OnPicture extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final sc = _s.project?.scene;
    final n = sc == null ? 0 : sc.marks.length + sc.elements.length;
    if (n == 0 || _s.busy != null) return SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Material(
        color: bubble,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => openEditor(context),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Icon(Icons.draw_outlined, size: 18, color: ink),
              SizedBox(width: 8),
              Expanded(child: Text(_s.t('onPicture').replaceFirst('{n}', '$n'), style: TextStyle(fontSize: 14, color: ink))),
              Text(_s.t('edit'), style: TextStyle(fontSize: 14, color: muted, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// The message box: + for pictures, the text, the mic, and a round black send arrow.
class _Composer extends StatelessWidget {
  const _Composer({required this.input, required this.onSend});
  final TextEditingController input;
  final void Function([String?]) onSend;

  void _attach(BuildContext context) {
    final t = _s.t;
    final hasPicture = _s.project?.current != null;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: warmPaper,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (icon, label, run) in [
            (Icons.photo_camera_outlined, t('camera'), () => pickPhoto(ImageSource.camera)),
            (Icons.photo_outlined, t('gallery'), () => pickPhoto(ImageSource.gallery)),
            (Icons.grid_view_rounded, t('elements'), () => showElements(context, onAdded: () => openEditor(context))),
            (Icons.view_in_ar_rounded, t('workshop'), () => openWorkshop(context)),
            if (hasPicture) (Icons.draw_outlined, t('markIt'), () => openEditor(context)),
          ])
            ListTile(
              leading: Icon(icon, color: ink),
              title: Text(label, style: TextStyle(fontSize: 16, color: ink)),
              onTap: () {
                Navigator.pop(c);
                run();
              },
            ),
          SizedBox(height: 8),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = _s.t;
    final busy = _s.busy != null;
    final typing = input.text.trim().isNotEmpty;
    return Container(
      margin: EdgeInsets.fromLTRB(12, 0, 12, 10),
      padding: EdgeInsets.fromLTRB(4, 4, 6, 4),
      decoration: BoxDecoration(color: bubble, borderRadius: BorderRadius.circular(28)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        IconButton(tooltip: t('add'), onPressed: busy ? null : () => _attach(context), icon: Icon(Icons.add_rounded, color: ink, size: 26)),
        Expanded(
          child: TextField(
            controller: input,
            minLines: 1,
            maxLines: 6,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => onSend(),
            style: TextStyle(fontSize: 16, color: ink),
            decoration: InputDecoration(
              hintText: Mic.i.on ? t('listening') : t('message'),
              hintStyle: TextStyle(color: muted),
              border: InputBorder.none,
              contentPadding: EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
        if (!typing)
          IconButton(
            tooltip: t('say'),
            onPressed: busy && !Mic.i.on ? null : () => Mic.i.toggle((text) => onSend(text)),
            icon: Icon(Mic.i.on ? Icons.stop_circle_rounded : Icons.mic_none_rounded, color: Mic.i.on ? Color(0xFFE5262E) : ink, size: 26),
          ),
        if (typing)
          Padding(
            padding: EdgeInsets.all(4),
            child: IconButton.filled(
              tooltip: t('send'),
              onPressed: busy ? null : () => onSend(),
              style: IconButton.styleFrom(backgroundColor: copper, foregroundColor: Colors.white, disabledBackgroundColor: line, minimumSize: Size(38, 38)),
              icon: Icon(Icons.arrow_upward_rounded, size: 22),
            ),
          ),
      ]),
    );
  }
}

/// The side menu: his ideas, like chat history, and the language.
class _Ideas extends StatefulWidget {
  const _Ideas();
  @override
  State<_Ideas> createState() => _IdeasState();
}

class _IdeasState extends State<_Ideas> {
  @override
  void initState() {
    super.initState();
    _s.refreshProjects().catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final t = _s.t;
    return Drawer(
      backgroundColor: paperRaised,
      shape: RoundedRectangleBorder(),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: _s,
          builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(children: [_Mark(size: 30), SizedBox(width: 10), Text('Ammarc', style: display(22))]),
            ),
            ListTile(
              leading: Icon(Icons.edit_square, color: ink, size: 22),
              title: Text(t('newIdea'), style: TextStyle(fontWeight: FontWeight.w600, color: ink)),
              onTap: () {
                Navigator.pop(context);
                _s.open(_s.newProject());
              },
            ),
            ListTile(
              leading: Icon(Icons.view_in_ar_rounded, color: ink, size: 22),
              title: Text(t('workshop'), style: TextStyle(fontWeight: FontWeight.w600, color: ink)),
              onTap: () {
                Navigator.pop(context);
                openWorkshop(context);
              },
            ),
            ListTile(
              leading: Icon(Icons.folder_outlined, color: ink, size: 22),
              title: Text(_s.lang == 'ar' ? 'المشاريع' : 'Projects', style: TextStyle(fontWeight: FontWeight.w600, color: ink)),
              onTap: () {
                Navigator.pop(context);
                navKey.currentState?.push(MaterialPageRoute(builder: (_) => ProjectsPage()));
              },
            ),
            Padding(padding: EdgeInsets.fromLTRB(16, 16, 16, 6), child: Text(t('ideas').toUpperCase(), style: mono(11.5, color: muted).copyWith(letterSpacing: 1.4))),
            Expanded(
              child: ListView(children: [
                for (final p in _s.projects)
                  ListTile(
                    dense: true,
                    selected: p.id == _s.project?.id,
                    selectedTileColor: copperTint,
                    selectedColor: ink,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    // His latest picture, so he finds an idea by what it looks like, not by its name.
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: 40,
                        height: 40,
                        color: paperDeep,
                        child: p.thumb == null
                            ? Icon(Icons.chat_bubble_outline_rounded, size: 18, color: muted)
                            : Image.network(Api.i.fileUrl(p.thumb!), headers: Api.i.imageHeaders, fit: BoxFit.cover, cacheWidth: 120, errorBuilder: (c, e, s) => SizedBox()),
                      ),
                    ),
                    title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: ink)),
                    subtitle: p.folder == null ? null : Text(p.folder!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: muted)),
                    onLongPress: () => moveIdeaSheet(context, p), // hold: put it in a project
                    onTap: () {
                      Navigator.pop(context);
                      _s.openId(p.id).catchError((Object e) => _s.oops(e));
                    },
                  ),
              ]),
            ),
            ListTile(
              leading: Icon(Icons.settings_outlined, color: ink, size: 22),
              title: Text(_s.lang == 'ar' ? 'الإعدادات والنسخ الاحتياطي' : 'Settings & backup', style: TextStyle(fontWeight: FontWeight.w600, color: ink)),
              trailing: _s.cloudBackup ? null : Icon(Icons.cloud_off_rounded, size: 18, color: copper), // a nudge while nothing is copied
              onTap: () {
                Navigator.pop(context);
                navKey.currentState?.push(MaterialPageRoute(builder: (_) => SettingsPage()));
              },
            ),
            Divider(height: 1, color: line),
            ListTile(
              // Long-press the mark: the Workshop parts gallery (a check page while the Workshop is built).
              onLongPress: () {
                Navigator.pop(context);
                navKey.currentState?.push(MaterialPageRoute(builder: (_) => PartsGallery(arabic: _s.lang == 'ar')));
              },
              leading: _Mark(size: 30),
              title: Text('Ammar', style: TextStyle(fontWeight: FontWeight.w600, color: ink)),
              subtitle: _s.demo ? Text(t('demo'), style: TextStyle(color: muted)) : null,
              trailing: TextButton(onPressed: () => _s.setLang(_s.lang == 'en' ? 'ar' : 'en'), child: Text(t('language'), style: TextStyle(color: ink))),
            ),
          ]),
        ),
      ),
    );
  }
}
