// The picture editor, opened by tapping a picture in the chat — Canva's Magic Edit, on a phone:
// paint over the spot, say what goes there, and watch it appear in place. Everything is also kept in the chat.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'board.dart';
import 'brand.dart';
import 'chat.dart' show ink, muted, line, bubble;
import 'mic.dart';
import 'models.dart';
import 'sheets.dart';
import 'state.dart';
import 'stroke.dart';
import 'turn.dart';
import 'workshop/workshop_view.dart';

AppState get _s => AppState.i;

class Editor extends StatefulWidget {
  const Editor({super.key});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  final input = TextEditingController();
  String? lastVersion;

  @override
  void initState() {
    super.initState();
    final sc = _s.project!.scene, blank = _s.project!.version?.note == 'blank';
    if (blank) {
      _s.tool = Tool.sketch; // an empty page: he came to draw
    } else if (_s.tool == Tool.select && sc.marks.isEmpty && sc.elements.isEmpty) {
      _s.tool = Tool.brush; // a picture: he came to mark
    }
    _s.ink = blank ? 0 : 4; // black on paper; orange shows on any photo
    lastVersion = _s.project?.current;
    _s.addListener(_newPicture);
    input.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _s.removeListener(_newPicture);
    super.dispose();
  }

  // A change finished: the new picture is already on the board; one tick to say so.
  void _newPicture() {
    final now = _s.project?.current;
    if (now != lastVersion && _s.busy == null) {
      lastVersion = now;
      HapticFeedback.mediumImpact();
    }
  }

  void _send([String? text]) {
    final v = (text ?? input.text).trim();
    if (v.isEmpty || _s.busy != null) return;
    input.clear();
    FocusScope.of(context).unfocus();
    _s.update(() => _s.selected = null);
    runTurn(v);
  }

  void _done() {
    _s.update(() {
      _s.selected = null;
      _s.tool = Tool.select;
      _s.peek = false;
    });
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _s,
      builder: (context, _) {
        final t = _s.t;
        final sel = _s.project?.scene.elements.where((e) => e.uid == _s.selected).firstOrNull;
        final hasBefore = _s.project?.version?.parent != null;
        final busy = _s.busy != null;
        final screen = MediaQuery.sizeOf(context), side = screen.width > screen.height && screen.height < 520;
        final sc = _s.project?.scene, blank = _s.project?.version?.note == 'blank';
        final drew = sc != null && (sc.elements.isNotEmpty || sc.marks.any((m) => m.type == 'sketch'));
        final clean = sc == null || (sc.elements.isEmpty && sc.marks.isEmpty);
        // What to do with this tool, until he has done it once.
        final tip = busy ? _s.busy! : _s.peek ? t('before') : _s.hint ?? (sel != null ? t(sel.quad != null ? 'fitHint' : 'hintSelected') : clean || _s.tool == Tool.select ? t(_hintKey(_s.tool)) : null);
        return Scaffold(
          backgroundColor: paperDeep,
          resizeToAvoidBottomInset: true,
          appBar: AppBar(
            backgroundColor: warmPaper,
            surfaceTintColor: warmPaper,
            scrolledUnderElevation: 0,
            leading: IconButton(tooltip: t('close'), icon: Icon(Icons.close_rounded, color: ink), onPressed: _done),
            actions: [
              IconButton(tooltip: t('undo'), onPressed: _s.canUndo ? _s.undo : null, icon: Icon(Icons.undo_rounded)),
              IconButton(tooltip: t('redo'), onPressed: _s.canRedo ? _s.redo : null, icon: Icon(Icons.redo_rounded)),
              if (hasBefore) _HoldToCompare(label: t('holdBefore')),
              // The one thing to do once he has drawn or placed something. (Closing keeps everything as it is.)
              Padding(
                padding: EdgeInsetsDirectional.only(end: 10, start: 4),
                child: AnimatedSwitcher(
                  duration: Duration(milliseconds: 200),
                  child: !drew
                      ? SizedBox.shrink()
                      : FilledButton.icon(
                          onPressed: busy ? null : _makeReal,
                          style: FilledButton.styleFrom(backgroundColor: copper, foregroundColor: Colors.white, shape: StadiumBorder(), padding: EdgeInsetsDirectional.fromSTEB(12, 0, 16, 0), minimumSize: Size(0, 40)),
                          icon: Icon(Icons.auto_awesome_rounded, size: 18),
                          label: Text(t('makeReal'), style: ui(14, weight: 600, color: Colors.white)),
                        ),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            // A phone on its side: the tools go beside the page, so the page keeps the height.
            child: Flex(direction: side ? Axis.horizontal : Axis.vertical, children: [
              Expanded(
                child: Stack(children: [
                  Positioned.fill(child: BoardView()),
                  Positioned(
                    top: 12, left: 16, right: 16,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: Duration(milliseconds: 180),
                        child: tip == null ? SizedBox.shrink() : IgnorePointer(key: ValueKey(tip), child: _Pill(busy: busy, text: tip)),
                      ),
                    ),
                  ),
                ]),
              ),
              Container(
                width: side ? 340 : null,
                height: side ? double.infinity : null,
                decoration: BoxDecoration(color: warmPaper, border: side ? Border(left: BorderSide(color: line)) : Border(top: BorderSide(color: line))),
                padding: EdgeInsets.fromLTRB(8, 6, 8, 0),
                // Same column as the chat and the start screen: on a wide screen the tools and the box stay
                // a comfortable width in the middle instead of stretching edge to edge.
                child: Center(heightFactor: side ? null : 1, child: SingleChildScrollView(physics: ClampingScrollPhysics(), child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 760), child: Column(mainAxisSize: MainAxisSize.min, children: [
                  AnimatedSize(
                    duration: Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: sel != null
                        ? _ElementBar(e: sel)
                        : Column(mainAxisSize: MainAxisSize.min, children: [
                            if (_s.tool == Tool.sketch) _Pencil(),
                            if (_s.tool == Tool.brush || _s.tool == Tool.eraser) _BrushSizes(),
                            _Tools(blank: blank, onAdd: () => _add(context)),
                          ]),
                  ),
                  _Prompt(input: input, onSend: _send, busy: busy, hint: t(blank ? 'whatIsIt' : 'describe')),
                ])))),
              ),
            ]),
          ),
        );
      },
    );
  }

  void _makeReal() {
    final said = input.text.trim(), ar = _s.lang == 'ar';
    if (said.isNotEmpty) return _send(ar ? 'خلها حقيقية: $said' : 'Make it real: $said');
    FocusScope.of(context).unfocus();
    _s.update(() => _s.selected = null);
    runTurn(ar ? 'حوّل رسمتي لشي حقيقي' : 'Turn my drawing into the real thing', shown: _s.t('makeReal'));
  }

  /// Everything used now and then, one tap away instead of always in the row.
  Future<void> _add(BuildContext context) async {
    final t = _s.t;
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      constraints: BoxConstraints(maxWidth: 560),
      builder: (c) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Row(children: [
            for (final (id, icon, label) in [
              ('arrow', Icons.north_east_rounded, t('arrow')),
              ('text', Icons.notes_rounded, t('text')),
              ('elements', Icons.grid_view_rounded, t('elements')),
              ('workshop', Icons.view_in_ar_rounded, t('workshop')),
            ])
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => Navigator.pop(c, id),
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Column(children: [
                      CircleAvatar(radius: 27, backgroundColor: bubble, child: Icon(icon, color: ink, size: 25)),
                      SizedBox(height: 8),
                      Text(label, maxLines: 1, style: ui(13.5, weight: 500, color: ink)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
    if (!context.mounted) return;
    switch (pick) {
      case 'arrow' || 'text':
        _s.update(() {
          _s.tool = Tool.values.byName(pick!);
          _s.selected = null;
        });
      case 'elements':
        showElements(context);
      case 'workshop':
        await _openWorkshop(context);
    }
  }

  Future<void> _openWorkshop(BuildContext context) async {
    final r = await Navigator.of(context).push<WorkshopResult>(MaterialPageRoute(builder: (_) => WorkshopView(arabic: _s.lang == 'ar', forPhoto: true, recognise: (_s.project?.version?.note ?? 'blank') == 'blank' ? null : recogniseParts)));
    if (r != null) await addWorkshop(r.png, r.prompt, r.sizeCm);
  }

  String _hintKey(Tool tool) => switch (tool) {
        Tool.select => 'hintSelect',
        Tool.sketch => 'hintSketch',
        Tool.brush => 'hintBrush',
        Tool.pen => 'hintPen',
        Tool.point => 'hintPoint',
        Tool.arrow => 'hintArrow',
        Tool.text => 'hintText',
        Tool.eraser => 'hintEraser',
      };
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.busy});
  final String text;
  final bool busy;
  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: ink.withValues(alpha: 0.8), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (busy) ...[SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)), SizedBox(width: 9)],
          Flexible(child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 14))),
        ]),
      );
}

/// Press and hold to see the picture before this change; let go to come back.
class _HoldToCompare extends StatelessWidget {
  const _HoldToCompare({required this.label});
  final String label;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: Listener(
          onPointerDown: (_) {
            HapticFeedback.selectionClick();
            _s.update(() => _s.peek = true);
          },
          onPointerUp: (_) => _s.update(() => _s.peek = false),
          onPointerCancel: (_) => _s.update(() => _s.peek = false),
          child: Padding(padding: EdgeInsets.all(8), child: Icon(_s.peek ? Icons.visibility_rounded : Icons.visibility_outlined, color: ink)),
        ),
      );
}

class _Tools extends StatelessWidget {
  const _Tools({required this.blank, required this.onAdd});
  final bool blank; // nothing on an empty page to mark or pick out
  final VoidCallback onAdd;
  static const _icons = {
    Tool.sketch: Icons.draw_rounded,
    Tool.brush: Icons.brush_rounded,
    Tool.eraser: null, // Flutter has no eraser icon; _EraserIcon draws one
    Tool.select: Icons.touch_app_outlined,
  };
  @override
  Widget build(BuildContext context) {
    Widget item(IconData? i, String label, bool on, VoidCallback tap) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              HapticFeedback.selectionClick();
              tap();
            },
            child: AnimatedContainer(
              duration: Duration(milliseconds: 160),
              padding: EdgeInsets.symmetric(vertical: 7, horizontal: 3), // labels never run into each other
              decoration: BoxDecoration(color: on ? bubble : Colors.transparent, borderRadius: BorderRadius.circular(14)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                i == null ? CustomPaint(size: Size.square(23), painter: _EraserIcon(on ? ink : muted)) : Icon(i, size: 23, color: on ? ink : muted),
                SizedBox(height: 3),
                FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: on ? FontWeight.w600 : FontWeight.w500, color: on ? ink : muted))),
              ]),
            ),
          ),
        );
    return Row(children: [
      for (final e in _icons.entries)
        if (!blank || (e.key != Tool.brush && e.key != Tool.select))
        item(e.value, _s.t(e.key.name), _s.tool == e.key, () => _s.update(() {
              _s.tool = e.key;
              _s.selected = null;
            })),
      switch (_s.tool) {
        Tool.arrow => item(Icons.north_east_rounded, _s.t('arrow'), true, onAdd),
        Tool.text => item(Icons.notes_rounded, _s.t('text'), true, onAdd),
        _ => item(Icons.add_circle_outline_rounded, _s.t('add'), false, onAdd),
      },
    ]);
  }
}

class _EraserIcon extends CustomPainter {
  const _EraserIcon(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    final line = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 2 * k..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    canvas.drawLine(Offset(11 * k, 21 * k), Offset(21 * k, 21 * k), line);
    canvas.translate(11.5 * k, 11 * k);
    canvas.rotate(-0.785);
    final body = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 18 * k, height: 10 * k), Radius.circular(2.5 * k));
    canvas.drawRRect(body, line);
    canvas.clipRRect(body);
    canvas.drawRect(Rect.fromLTRB(-9 * k, -5 * k, -2 * k, 5 * k), Paint()..color = color); // the rubber end
  }

  @override
  bool shouldRepaint(_EraserIcon old) => old.color != color;
}

/// The pencil: six colours and three widths, in one row.
class _Pencil extends StatelessWidget {
  const _Pencil();
  @override
  Widget build(BuildContext context) {
    Widget dot({required bool on, required String label, required VoidCallback tap, required Widget child}) => Semantics(
          button: true,
          selected: on,
          label: label,
          child: InkResponse(
            radius: 22,
            onTap: () {
              HapticFeedback.selectionClick();
              _s.update(tap);
            },
            child: SizedBox(width: 38, height: 44, child: Center(child: child)),
          ),
        );
    return Padding(
      padding: EdgeInsets.only(bottom: 2),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (var i = 0; i < inks.length; i++)
            dot(
              on: _s.ink == i,
              label: inks[i].$1,
              tap: () => _s.ink = i,
              child: AnimatedContainer(
                duration: Duration(milliseconds: 140),
                width: _s.ink == i ? 30 : 24, height: _s.ink == i ? 30 : 24,
                decoration: BoxDecoration(color: inks[i].$2, shape: BoxShape.circle, border: Border.all(color: _s.ink == i ? copper : (i == 0 ? muted : line), width: _s.ink == i ? 3 : 1.5)), // black needs a rim at night
              ),
            ),
          Container(width: 1, height: 24, color: line, margin: EdgeInsets.symmetric(horizontal: 6)),
          for (var i = 0; i < 3; i++)
            dot(
              on: _s.inkSize == i,
              label: '${_s.t('size')} ${i + 1}',
              tap: () => _s.inkSize = i,
              child: Container(
                width: 32, height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: _s.inkSize == i ? bubble : null, shape: BoxShape.circle),
                child: Container(width: 18, height: [2.0, 4.0, 8.0][i], decoration: BoxDecoration(color: ink, borderRadius: BorderRadius.circular(4))),
              ),
            ),
        ]),
      ),
    );
  }
}

class _BrushSizes extends StatelessWidget {
  const _BrushSizes();
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: 4),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text(_s.t('size'), style: TextStyle(fontSize: 13, color: muted)),
          SizedBox(width: 10),
          for (var i = 0; i < 3; i++)
            InkResponse(
              radius: 22,
              onTap: () {
                HapticFeedback.selectionClick();
                _s.update(() => _s.brushSize = i);
              },
              child: Container(
                width: 44, height: 44,
                alignment: Alignment.center,
                child: Container(
                  width: [10.0, 16.0, 24.0][i], height: [10.0, 16.0, 24.0][i],
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: (_s.tool == Tool.eraser ? Color(0xFF2F6FED) : Color(0xFFE5262E)).withValues(alpha: _s.brushSize == i ? 0.85 : 0.3),
                    border: _s.brushSize == i ? Border.all(color: ink, width: 2) : null,
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// A selected element: drag it, pinch or use the corner handles to size it, the knob to turn it.
class _ElementBar extends StatelessWidget {
  const _ElementBar({required this.e});
  final SceneElement e;
  @override
  Widget build(BuildContext context) {
    final t = _s.t;
    Widget b(IconData i, String label, VoidCallback on) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              HapticFeedback.selectionClick();
              on();
            },
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 7),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(i, size: 23, color: ink),
                SizedBox(height: 3),
                Text(label, maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: ink)),
              ]),
            ),
          ),
        );
    return Row(children: [
      b(Icons.flip_rounded, t('flip'), () => _s.edit((_) {
            e.flipX = !e.flipX;
            if (e.hinge != null) e.hinge = e.hinge == 'left' ? 'right' : 'left';
          })),
      // Fit to perspective: the four corners move on their own, onto the floor or wall. Tap again to square it.
      b(e.quad == null ? Icons.crop_free_rounded : Icons.crop_square_rounded, t('fitPersp'), () {
        _s.edit((_) => e.quad = e.quad == null ? [[-0.5, -0.5], [0.5, -0.5], [0.5, 0.5], [-0.5, 0.5]] : null);
      }),
      b(Icons.copy_rounded, t('duplicate'), () {
        final c = SceneElement.fromJson({...e.toJson(), 'uid': uid(), 'x': e.x + e.w * 0.15, 'y': e.y + e.h * 0.15});
        _s.edit((p) => p.scene.elements.add(c));
        _s.update(() => _s.selected = c.uid);
      }),
      b(Icons.flip_to_front_rounded, t('front'), () => _s.edit((p) {
            p.scene.elements.remove(e);
            p.scene.elements.add(e);
          })),
      b(Icons.delete_outline_rounded, t('delete'), () => _s.removeItem(e.uid)),
      b(Icons.check_rounded, t('ok'), () => _s.update(() => _s.selected = null)),
    ]);
  }
}

/// Say what goes on the marked spot, right here.
class _Prompt extends StatelessWidget {
  const _Prompt({required this.input, required this.onSend, required this.busy, required this.hint});
  final String hint;
  final TextEditingController input;
  final void Function([String?]) onSend;
  final bool busy;
  @override
  Widget build(BuildContext context) {
    final t = _s.t;
    final typing = input.text.trim().isNotEmpty;
    return Container(
      margin: EdgeInsets.fromLTRB(4, 6, 4, 8),
      padding: EdgeInsetsDirectional.fromSTEB(16, 2, 4, 2),
      decoration: BoxDecoration(color: bubble, borderRadius: BorderRadius.circular(26)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: TextField(
            controller: input,
            enabled: !busy,
            minLines: 1,
            maxLines: 4,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => onSend(),
            style: TextStyle(fontSize: 16, color: ink),
            decoration: InputDecoration(hintText: Mic.i.on ? t('listening') : hint, hintStyle: TextStyle(color: muted), border: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 12)),
          ),
        ),
        if (!typing)
          IconButton(
            tooltip: t('say'),
            onPressed: busy && !Mic.i.on ? null : () => Mic.i.toggle((text) => onSend(text)),
            icon: Icon(Mic.i.on ? Icons.stop_circle_rounded : Icons.mic_none_rounded, color: Mic.i.on ? Color(0xFFE5262E) : ink, size: 26),
          )
        else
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
