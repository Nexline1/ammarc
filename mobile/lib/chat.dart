// The home screen: one conversation, like ChatGPT. His photos and every picture Ammarc makes live inside it;
// tapping a picture opens the editor to mark it. Ideas are the conversations in the side menu.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'brand.dart';
import 'editor.dart';
import 'mic.dart';
import 'models.dart';
import 'raster.dart' hide ink;
import 'sheets.dart';
import 'state.dart';
import 'turn.dart';
import 'workshop/gallery.dart';
import 'workshop/workshop_view.dart';

// The brand's four inks (brand.dart): graphite text on warm paper, copper only where he acts.
const ink = graphite;
const muted = graphiteSoft;
const line = paperLine;
const bubble = paperDeep;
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
    _s.say('$e');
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
      await newBase(r.png, 'workshop');
    }
  } catch (e) {
    _s.say('$e');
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
  navKey.currentState?.push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const Editor()));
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
        final msgs = p?.messages ?? const <Message>[];
        // "Tap where": the answer is a mark on the picture, so take him straight there.
        if (_s.awaiting != null && _s.hint != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _s.awaiting != null && ModalRoute.of(context)?.isCurrent == true) openEditor(context);
          });
        }
        return Scaffold(
          backgroundColor: warmPaper,
          drawer: const _Ideas(),
          appBar: AppBar(
            backgroundColor: warmPaper,
            surfaceTintColor: warmPaper,
            scrolledUnderElevation: 0,
            leading: Builder(builder: (c) => IconButton(tooltip: t('ideas'), icon: const Icon(Icons.menu_rounded, color: ink), onPressed: () => Scaffold.of(c).openDrawer())),
            centerTitle: true,
            title: Text(p == null || msgs.isEmpty ? 'Ammarc' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: ink)),
            actions: [
              IconButton(tooltip: t('workshop'), icon: const Icon(Icons.view_in_ar_rounded, color: ink, size: 24), onPressed: _s.busy == null ? () => openWorkshop(context) : null),
              IconButton(tooltip: t('newIdea'), icon: const Icon(Icons.edit_square, color: ink, size: 22), onPressed: _s.busy == null ? () => _s.open(_s.newProject()) : null),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(children: [
              Expanded(
                child: msgs.isEmpty && _s.busy == null
                    ? _Welcome(onSend: send)
                    : ListView(
                        reverse: true,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                        children: [
                          if (_s.busy != null) _Working(text: _s.busy!, preview: _s.preview),
                          for (var i = msgs.length - 1; i >= 0; i--) _Bubble(m: msgs[i], latestImage: msgs[i].version != null && msgs[i].version == p?.current, onSend: send),
                        ],
                      ),
              ),
              _OnPicture(),
              _Composer(input: input, onSend: send),
            ]),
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
      color: graphite,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: copper.withValues(alpha: 0.18),
        child: CustomPaint(
          painter: _GridPainter(),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 18, 14, 18),
            child: Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: warmPaper, borderRadius: BorderRadius.circular(14)),
                child: const Icon(Icons.view_in_ar_rounded, color: copper, size: 30),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(t('workshop').toUpperCase(), style: const TextStyle(fontFamily: 'Space Grotesk', fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: 1.6, color: warmPaper)),
                  const SizedBox(height: 4),
                  Text(t('workshopCard'), style: TextStyle(fontSize: 13.5, height: 1.35, color: warmPaper.withValues(alpha: 0.72))),
                ]),
              ),
              const SizedBox(width: 8),
              Container(
                width: 34,
                height: 34,
                decoration: const BoxDecoration(color: copper, shape: BoxShape.circle),
                child: const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 20),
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
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: line)),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: on,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(i, size: 22, color: ink),
                  const SizedBox(height: 10),
                  Text(label, style: const TextStyle(fontSize: 14, height: 1.3, color: ink, fontWeight: FontWeight.w500)),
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
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              const SizedBox(height: 40),
              const _Mark(size: 44),
              const SizedBox(height: 16),
              Text(t('hello${DateTime.now().weekday}'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w600, letterSpacing: -0.5, color: ink, height: 1.2)),
              const SizedBox(height: 8),
              Text(t('helloSub'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, color: muted, height: 1.4)),
              const SizedBox(height: 32),
              _WorkshopBanner(onTap: () => openWorkshop(context)),
              const SizedBox(height: 10),
              Row(children: [
                card(Icons.photo_camera_outlined, t('camera'), () => pickPhoto(ImageSource.camera)),
                const SizedBox(width: 10),
                card(Icons.photo_outlined, t('gallery'), () => pickPhoto(ImageSource.gallery)),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                card(Icons.crop_square_rounded, t('blankShort'), () async => newBase(await blankBoard('4:3'), 'blank')),
                const SizedBox(width: 10),
                card(Icons.grid_view_rounded, t('elements'), () => showElements(context, onAdded: () => openEditor(context))),
              ]),

              const SizedBox(height: 20),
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
    final pill = (IconData? i, String label, VoidCallback on) => OutlinedButton.icon(
          onPressed: _s.busy == null ? on : null,
          icon: i == null ? const SizedBox.shrink() : Icon(i, size: 16),
          label: Text(label),
          style: OutlinedButton.styleFrom(
            foregroundColor: ink,
            side: const BorderSide(color: line),
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            visualDensity: VisualDensity.compact,
            textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500),
          ),
        );

    if (mine) {
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (v != null) _Picture(v: v, width: 230),
          if (m.text.isNotEmpty)
            Container(
              margin: EdgeInsets.only(top: v != null ? 6 : 0, left: 48),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(color: bubble, borderRadius: BorderRadius.circular(22)),
              child: Text(m.text, textDirection: dirOf(m.text), style: const TextStyle(fontSize: 16, height: 1.4, color: ink)),
            ),
        ]),
      );
    }
    final views = {'viewSide': 'sendSide', 'viewCut': 'sendCut', 'viewExploded': 'sendExploded', 'view3d': 'send3d'};
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.only(top: 2), child: _Mark(size: 26)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (m.text.isNotEmpty) SelectableText(m.text, textDirection: dirOf(m.text), style: const TextStyle(fontSize: 16, height: 1.5, color: ink)),
            if (v != null) ...[
              const SizedBox(height: 10),
              _Picture(v: v),
              Row(children: [
                _Action(Icons.draw_outlined, t('markIt'), () => openEditor(context, version: v.id)),
                if (v.parent != null) _Action(Icons.compare_rounded, t('compare'), () => _compare(context, v)),
                _Action(Icons.ios_share_rounded, t('export'), () => _share(context, v)),
              ]),
            ],
            if (m.chips != null || m.fix != null || m.rule != null || (latestImage && v != null)) const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in m.chips ?? <Chip2>[]) pill(null, c.label, () => onSend(c.send)),
              if (m.fix != null) pill(Icons.build_outlined, t('fixIt'), () => onSend(m.fix)),
              if (m.rule != null) pill(Icons.bookmark_add_outlined, t('useRule'), () => saveRule(m.rule!)),
              if (latestImage && v != null)
                for (final e in views.entries) pill(null, t(e.key), () => onSend(t(e.value))),
            ]),
          ]),
        ),
      ]),
    );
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
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: on,
        icon: Icon(icon, size: 18),
        label: Text(label),
        style: TextButton.styleFrom(foregroundColor: muted, padding: const EdgeInsets.symmetric(horizontal: 8), textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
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
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Container(
            width: width,
            constraints: const BoxConstraints(maxHeight: 420),
            color: bubble,
            foregroundDecoration: BoxDecoration(border: Border.all(color: line), borderRadius: BorderRadius.circular(18)), // a white sketch still has an edge
            child: Image.network(Api.i.fileUrl(v.file), headers: Api.i.cookie, fit: BoxFit.contain, gaplessPlayback: true,
                loadingBuilder: (c, child, prog) => prog == null ? child : const SizedBox(height: 220, child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: muted)))),
          ),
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
        padding: const EdgeInsets.only(top: 18),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 2), child: _Mark(size: 26)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: muted)),
                const SizedBox(width: 10),
                Text(text, style: const TextStyle(fontSize: 15, color: muted)),
              ]),
              if (preview != null) ...[
                const SizedBox(height: 10),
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
    if (n == 0 || _s.busy != null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Material(
        color: bubble,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => openEditor(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              const Icon(Icons.draw_outlined, size: 18, color: ink),
              const SizedBox(width: 8),
              Expanded(child: Text(_s.t('onPicture').replaceFirst('{n}', '$n'), style: const TextStyle(fontSize: 14, color: ink))),
              Text(_s.t('edit'), style: const TextStyle(fontSize: 14, color: muted, fontWeight: FontWeight.w600)),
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
              title: Text(label, style: const TextStyle(fontSize: 16, color: ink)),
              onTap: () {
                Navigator.pop(c);
                run();
              },
            ),
          const SizedBox(height: 8),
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
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      padding: const EdgeInsets.fromLTRB(4, 4, 6, 4),
      decoration: BoxDecoration(color: bubble, borderRadius: BorderRadius.circular(28)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        IconButton(tooltip: t('add'), onPressed: busy ? null : () => _attach(context), icon: const Icon(Icons.add_rounded, color: ink, size: 26)),
        Expanded(
          child: TextField(
            controller: input,
            minLines: 1,
            maxLines: 6,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => onSend(),
            style: const TextStyle(fontSize: 16, color: ink),
            decoration: InputDecoration(
              hintText: Mic.i.on ? t('listening') : t('message'),
              hintStyle: const TextStyle(color: muted),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
            ),
          ),
        ),
        if (!typing)
          IconButton(
            tooltip: t('say'),
            onPressed: busy && !Mic.i.on ? null : () => Mic.i.toggle((text) => onSend(text)),
            icon: Icon(Mic.i.on ? Icons.stop_circle_rounded : Icons.mic_none_rounded, color: Mic.i.on ? const Color(0xFFE5262E) : ink, size: 26),
          ),
        if (typing)
          Padding(
            padding: const EdgeInsets.all(4),
            child: IconButton.filled(
              tooltip: t('send'),
              onPressed: busy ? null : () => onSend(),
              style: IconButton.styleFrom(backgroundColor: copper, foregroundColor: Colors.white, disabledBackgroundColor: line, minimumSize: const Size(38, 38)),
              icon: const Icon(Icons.arrow_upward_rounded, size: 22),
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
      backgroundColor: const Color(0xFFF9F9F9),
      shape: const RoundedRectangleBorder(),
      child: SafeArea(
        child: ListenableBuilder(
          listenable: _s,
          builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ListTile(
              leading: const Icon(Icons.edit_square, color: ink, size: 22),
              title: Text(t('newIdea'), style: const TextStyle(fontWeight: FontWeight.w600, color: ink)),
              onTap: () {
                Navigator.pop(context);
                _s.open(_s.newProject());
              },
            ),
            ListTile(
              leading: const Icon(Icons.view_in_ar_rounded, color: ink, size: 22),
              title: Text(t('workshop'), style: const TextStyle(fontWeight: FontWeight.w600, color: ink)),
              onTap: () {
                Navigator.pop(context);
                openWorkshop(context);
              },
            ),
            Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 6), child: Text(t('ideas'), style: const TextStyle(fontSize: 13, color: muted, fontWeight: FontWeight.w600))),
            Expanded(
              child: ListView(children: [
                for (final p in _s.projects)
                  ListTile(
                    dense: true,
                    selected: p.id == _s.project?.id,
                    selectedTileColor: const Color(0xFFECECEC),
                    selectedColor: ink,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, color: ink)),
                    onTap: () {
                      Navigator.pop(context);
                      _s.openId(p.id).catchError((Object e) => _s.say('$e'));
                    },
                  ),
              ]),
            ),
            const Divider(height: 1, color: line),
            ListTile(
              // Long-press the mark: the Workshop parts gallery (a check page while the Workshop is built).
              onLongPress: () {
                Navigator.pop(context);
                navKey.currentState?.push(MaterialPageRoute(builder: (_) => PartsGallery(arabic: _s.lang == 'ar')));
              },
              leading: const _Mark(size: 30),
              title: const Text('Ammar', style: TextStyle(fontWeight: FontWeight.w600, color: ink)),
              subtitle: _s.demo ? Text(t('demo'), style: const TextStyle(color: muted)) : null,
              trailing: TextButton(onPressed: () => _s.setLang(_s.lang == 'en' ? 'ar' : 'en'), child: Text(t('language'), style: const TextStyle(color: ink))),
            ),
          ]),
        ),
      ),
    );
  }
}
