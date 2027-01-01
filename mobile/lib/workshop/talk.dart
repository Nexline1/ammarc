// "Tell me what to build": he types or says it, and the pieces arrive on the table one by one. A follow-up
// ("make the pipe longer", "add a valve") changes what was just built. The planning is /api/sketch, the same as
// building from a photo or a description.
import 'dart:convert';

import 'package:flutter/material.dart';

import '../api.dart' show ApiError;
import '../brand.dart' as brand;
import '../mic.dart';
import '../state.dart';

const _lists = ['walls', 'blocks', 'pipes', 'parts'];

Set<String> _known(Map<String, dynamic>? m, String l) => {for (final p in m?[l] as List? ?? const []) jsonEncode(p)};

/// How many steps [m] arrives in: all the walls together (their corners depend on each other), then each piece that
/// wasn't in [old] already.
int stepsOf(Map<String, dynamic> m, [Map<String, dynamic>? old]) {
  var n = 0;
  for (final l in _lists) {
    final was = _known(old, l), fresh = (m[l] as List? ?? const []).where((p) => !was.contains(jsonEncode(p))).length;
    n += l == 'walls' ? fresh.clamp(0, 1) : fresh;
  }
  return n;
}

/// [m] as far as step [n]; what was in [old] stands from the start.
Map<String, dynamic> firstOf(Map<String, dynamic> m, int n, [Map<String, dynamic>? old]) {
  final out = {...m};
  var left = n;
  for (final l in _lists) {
    final was = _known(old, l), all = m[l] as List? ?? const [];
    if (l == 'walls') {
      if (all.any((p) => !was.contains(jsonEncode(p)))) out[l] = left-- > 0 ? all : const [];
    } else {
      out[l] = [for (final p in all) if (was.contains(jsonEncode(p)) || left-- > 0) p];
    }
  }
  if (n < stepsOf(m, old) && m['roof'] != old?['roof']) out['roof'] = 'none'; // a new roof goes on last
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
                    hintText: _busy ? _t('Thinking it through…', 'أفكر فيها…') : Mic.i.on ? _t('Listening…', 'أسمعك…') : _t('Tell me what to build', 'قول لي شنو أبني'),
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

/// Why a build failed, in his words. Only a real connection problem is called one; the reason itself is shown too,
/// so a screenshot says what went wrong.
String whyNot(Object e, bool ar) {
  final m = e is ApiError ? e.message : 'offline';
  if (m == 'offline') return ar ? 'ما في اتصال. تأكد من النت وجرّب مرة ثانية.' : 'No connection. Check the internet and try again.';
  if (m.startsWith('Daily')) return ar ? 'وصلت حد اليوم. يرجع من جديد الساعة ٣ الفجر.' : "You've reached today's limit. It starts again at 3 am.";
  final short = m.length > 90 ? '${m.substring(0, 90)}…' : m;
  return ar ? 'ما قدرت أبنيها. جرّبها بخطوات أصغر. ($short)' : "Couldn't build it. Try it in smaller steps. ($short)";
}
