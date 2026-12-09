// Full-screen picture editor, opened by tapping a picture in the chat: mark the spot, drop elements,
// then Done takes him back to the conversation to say what he wants there.
import 'package:flutter/material.dart';

import 'board.dart';
import 'chat.dart' show ink, muted, line, bubble;
import 'models.dart';
import 'sheets.dart';
import 'state.dart';

AppState get _s => AppState.i;

class Editor extends StatefulWidget {
  const Editor({super.key});
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  @override
  void initState() {
    super.initState();
    if (_s.tool == Tool.select && _s.project!.scene.marks.isEmpty && _s.project!.scene.elements.isEmpty) _s.tool = Tool.pen; // he came here to mark
    _s.addListener(_leaveWhenSent);
  }

  @override
  void dispose() {
    _s.removeListener(_leaveWhenSent);
    super.dispose();
  }

  // His mark answered "tap where": the sentence is on its way, so show it happening in the chat.
  void _leaveWhenSent() {
    if (_s.busy != null && mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.of(context).pop();
  }

  void _done() {
    _s.update(() {
      _s.selected = null;
      _s.tool = Tool.select;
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
        return Scaffold(
          backgroundColor: const Color(0xFFF4F4F4),
          appBar: AppBar(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            scrolledUnderElevation: 0,
            leading: IconButton(tooltip: t('close'), icon: const Icon(Icons.close_rounded, color: ink), onPressed: _done),
            title: Text(t('markTitle'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: ink)),
            centerTitle: true,
            actions: [
              IconButton(tooltip: t('undo'), onPressed: _s.canUndo ? _s.undo : null, icon: const Icon(Icons.undo_rounded)),
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 10, start: 4),
                child: FilledButton(
                  onPressed: _done,
                  style: FilledButton.styleFrom(backgroundColor: ink, foregroundColor: Colors.white, shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 18), minimumSize: const Size(0, 36)),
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
                  const Positioned.fill(child: BoardView()),
                  Positioned(
                    top: 12, left: 16, right: 16,
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(color: ink.withValues(alpha: 0.78), borderRadius: BorderRadius.circular(20)),
                        child: Text(_s.hint ?? t(_hintKey(_s.tool)), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)),
                      ),
                    ),
                  ),
                ]),
              ),
              Container(
                color: Colors.white,
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
                child: sel != null ? _ElementTools(e: sel) : _Tools(onElements: () => showElements(context)),
              ),
            ]),
          ),
        );
      },
    );
  }

  String _hintKey(Tool tool) => switch (tool) {
        Tool.select => 'hintSelect',
        Tool.pen => 'hintPen',
        Tool.point => 'hintPoint',
        Tool.arrow => 'hintArrow',
        Tool.text => 'hintText',
        Tool.eraser => 'hintEraser',
      };
}

class _Tools extends StatelessWidget {
  const _Tools({required this.onElements});
  final VoidCallback onElements;
  static const _icons = {
    Tool.pen: Icons.gesture_rounded,
    Tool.point: Icons.adjust_rounded,
    Tool.arrow: Icons.north_east_rounded,
    Tool.text: Icons.notes_rounded,
    Tool.select: Icons.open_with_rounded,
    Tool.eraser: Icons.backspace_outlined,
  };
  @override
  Widget build(BuildContext context) {
    Widget item(IconData i, String label, bool on, VoidCallback tap) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: tap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(color: on ? bubble : Colors.transparent, borderRadius: BorderRadius.circular(14)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(i, size: 22, color: on ? ink : muted),
                const SizedBox(height: 3),
                Text(label, style: TextStyle(fontSize: 11.5, fontWeight: on ? FontWeight.w600 : FontWeight.w500, color: on ? ink : muted)),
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
      Container(width: 1, height: 32, color: line, margin: const EdgeInsets.symmetric(horizontal: 4)),
      item(Icons.add_box_outlined, _s.t('elements'), false, onElements),
    ]);
  }
}

/// A selected element: drag it with a finger; these do the rest.
class _ElementTools extends StatelessWidget {
  const _ElementTools({required this.e});
  final SceneElement e;
  @override
  Widget build(BuildContext context) {
    void change(void Function() fn) => _s.edit((_) => fn());
    Widget b(IconData i, String tip, VoidCallback on) => IconButton(tooltip: tip, onPressed: on, icon: Icon(i, size: 22, color: ink));
    return Row(children: [
      const SizedBox(width: 8),
      Expanded(child: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, color: ink))),
      b(Icons.remove_rounded, _s.t('smaller'), () => change(() {
            e.w *= 0.9;
            e.h *= 0.9;
          })),
      b(Icons.add_rounded, _s.t('bigger'), () => change(() {
            e.w *= 1.1;
            e.h *= 1.1;
          })),
      b(Icons.rotate_right_rounded, _s.t('rotate'), () => change(() => e.rotation = (e.rotation + 15) % 360)),
      b(Icons.flip_rounded, _s.t('flip'), () => change(() {
            e.flipX = !e.flipX;
            if (e.hinge != null) e.hinge = e.hinge == 'left' ? 'right' : 'left';
          })),
      b(Icons.delete_outline_rounded, _s.t('delete'), () => _s.removeItem(e.uid)),
      TextButton(onPressed: () => _s.update(() => _s.selected = null), child: Text(_s.t('ok'), style: const TextStyle(color: ink, fontWeight: FontWeight.w600))),
    ]);
  }
}
