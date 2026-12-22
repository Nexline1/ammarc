// The home screen: one conversation, like ChatGPT. His photos and every picture Ammarc makes live inside it;
// tapping a picture opens the editor to mark it. Ideas are the conversations in the side menu.
import 'dart:convert' show utf8;
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'package:share_plus/share_plus.dart';

import 'api.dart';
import 'clip.dart';
import 'brand.dart';
import 'editor.dart';
import 'export.dart';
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
    builder: (_) => WorkshopView(arabic: _s.lang == 'ar', forPhoto: onPhoto, recognise: onPhoto && _s.project?.version?.note != 'blank' ? recogniseParts : null),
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

/// An empty page in the shape of his screen, open and ready to draw on. One he already started is picked up again.
Future<void> startDrawing(BuildContext context) async {
  if (_s.busy != null) return;
  final tall = MediaQuery.sizeOf(context).height > MediaQuery.sizeOf(context).width;
  try {
    if (_s.project?.version?.note != 'blank') await newBase(await blankBoard(tall ? '3:4' : '4:3'), 'blank');
    // The start screen is gone by now (it hides while saving), so its context is too; openEditor doesn't need it.
    // ignore: use_build_context_synchronously
    openEditor(context);
  } catch (e) {
    _s.oops(e);
  }
}

class ChatHome extends StatefulWidget {
  const ChatHome({super.key});
  @override
  State<ChatHome> createState() => _ChatHomeState();
}

class _ChatHomeState extends State<ChatHome> with SingleTickerProviderStateMixin {
  final input = TextEditingController();
  // The side menu sits under the chat; the chat page slides right over it, following the finger.
  late final menu = AnimationController(vsync: this);
  double _menuW = 300;

  void openMenu() => _settle(1, 0);
  void closeMenu() => _settle(0, 0);

  /// Spring to open or shut, starting at the finger's speed (no seam between drag and animation).
  void _settle(double target, double velocity) {
    if (MediaQuery.of(context).disableAnimations) {
      menu.value = target;
      return;
    }
    // A spring stops "close enough" (e.g. 0.0004), and anything above 0 keeps the page locked under its dim
    // layer: the top bar stopped taking taps after any small sideways touch. Land exactly on the target.
    menu.animateWith(SpringSimulation(SpringDescription.withDampingRatio(mass: 1, stiffness: 260, ratio: 1), menu.value, target, velocity)).then((_) => menu.value = target);
  }

  void _dragEnd(DragEndDetails d) {
    final v = (d.primaryVelocity ?? 0) / _menuW;
    final projected = menu.value + v * 0.18; // where the flick was heading
    _settle(projected > 0.5 ? 1 : 0, v);
  }

  @override
  void initState() {
    super.initState();
    _s.addListener(_toast);
    input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _s.removeListener(_toast);
    menu.dispose();
    super.dispose();
  }

  void _toast() {
    final msg = _s.toast;
    if (msg == null) return;
    _s.toast = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) (ScaffoldMessenger.of(context)..clearSnackBars()).showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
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
        final w = MediaQuery.sizeOf(context).width;
        final docked = w >= 900; // a computer: the side menu stays open beside the chat
        final page = Scaffold(
          backgroundColor: warmPaper,
          appBar: AppBar(
            backgroundColor: warmPaper,
            surfaceTintColor: warmPaper,
            scrolledUnderElevation: 0,
            leading: docked ? null : IconButton(tooltip: t('ideas'), icon: Icon(Icons.menu_rounded, color: ink), onPressed: openMenu),
            automaticallyImplyLeading: false,
            centerTitle: true,
            title: Text(p == null || msgs.isEmpty ? 'Ammarc' : p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(17, weight: 600)),
            actions: [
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
                          for (var i = msgs.length - 1; i >= 0; i--) Bubble(m: msgs[i], latestImage: msgs[i].version != null && msgs[i].version == p?.current, onSend: send),
                        ],
                      ),
              ),
              _Composer(input: input, onSend: send),
            ]))),
          ),
        );
        if (docked) {
          return Material(
            color: paperDeep,
            child: Row(children: [
              SizedBox(width: 300, child: _Ideas(close: () {})),
              Expanded(child: ClipRRect(borderRadius: BorderRadius.horizontal(left: Radius.circular(20)), child: page)),
            ]),
          );
        }
        _menuW = math.min(w * 0.84, 360.0);
        return ListenableBuilder(
          listenable: menu,
          builder: (c, child) => PopScope(
            canPop: menu.value == 0, // Android back closes the menu first
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) closeMenu();
            },
            child: child!,
          ),
          child: GestureDetector(
            onHorizontalDragUpdate: (d) => menu.value += (d.primaryDelta ?? 0) / _menuW,
            onHorizontalDragEnd: _dragEnd,
            child: Material(
              color: paperDeep,
              child: Stack(children: [
                // The menu, drifting in a little behind the page (a slight parallax).
                AnimatedBuilder(
                  animation: menu,
                  builder: (c, child) => Positioned(left: -(1 - menu.value) * _menuW * 0.25, top: 0, bottom: 0, width: _menuW, child: child!),
                  child: _Ideas(close: closeMenu),
                ),
                AnimatedBuilder(
                  animation: menu,
                  child: page,
                  builder: (c, child) {
                    final v = menu.value;
                    // Same widget tree open or shut, so the chat keeps its scroll and typing.
                    return Transform.translate(
                      offset: Offset(v * _menuW, 0),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(30 * v),
                          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18 * v), blurRadius: 30, offset: Offset(-6, 0))],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(30 * v),
                          child: Stack(children: [
                            IgnorePointer(ignoring: v > 0.01, child: child),
                            // Tap the page that's still showing to close the menu.
                            if (v > 0.01) Positioned.fill(child: GestureDetector(onTap: closeMenu, child: ColoredBox(color: Colors.black.withValues(alpha: 0.12 * v)))),
                          ]),
                        ),
                      ),
                    );
                  },
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// What a new idea opens on: the mark, a greeting, and ways to start.
class _Welcome extends StatelessWidget {
  const _Welcome({required this.onSend});
  final void Function([String?]) onSend;

  /// A greeting for the time of day, in his language.
  static String greeting(bool ar) {
    final h = DateTime.now().hour;
    final (en, a) = h < 5
        ? ('A late-night idea?', 'فكرة آخر الليل؟')
        : h < 12
            ? ('Morning. What are we building?', 'صباح الخير. شنو بنبني اليوم؟')
            : h < 17
                ? ('What needs fixing this afternoon?', 'شنو يبيله تصليح العصر؟')
                : h < 22
                    ? ('An evening sketch?', 'نرسم شي الليلة؟')
                    : ('A late-night idea?', 'فكرة آخر الليل؟');
    return ar ? a : en;
  }

  @override
  Widget build(BuildContext context) {
    final t = _s.t;
    Widget pill(IconData i, String label, VoidCallback on) => Padding(
          padding: EdgeInsetsDirectional.only(end: 8),
          child: Material(
            color: paperRaised,
            shape: StadiumBorder(side: BorderSide(color: line)),
            child: InkWell(
              customBorder: StadiumBorder(),
              onTap: on,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(i, size: 19, color: ink), SizedBox(width: 8), Text(label, style: ui(14, weight: 500, color: ink))]),
              ),
            ),
          ),
        );
    return Column(children: [
      // The mark and one line, in the middle of the page and nothing else.
      Expanded(
        child: LayoutBuilder(builder: (_, box) => Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (box.maxHeight > 150) ...[_LiveMark(size: 52), SizedBox(height: 18)], // a phone on its side: just the line
              Text(greeting(_s.lang == 'ar'), textAlign: TextAlign.center, style: display(28, weight: 600, color: ink).copyWith(letterSpacing: -0.6, height: 1.2)),
            ]),
          ),
        )),
      ),
      // Ways to start, as one row of pills just above the message box.
      SizedBox(
        height: 46,
        child: ListView(scrollDirection: Axis.horizontal, padding: EdgeInsets.symmetric(horizontal: 14), children: [
          pill(Icons.draw_rounded, t('blankShort'), () => startDrawing(context)),
          pill(Icons.photo_camera_outlined, t('camera'), () => pickPhoto(ImageSource.camera)),
          pill(Icons.photo_outlined, t('gallery'), () => pickPhoto(ImageSource.gallery)),
        ]),
      ),
      SizedBox(height: 10),
    ]);
  }
}

/// The brand mark, alive: it turns into place when the page opens, then breathes slowly.
class _LiveMark extends StatefulWidget {
  const _LiveMark({this.size = 48});
  final double size;
  @override
  State<_LiveMark> createState() => _LiveMarkState();
}

class _LiveMarkState extends State<_LiveMark> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: Duration(milliseconds: 3200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      c.value = 1;
    } else if (!c.isAnimating) {
      c.forward(from: 0).then((_) {
        if (mounted) c.repeat(min: 0.6, max: 1, reverse: true, period: Duration(milliseconds: 2600));
      });
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        builder: (context, child) {
          final v = c.value;
          final spin = Curves.easeOutCubic.transform((v / 0.6).clamp(0, 1)); // first 60%: one turn into place
          final breathe = v <= 0.6 ? 0.0 : (v - 0.6) / 0.4; // then a gentle 0→1→0
          return Transform.rotate(
            angle: (1 - spin) * -math.pi,
            child: Transform.scale(scale: 0.7 + 0.3 * spin + 0.05 * breathe, child: Opacity(opacity: spin, child: child)),
          );
        },
        child: _Mark(size: widget.size),
      );
}

class _Mark extends StatelessWidget {
  const _Mark({this.size = 28});
  final double size;
  @override
  Widget build(BuildContext context) => SnapMark(size: size * 1.25);
}

/// One message. His: a grey bubble on the right. Ammarc's: plain text on the left, like ChatGPT.
@visibleForTesting
class Bubble extends StatelessWidget {
  const Bubble({super.key, required this.m, required this.latestImage, required this.onSend});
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
      final style = TextStyle(fontSize: 16, height: 1.4, color: ink);
      return _Hover((over) => Padding(
        padding: EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          if (v != null) _Picture(v: v, width: 230, onDelete: _delete),
          if (m.text.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: v != null ? 6 : 0, left: 48),
              child: GestureDetector(
                // On a phone the message itself is the button: tap or hold it for its menu.
                onTap: hasMouse ? null : () => _messageMenu(context),
                onLongPress: hasMouse ? null : () => _messageMenu(context),
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(color: bubble, borderRadius: BorderRadius.circular(22)),
                  child: hasMouse ? SelectableText(m.text, textDirection: dirOf(m.text), style: style) : Text(m.text, textDirection: dirOf(m.text), style: style),
                ),
              ),
            ),
          if (hasMouse)
            _tools(over, [
              if (m.text.isNotEmpty) _CopyButton(() => _copyText(m.text)),
              if (m.text.isNotEmpty) _tool(Icons.edit_outlined, _l('Edit', 'تعديل'), _s.busy == null ? () => _editMessage(context) : null),
              _tool(Icons.delete_outline_rounded, _l('Delete', 'حذف'), _s.busy == null ? _delete : null),
            ]),
        ]),
      ));
    }
    final views = {'viewSide': 'sendSide', 'viewCut': 'sendCut', 'viewExploded': 'sendExploded', 'view3d': 'send3d'};
    return _Hover((over) => Padding(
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
            // His answers can be copied and exported, never deleted.
            if (v != null || m.text.isNotEmpty)
              _tools(over, [
                _CopyButton(() => v != null ? _copyPicture(v) : _copyText(m.text)),
                Builder(builder: (at) => _tool(Icons.ios_share_rounded, _l('Export', 'تصدير'), () => _export(at, v))),
              ]),
          ]),
        ),
      ]),
    ));
  }

  /// The quiet row under a message: always there on a phone, on a computer only while the mouse is over the message.
  Widget _tools(bool over, List<Widget> children) => AnimatedOpacity(
        opacity: over || !hasMouse ? 1 : 0,
        duration: Duration(milliseconds: 120),
        child: Transform.translate(offset: Offset(m.role == 'user' ? 0 : -10, 0), child: Row(mainAxisSize: MainAxisSize.min, children: children)),
      );

  /// The formats that fit this answer: a picture as a picture, PDF or slides; words as PDF or a text file.
  Future<void> _export(BuildContext at, Version? v) async {
    final context = navKey.currentContext!;
    final pick = await _popMenu(context, at, [
      if (v != null) ...[
        _menuItem('png', Icons.image_outlined, 'PNG', hint: _l('Best quality', 'أعلى جودة')),
        _menuItem('jpg', Icons.photo_outlined, 'JPG', hint: _l('Smaller file', 'ملف أصغر')),
        _menuItem('pdf', Icons.picture_as_pdf_outlined, 'PDF', hint: _l('Print, email', 'طباعة وإيميل')),
        _menuItem('slides', Icons.slideshow_outlined, _l('Slides', 'شرائح'), hint: _l('Every step', 'كل الخطوات')),
        PopupMenuDivider(height: 9),
        _menuItem('more', Icons.tune_rounded, _l('With marks or proposal…', 'مع علاماتي أو مقترح…')),
      ] else ...[
        _menuItem('pdf', Icons.picture_as_pdf_outlined, 'PDF', hint: _l('Print, email', 'طباعة وإيميل')),
        _menuItem('txt', Icons.notes_rounded, _l('Text file', 'ملف نصي'), hint: 'TXT'),
      ],
    ]);
    final p = _s.project;
    if (pick == null || p == null) return;
    if (pick == 'more') return context.mounted ? _share(context, v!) : null;
    final rtl = v == null ? dirOf(m.text) == TextDirection.rtl : _s.lang == 'ar';
    try {
      _s.say(_l('Preparing…', 'يجهّز…'));
      final saved = await give(v != null
          ? await exportAs(Format.values.byName(pick), picture: await loadImage(Api.i.fileUrl(v.file)), project: p, rtl: rtl, pitch: p.pitch)
          : pick == 'pdf'
              ? (await textPdf(m.text, rtl: rtl), '${fileName(p)}.pdf', 'application/pdf')
              : (utf8.encode(m.text), '${fileName(p)}.txt', 'text/plain'));
      if (saved) _s.say(_l('Saved to Downloads.', 'انحفظ في التنزيلات.'));
    } catch (e) {
      _s.oops(e);
    }
  }

  void _delete() {
    if (_s.busy != null) return _s.say(_s.t('waitBusy'));
    HapticFeedback.selectionClick();
    _s.edit((p) => p.messages.removeWhere((x) => x.id == m.id), undoable: false);
  }

  /// Phone: his message lifts to the middle over a blurred chat, with what he can do to it underneath.
  void _messageMenu(BuildContext context) {
    HapticFeedback.mediumImpact();
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: _l('Close', 'إغلاق'),
      barrierColor: Colors.black.withValues(alpha: 0.25),
      transitionDuration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 200),
      transitionBuilder: (c, a, _, child) {
        final e = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 14 * e.value, sigmaY: 14 * e.value),
          child: FadeTransition(opacity: e, child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(e), child: child)),
        );
      },
      pageBuilder: (c, _, __) {
        Widget row(Widget icon, String label, VoidCallback on, {Color? color}) => InkWell(
              onTap: () {
                Navigator.pop(c);
                on();
              },
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                child: Row(children: [icon, SizedBox(width: 18), Expanded(child: Text(label, style: ui(17, color: color ?? ink)))]),
              ),
            );
        const red = Color(0xFFC0392B);
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Flexible(
                child: Material(
                  color: bubble,
                  borderRadius: BorderRadius.circular(26),
                  clipBehavior: Clip.antiAlias,
                  child: SingleChildScrollView(
                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 15),
                    child: Text(m.text, textDirection: dirOf(m.text), style: TextStyle(fontSize: 17, height: 1.45, color: ink)),
                  ),
                ),
              ),
              SizedBox(height: 10),
              SizedBox(
                width: 260,
                child: Material(
                  color: paperRaised,
                  elevation: 8,
                  shadowColor: Colors.black38,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26), side: BorderSide(color: line)),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      row(_CopyIcon(size: 22, color: ink), _l('Copy', 'نسخ'), () async {
                        if (await _copyText(m.text)) _s.say(_l('Copied.', 'انسخت.'));
                      }),
                      if (_s.busy == null) row(Icon(Icons.edit_outlined, size: 22, color: ink), _l('Edit', 'تعديل'), () => _editMessage(context)),
                      row(Icon(Icons.text_fields_rounded, size: 22, color: ink), _l('Select text', 'تحديد النص'), () => _selectText(context)),
                      if (_s.busy == null) row(Icon(Icons.delete_outline_rounded, size: 22, color: red), _l('Delete', 'حذف'), _delete, color: red),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }

  void _selectText(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        backgroundColor: warmPaper,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(22, 4, 22, 28),
              child: SizedBox(width: double.infinity, child: SelectableText(m.text, autofocus: true, textDirection: dirOf(m.text), style: TextStyle(fontSize: 18, height: 1.5, color: ink))),
            ),
          ),
        ),
      );

  Future<void> _editMessage(BuildContext context) async {
    final ar = _s.lang == 'ar';
    final c = TextEditingController(text: m.text);
    final last = _s.project?.messages.lastOrNull?.id == m.id;
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: warmPaper,
        title: Text(ar ? 'عدّل رسالتك' : 'Edit your message', style: display(20)),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: c, autofocus: true, minLines: 2, maxLines: 8, textDirection: dirOf(m.text), style: ui(16.5, color: ink)),
            if (!last) ...[
              SizedBox(height: 10),
              Text(ar ? 'كل اللي بعدها بينشال من المحادثة، حتى الصور.' : 'Everything after it leaves the chat, pictures too.', style: ui(13, color: muted)),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ar ? 'إلغاء' : 'Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(ar ? 'أرسل من جديد' : 'Send again')),
        ],
      ),
    );
    if (text == null || text.isEmpty || _s.busy != null) return;
    _s.edit((p) => p.rewindTo(m.id), undoable: false);
    onSend(text);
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

String _l(String en, String ar) => _s.lang == 'ar' ? ar : en;

class _Hover extends StatefulWidget {
  const _Hover(this.builder);
  final Widget Function(bool over) builder;
  @override
  State<_Hover> createState() => _HoverState();
}

class _HoverState extends State<_Hover> {
  bool over = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => over = true),
        onExit: (_) => setState(() => over = false),
        child: widget.builder(over),
      );
}

PopupMenuItem<String> _menuItem(String v, IconData i, String label, {String? hint, Color? color}) => PopupMenuItem(
      value: v,
      height: 44,
      child: Row(children: [
        Icon(i, size: 19, color: color ?? muted),
        SizedBox(width: 14),
        Flexible(child: Text(label, style: ui(15.5, color: color ?? ink))),
        if (hint != null) ...[SizedBox(width: 18), Text(hint, style: ui(12.5, color: muted))],
      ]),
    );

/// A small menu under the end of [anchor] (the dots on a row, a button under a message).
Future<String?> _popMenu(BuildContext context, BuildContext anchor, List<PopupMenuEntry<String>> items) {
  final box = anchor.findRenderObject()! as RenderBox, screen = Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
  final at = box.localToGlobal(Offset.zero, ancestor: screen) & box.size;
  return showMenu<String>(
    context: context,
    color: paperRaised,
    elevation: 8,
    constraints: BoxConstraints(minWidth: 210, maxWidth: 320),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: line)),
    position: RelativeRect.fromLTRB(at.right - 40, at.bottom - 6, screen.size.width - at.right, 0),
    items: items,
  );
}

Widget _tool(IconData icon, String tip, VoidCallback? on) => _toolButton(Icon(icon, size: 19, color: muted.withValues(alpha: on == null ? 0.4 : 1)), tip, on);
Widget _toolButton(Widget icon, String tip, VoidCallback? on) => IconButton(
      tooltip: tip,
      onPressed: on,
      icon: icon,
      constraints: BoxConstraints(minWidth: 40, minHeight: 40),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
    );

Future<bool> _copyText(String text) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  } catch (_) {
    _s.say(_l("Couldn't copy here. Select the text instead.", 'ما قدرت أنسخ هني. حدّد النص بدالها.'));
    return false;
  }
}

/// Copy, with a tick for a moment once it really copied.
class _CopyButton extends StatefulWidget {
  const _CopyButton(this.copy);
  final Future<bool> Function() copy;
  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool done = false;
  @override
  Widget build(BuildContext context) => _toolButton(done ? Icon(Icons.check_rounded, size: 19, color: muted) : _CopyIcon(size: 19, color: muted), _l('Copy', 'نسخ'), () async {
        if (!await widget.copy() || !mounted) return;
        setState(() => done = true);
        await Future<void>.delayed(Duration(milliseconds: 1500));
        if (mounted) setState(() => done = false);
      });
}

/// Two overlapping rounded squares.
class _CopyIcon extends StatelessWidget {
  const _CopyIcon({required this.size, required this.color});
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _CopyPainter(color));
}

class _CopyPainter extends CustomPainter {
  _CopyPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9;
    final back = RRect.fromLTRBR(3, 3, 15.5, 15.5, Radius.circular(2.5)), front = RRect.fromLTRBR(8.5, 8.5, 21, 21, Radius.circular(2.5));
    canvas.drawRRect(back, pen);
    canvas.drawRRect(front, pen);
  }

  @override
  bool shouldRepaint(_CopyPainter old) => old.color != color;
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
  const _Picture({required this.v, this.width, this.onDelete});
  final Version v;
  final VoidCallback? onDelete; // only on photos he sent
  final double? width;
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => openEditor(context, version: v.id),
        onLongPress: () => _pictureMenu(context, v, onDelete: onDelete), // hold it (or right-click on a computer): copy, share, save
        onSecondaryTap: () => _pictureMenu(context, v, onDelete: onDelete),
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

Future<Uint8List> _pictureBytes(Version v) => Api.i.bytes(Api.i.fileUrl(v.file));

Future<void> _sharePicture(Version v) async {
  final name = 'ammarc-${v.id.substring(0, 8)}.${v.file.split('.').last}';
  final mime = name.endsWith('.png') ? 'image/png' : name.endsWith('.webp') ? 'image/webp' : name.endsWith('.svg') ? 'image/svg+xml' : 'image/jpeg';
  await SharePlus.instance.share(ShareParams(files: [XFile.fromData(await _pictureBytes(v), mimeType: mime, name: name)], fileNameOverrides: [name]));
}

/// True once it is on the clipboard; where pictures can't be copied, the share sheet opens instead.
Future<bool> _copyPicture(Version v) async {
  try {
    // The clipboard takes PNG only: a photo is redrawn as PNG first.
    if (!v.file.endsWith('.svg') && await copyImage(_pictureBytes(v).then((b) async => v.file.endsWith('.png') ? b : png(await decode(b))))) return true;
    await _sharePicture(v);
  } catch (e) {
    _s.oops(e);
  }
  return false;
}

/// Copy or share any picture in the chat, his own photos and sketches as much as Ammarc's.
void _pictureMenu(BuildContext context, Version v, {VoidCallback? onDelete}) {
  final ar = _s.lang == 'ar';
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
            if (await _copyPicture(v)) _s.say(ar ? 'انسخت.' : 'Copied.');
          },
        ),
        ListTile(
          leading: Icon(Icons.ios_share_rounded, color: ink),
          title: Text(ar ? 'شارك أو احفظ' : 'Share or save', style: TextStyle(color: ink, fontWeight: FontWeight.w600)),
          onTap: () {
            Navigator.pop(c);
            _sharePicture(v).catchError((Object e) => _s.oops(e));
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
        if (onDelete != null)
          ListTile(
            leading: Icon(Icons.delete_outline_rounded, color: Color(0xFFC0392B)),
            title: Text(ar ? 'احذف' : 'Delete', style: TextStyle(color: Color(0xFFC0392B), fontWeight: FontWeight.w600)),
            onTap: () {
              Navigator.pop(c);
              onDelete();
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
    final n = sc == null ? 0 : sc.marks.where((m) => !m.uid.startsWith('auto')).length + sc.elements.length; // not the size labels Ammarc drew
    if (n == 0 || _s.busy != null) return SizedBox.shrink();
    // Sits inside the message box, like an attachment waiting to go with the words.
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: EdgeInsets.only(top: 10, bottom: 2),
        child: Material(
          color: bubble,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => openEditor(context),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.draw_outlined, size: 16, color: copper),
                SizedBox(width: 7),
                Text(sc!.marks.any((m) => m.type == 'sketch') ? _s.t('drawnOn') : _s.t('onPicture').replaceFirst('{n}', '$n'), style: ui(13.5, color: ink)),
                SizedBox(width: 10),
                Text(_s.t('edit'), style: ui(13.5, weight: 600, color: muted)),
              ]),
            ),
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
    // Filled, borderless rounds, as in Claude: quieter than outlines, and the bright one is the action.
    Widget circle(IconData i, String tip, VoidCallback? on, {Color? fill, Color? fg}) => Tooltip(
          message: tip,
          child: Material(
            color: fill ?? paperDeep,
            shape: CircleBorder(),
            child: InkWell(customBorder: CircleBorder(), onTap: on, child: SizedBox(width: 44, height: 44, child: Icon(i, size: 22, color: on == null ? muted : (fg ?? ink)))),
          ),
        );
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final mic = circle(Mic.i.on ? Icons.stop_rounded : Icons.mic_none_rounded, t('say'), busy && !Mic.i.on ? null : () => Mic.i.toggle((text) => onSend(text)),
        // Nothing typed: the mic is the bright button on the end. Typing: it steps back and send takes its place.
        fill: Mic.i.on ? Color(0xFFE5262E) : (typing || busy ? null : ink),
        fg: Mic.i.on ? Colors.white : (typing || busy ? null : warmPaper));
    // One rounded card: what goes with the words (his marks) on top, the words, the tools underneath.
    return Container(
      margin: EdgeInsets.fromLTRB(10, 0, 10, keyboard ? 6 : 10), // the keyboard open: it sits right on top of it
      padding: EdgeInsets.fromLTRB(16, 4, 10, 10),
      decoration: BoxDecoration(
        color: paperRaised,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: line),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _OnPicture(),
        // While he talks, the words area becomes a live wave that moves with his voice.
        if (Mic.i.on)
          SizedBox(
            height: 46,
            child: Row(children: [
              Expanded(child: RepaintBoundary(child: ValueListenableBuilder<List<double>>(valueListenable: Mic.i.levels, builder: (c, l, _) => CustomPaint(painter: _WavePainter(l, copper), size: Size.infinite)))),
              SizedBox(width: 10),
              Text(t('listening'), style: ui(13, color: muted)),
            ]),
          )
        else
        TextField(
          controller: input,
          minLines: 1,
          maxLines: 6,
          textInputAction: TextInputAction.send,
          onSubmitted: (_) => onSend(),
          style: ui(17.5, color: ink),
          decoration: InputDecoration(
            hintTextDirection: _s.lang == 'ar' ? TextDirection.rtl : TextDirection.ltr, hintText: Mic.i.on ? t('listening') : t('message'),
            hintStyle: ui(17.5, color: muted),
            border: InputBorder.none,
            isDense: true,
            contentPadding: EdgeInsets.fromLTRB(0, 14, 0, 16),
          ),
        ),
        Row(children: [
          circle(Icons.add_rounded, t('add'), busy ? null : () => _attach(context)),
          SizedBox(width: 8),
          // Straight to the Workshop, the way Claude puts the model next to the plus.
          Material(
            color: paperDeep,
            shape: StadiumBorder(),
            child: InkWell(
              customBorder: StadiumBorder(),
              onTap: busy ? null : () => openWorkshop(context),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.view_in_ar_rounded, size: 18, color: copper), SizedBox(width: 7), Text(t('workshop'), style: ui(14.5, weight: 600, color: ink))]),
              ),
            ),
          ),
          Spacer(),
          mic,
          if (typing || busy) ...[
            SizedBox(width: 8),
            circle(Icons.arrow_upward_rounded, t('send'), busy || !typing ? null : () => onSend(), fill: typing && !busy ? copper : null, fg: Colors.white),
          ],
        ]),
      ]),
    );
  }
}

/// The side menu: his ideas, like chat history, and the language.
class _Ideas extends StatefulWidget {
  const _Ideas({required this.close});
  final VoidCallback close;
  @override
  State<_Ideas> createState() => _IdeasState();
}

class _IdeasState extends State<_Ideas> {
  @override
  void initState() {
    super.initState();
    _s.refreshProjects().catchError((_) {});
  }

  /// The open idea can't go while it is still making a picture.
  bool _mayDelete(String id) {
    if (_s.project?.id != id || _s.busy == null) return true;
    _s.say(_s.t('waitBusy'));
    return false;
  }

  String? _over, _menuOf; // the idea under the mouse; the one whose menu is open

  Future<void> _ideaMenu(BuildContext row, ProjectSummary p) async {
    setState(() => _menuOf = p.id);
    final pick = await _popMenu(context, row, [
      p.pinned ? _menuItem('pin', Icons.push_pin_rounded, _l('Unpin', 'فك التثبيت')) : _menuItem('pin', Icons.push_pin_outlined, _l('Pin', 'تثبيت')),
      _menuItem('name', Icons.edit_outlined, _l('Rename', 'غيّر الاسم')),
      _menuItem('move', Icons.folder_outlined, _l('Move to project', 'انقلها لمشروع')),
      PopupMenuDivider(height: 9),
      _menuItem('delete', Icons.delete_outline_rounded, _l('Delete', 'حذف'), color: Color(0xFFC0392B)),
    ]);
    if (!mounted) return;
    setState(() => _menuOf = null);
    try {
      switch (pick) {
        case 'pin':
          await _s.change(p.id, (x) => x.pinned = !p.pinned);
        case 'name':
          final name = await askName(context, current: p.name, title: _l('Rename idea', 'غيّر اسم الفكرة'));
          if (name != null) await _s.change(p.id, (x) => x.name = name);
        case 'move':
          await moveIdeaSheet(context, p);
        case 'delete':
          if (_mayDelete(p.id)) await _s.deleteIdea(p.id);
      }
    } catch (e) {
      _s.oops(e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _s.t;
    final ar = _s.lang == 'ar';
    void go(VoidCallback run) {
      widget.close();
      run();
    }

    Widget row(IconData icon, String label, VoidCallback on, {Widget? trailing}) => InkWell(
          onTap: on,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Icon(icon, color: ink, size: 23),
              SizedBox(width: 16),
              Expanded(child: Text(label, style: ui(17, weight: 500, color: ink))),
              if (trailing != null) trailing,
            ]),
          ),
        );
    Widget round(IconData icon, String tip, VoidCallback on) => Tooltip(
          message: tip,
          child: Material(
            color: paperRaised,
            shape: CircleBorder(side: BorderSide(color: line)),
            child: InkWell(customBorder: CircleBorder(), onTap: on, child: SizedBox(width: 46, height: 46, child: Icon(icon, color: ink, size: 22))),
          ),
        );
    return Material(
      color: paperDeep, // a step deeper than the chat page, so the two read as two layers
      child: SafeArea(
        right: false,
        child: ListenableBuilder(
          listenable: _s,
          builder: (context, _) => Stack(children: [
            ListView(padding: EdgeInsets.fromLTRB(10, 8, 10, 110), children: [
              // The name in its own type, big, like a masthead. Long-press: the Workshop parts gallery.
              Padding(
                padding: EdgeInsets.fromLTRB(8, 8, 4, 18),
                child: Row(children: [
                  Expanded(
                    child: GestureDetector(
                      onLongPress: () => go(() => navKey.currentState?.push(MaterialPageRoute(builder: (_) => PartsGallery(arabic: ar)))),
                      child: Text('Ammarc', style: display(34, weight: 700, color: ink).copyWith(letterSpacing: -1.2, height: 1)),
                    ),
                  ),
                  round(Icons.translate_rounded, t('language'), () => _s.setLang(ar ? 'en' : 'ar')),
                ]),
              ),
              row(Icons.view_in_ar_rounded, t('workshop'), () => go(() => openWorkshop(context))),
              row(Icons.folder_outlined, ar ? 'المشاريع' : 'Projects', () => go(() => navKey.currentState?.push(MaterialPageRoute(builder: (_) => ProjectsPage())))),
              row(Icons.grid_view_rounded, t('elements'), () => go(() => showElements(context, onAdded: () => openEditor(context)))),
              if (!_s.cloudBackup)
                row(Icons.cloud_off_rounded, ar ? 'النسخ الاحتياطي واقف' : 'Backup is off', () => go(() => navKey.currentState?.push(MaterialPageRoute(builder: (_) => SettingsPage())))),
              Padding(padding: EdgeInsets.fromLTRB(14, 22, 14, 8), child: Text(t('ideas'), style: ui(14, weight: 500, color: muted))),
              for (final p in _s.projects)
                // Swipe toward the start of his reading direction to delete (left in English, right in Arabic): gone at once.
                Dismissible(
                  key: ValueKey('idea-${p.id}'),
                  direction: ar ? DismissDirection.startToEnd : DismissDirection.endToStart,
                  dismissThresholds: {DismissDirection.startToEnd: 0.45, DismissDirection.endToStart: 0.45},
                  confirmDismiss: (_) async => _mayDelete(p.id),
                  onDismissed: (_) => _s.deleteIdea(p.id),
                  background: Container(
                    alignment: ar ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
                    padding: EdgeInsets.symmetric(horizontal: 18),
                    decoration: BoxDecoration(color: Color(0xFFC0392B), borderRadius: BorderRadius.circular(14)),
                    child: Icon(Icons.delete_outline_rounded, color: Colors.white),
                  ),
                  child: Builder(builder: (row) => Padding(
                  padding: EdgeInsets.only(bottom: 2),
                  child: Material(
                    color: p.id == _s.project?.id ? warmPaper : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onHover: (over) => setState(() => _over = over ? p.id : (_over == p.id ? null : _over)),
                      onLongPress: () => _ideaMenu(row, p), // hold (or right-click): pin, rename, move, delete
                      onSecondaryTap: () => _ideaMenu(row, p),
                      onTap: () => go(() => _s.openId(p.id).catchError((Object e) => _s.oops(e))),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Row(children: [
                          // His latest picture, so he finds an idea by what it looks like, not by its name.
                          ClipRRect(
                            borderRadius: BorderRadius.circular(9),
                            child: Container(
                              width: 38,
                              height: 38,
                              clipBehavior: Clip.antiAlias,
                              // A thin outline, so a white blank board still reads as a picture, not a hole.
                              decoration: BoxDecoration(color: paperLine.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(9), border: Border.all(color: line)),
                              child: p.thumb == null
                                  ? Icon(Icons.chat_bubble_outline_rounded, size: 17, color: muted)
                                  : Image.network(Api.i.fileUrl(p.thumb!), headers: Api.i.imageHeaders, fit: BoxFit.cover, cacheWidth: 120, errorBuilder: (c, e, s) => SizedBox()),
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: ui(15.5, color: ink)),
                              if (p.folder != null) Text(p.folder!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ui(12, color: muted)),
                            ]),
                          ),
                          if (p.pinned) Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Icon(Icons.push_pin_outlined, size: 15, color: muted)),
                          // Only on the idea under the mouse, the open one, or the one whose menu is up.
                          if (hasMouse && (_over == p.id || _menuOf == p.id || p.id == _s.project?.id))
                            SizedBox(
                              width: 32,
                              height: 32,
                              child: IconButton(
                                tooltip: ar ? 'خيارات' : 'Options',
                                padding: EdgeInsets.zero,
                                icon: Icon(Icons.more_horiz_rounded, size: 20, color: muted),
                                style: IconButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                                onPressed: () => _ideaMenu(row, p),
                              ),
                            ),
                        ]),
                      ),
                    ),
                  ),
                )),
                ),
            ]),
            // The list fades out under the floating buttons instead of ending at a hard line.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Container(height: 110, decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [paperDeep.withValues(alpha: 0), paperDeep]))),
              ),
            ),
            Positioned(
              left: 16,
              right: 16,
              bottom: 16,
              child: Row(children: [
                // His mark, like the profile button in Claude: opens Settings.
                Tooltip(
                  message: ar ? 'الإعدادات' : 'Settings',
                  child: Material(
                    color: paperRaised,
                    shape: CircleBorder(side: BorderSide(color: line)),
                    child: InkWell(
                      customBorder: CircleBorder(),
                      onTap: () => go(() => navKey.currentState?.push(MaterialPageRoute(builder: (_) => SettingsPage()))),
                      child: Padding(padding: EdgeInsets.all(9), child: _Mark(size: 26)),
                    ),
                  ),
                ),
                Spacer(),
                FilledButton.icon(
                  onPressed: () => go(() => _s.open(_s.newProject())),
                  style: FilledButton.styleFrom(backgroundColor: copper, foregroundColor: Colors.white, shape: StadiumBorder(), padding: EdgeInsets.symmetric(horizontal: 22, vertical: 16), elevation: 3, shadowColor: Colors.black38),
                  icon: Icon(Icons.add_rounded, size: 22),
                  label: Text(t('newIdea'), style: ui(16, weight: 600, color: Colors.white)),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Bars for the last moments of his voice, newest on the right, centred on a line; quiet = short dots.
class _WavePainter extends CustomPainter {
  _WavePainter(this.levels, this.color);
  final List<double> levels;
  final Color color;
  static const n = 48;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / n, mid = size.height / 2;
    final p = Paint()
      ..color = color
      ..strokeWidth = math.max(2.0, step * 0.5)
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < n; i++) {
      final k = i - (n - levels.length); // bars fill in from the right
      final v = k < 0 ? 0.04 : levels[k];
      final h = math.max(2.0, v * size.height * 0.9) / 2;
      final x = step * (i + 0.5);
      canvas.drawLine(Offset(x, mid - h), Offset(x, mid + h), p..color = color.withValues(alpha: k < 0 ? 0.25 : 1));
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.levels != levels;
}
