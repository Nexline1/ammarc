// "Tell me what to build": he types or says it, and the pieces arrive on the table one by one. A follow-up
// ("make the pipe longer", "add a valve") changes what was just built. The planning is /api/sketch, the same as
// building from a photo or a description.
import 'package:flutter/material.dart';

import '../brand.dart' as brand;
import '../mic.dart';
import '../state.dart';

const _lists = ['walls', 'blocks', 'pipes', 'parts'];

/// How many steps a model arrives in: all the walls together (their corners depend on each other), then each piece.
int stepsOf(Map<String, dynamic> m) => [for (final l in _lists) (m[l] as List? ?? const []).length].indexed.fold(0, (n, e) => n + (e.$1 == 0 ? e.$2.clamp(0, 1) : e.$2));

/// [m] as far as step [n].
Map<String, dynamic> firstOf(Map<String, dynamic> m, int n) {
  final out = {...m};
  var left = n;
  for (final l in _lists) {
    final all = m[l] as List? ?? const [];
    if (l == 'walls') {
      out[l] = left > 0 ? all : const [];
      if (all.isNotEmpty) left -= 1;
    } else {
      out[l] = all.take(left.clamp(0, all.length)).toList();
      left -= all.length;
    }
  }
  if (n < stepsOf(m)) out['roof'] = 'none'; // the roof goes on last
  return out;
}

class TalkBar extends StatefulWidget {
  const TalkBar({super.key, required this.ar, required this.onSay});
  final bool ar;

  /// Builds what he said. False keeps his words in the box, so he can try again.
  final Future<bool> Function(String words) onSay;

  @override
  State<TalkBar> createState() => _TalkBarState();
}

class _TalkBarState extends State<TalkBar> {
  final _text = TextEditingController();
  bool _busy = false;

  String _t(String en, String ar) => widget.ar ? ar : en;

  Future<void> _send() async {
    final words = _text.text.trim();
    if (words.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    var done = false;
    try {
      done = await widget.onSay(words);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        if (done) _text.clear();
      }
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(maxWidth: 520),
        padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
        decoration: BoxDecoration(
          color: brand.paperRaised,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: brand.paperLine, width: 1.5),
          boxShadow: const [BoxShadow(color: Color(0x1A3A2A14), blurRadius: 18, offset: Offset(0, 6))],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: ListenableBuilder(
            listenable: AppState.i, // the mic reports through it
            builder: (context, _) => Row(children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  enabled: !_busy,
                  textDirection: widget.ar ? TextDirection.rtl : null,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  style: brand.ui(15, color: brand.graphite),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    filled: false,
                    hintText: _busy ? _t('Building…', 'أبني…') : Mic.i.on ? _t('Listening…', 'أسمعك…') : _t('Tell me what to build', 'قول لي شنو أبني'),
                    hintStyle: brand.ui(15, color: brand.graphiteSoft),
                  ),
                ),
              ),
              if (_busy)
                const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5)))
              else ...[
                IconButton(
                  tooltip: _t('Say it', 'قولها'),
                  icon: Icon(Mic.i.on ? Icons.stop_rounded : Icons.mic_none_rounded, color: Mic.i.on ? const Color(0xFFE5262E) : brand.graphite),
                  onPressed: () => Mic.i.toggle((words) {
                    if (!mounted) return;
                    _text.text = words;
                    _send();
                  }),
                ),
                IconButton(tooltip: _t('Build it', 'ابنها'), icon: Icon(Icons.arrow_upward_rounded, color: brand.copper), onPressed: _send),
              ],
            ]),
          ),
        ),
      );
}
