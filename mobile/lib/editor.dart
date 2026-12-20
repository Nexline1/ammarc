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
    if (_s.tool == Tool.select && _s.project!.scene.marks.isEmpty && _s.project!.scene.elements.isEmpty) _s.tool = Tool.brush; // he came here to mark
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
              Padding(
                padding: EdgeInsetsDirectional.only(end: 10, start: 4),
                child: FilledButton(
                  onPressed: _done,
                  style: FilledButton.styleFrom(backgroundColor: copper, foregroundColor: Colors.white, shape: StadiumBorder(), padding: EdgeInsets.symmetric(horizontal: 18), minimumSize: Size(0, 36)),
                  child: Text(t('done')),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Column(children: [
              Expanded(
                child: Stack(children: [
                  Positioned.fill(child: BoardView()),
                  Positioned(
                    top: 12, left: 16, right: 16,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: Duration(milliseconds: 180),
                        child: _Pill(
                          key: ValueKey('${_s.busy}${_s.peek}${_s.hint}${_s.tool}${sel != null}'),
                          busy: busy,
                          text: busy ? _s.busy! : _s.peek ? t('before') : _s.hint ?? (sel != null ? t(sel.quad != null ? 'fitHint' : 'hintSelected') : t(_hintKey(_s.tool))),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
              Container(
                decoration: BoxDecoration(color: warmPaper, border: Border(top: BorderSide(color: line))),
                padding: EdgeInsets.fromLTRB(8, 6, 8, 0),
                // Same column as the chat and the start screen: on a wide screen the tools and the box stay
                // a comfortable width in the middle instead of stretching edge to edge.
                child: Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: 760), child: Column(mainAxisSize: MainAxisSize.min, children: [
                  AnimatedSize(
                    duration: Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    child: sel != null
                        ? _ElementBar(e: sel)
                        : Column(mainAxisSize: MainAxisSize.min, children: [
                            if (_s.tool == Tool.brush || _s.tool == Tool.eraser) _BrushSizes(),
                            _Tools(onElements: () => showElements(context), onWorkshop: () => _openWorkshop(context)),
                          ]),
                  ),
                  _Prompt(input: input, onSend: _send, busy: busy),
                ]))),
              ),
            ]),
          ),
        );
      },
    );
  }

  Future<void> _openWorkshop(BuildContext context) async {
    final r = await Navigator.of(context).push<WorkshopResult>(MaterialPageRoute(builder: (_) => WorkshopView(arabic: _s.lang == 'ar', forPhoto: true, recognise: _s.project?.current == null ? null : recogniseParts)));
    if (r != null) await addWorkshop(r.png, r.prompt, r.sizeCm);
  }

  String _hintKey(Tool tool) => switch (tool) {
        Tool.select => 'hintSelect',
        Tool.brush => 'hintBrush',
        Tool.pen => 'hintPen',
        Tool.point => 'hintPoint',
        Tool.arrow => 'hintArrow',
        Tool.text => 'hintText',
        Tool.eraser => 'hintEraser',
      };
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.text, required this.busy});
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
  const _Tools({required this.onElements, required this.onWorkshop});
  final VoidCallback onElements, onWorkshop;
  static const _icons = {
    Tool.brush: Icons.brush_rounded,
    Tool.pen: Icons.gesture_rounded,
    Tool.arrow: Icons.north_east_rounded,
    Tool.text: Icons.notes_rounded,
    Tool.select: Icons.pan_tool_alt_outlined,
    Tool.eraser: Icons.backspace_outlined,
  };
  @override
  Widget build(BuildContext context) {
    Widget item(IconData i, String label, bool on, VoidCallback tap) => Expanded(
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
                Icon(i, size: 23, color: on ? ink : muted),
                SizedBox(height: 3),
                FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: on ? FontWeight.w600 : FontWeight.w500, color: on ? ink : muted))),
              ]),
            ),
          ),
        );
    return Row(children: [
      for (final e in _icons.entries)
        item(e.value, _s.t(e.key.name), _s.tool == e.key, () => _s.update(() {
              _s.tool = e.key;
              _s.selected = null;
            })),
      Container(width: 1, height: 34, color: line, margin: EdgeInsets.symmetric(horizontal: 3)),
      item(Icons.add_box_outlined, _s.t('elements'), false, onElements),
      item(Icons.view_in_ar_rounded, _s.t('workshop'), false, onWorkshop),
    ]);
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
                width: 40, height: 34,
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
  const _Prompt({required this.input, required this.onSend, required this.busy});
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
            decoration: InputDecoration(hintText: Mic.i.on ? t('listening') : t('describe'), hintStyle: TextStyle(color: muted), border: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 12)),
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
