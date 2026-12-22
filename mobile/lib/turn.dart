// One sentence -> Claude's plan -> masked render with paste-back -> new version -> background check.
// A port of src/turn.ts: same requests, same masks, same rules.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'models.dart';
import 'raster.dart';
import 'state.dart';

final _ar = RegExp(r'[؀-ۿ]');
AppState get _s => AppState.i;

/// Start a fresh base image (photo or blank board) as the idea's first version.
Future<ui.Image> _fit1024(ui.Image img) {
  final s = math.min(1.0, 1024 / math.max(img.width, img.height));
  return scaled(img, (img.width * s).round(), (img.height * s).round());
}

/// "Put same this in the box": the photo he sent just before a newer one is the object to copy, not a picture to edit.
/// The newest earlier photo of his (in the last 6 messages) that isn't the picture being edited.
Future<List<ui.Image>> _refPhotos() async {
  final p = _s.project;
  if (p == null) return [];
  // The original photo under the current picture is what's being edited, never a reference.
  final root = p.path.firstOrNull;
  final recent = p.messages.sublist(math.max(0, p.messages.length - 6));
  for (final m in recent.reversed) {
    if (m.role != 'user' || m.version == null || m.version == p.current || m.version == root?.id) continue;
    final v = p.versions.where((x) => x.id == m.version && x.parent == null && x.note != 'blank').firstOrNull;
    if (v != null) return [await loadImage(Api.i.fileUrl(v.file))];
  }
  return [];
}

Future<void> newBase(Uint8List png, String note, {bool announce = true}) async {
  _s.project ??= _s.newProject();
  final prev = _s.busy;
  _s.update(() => _s.busy = _s.t('saving'));
  try {
    final file = await Api.i.upload(png);
    final v = Version(id: uid(), file: file, note: note, parent: null, at: DateTime.now().millisecondsSinceEpoch);
    _s.edit((p) {
      p.versions.add(v);
      p.current = v.id;
      p.scene = Scene();
    });
    // His photo appears in the conversation; an empty board never does (it looked like a broken picture).
    if (announce && note != 'blank') _s.addMessage('user', '', version: v.id);
  } finally {
    _s.update(() => _s.busy = prev);
  }
}

Future<ui.Image> currentBase() async {
  final v = _s.project?.version;
  if (v == null) throw StateError('No picture yet.');
  return loadImage(Api.i.fileUrl(v.file));
}

/// The check found a problem and the fix is already running: no second automatic fix on top of that one.
bool _autoFixing = false;

/// What he drew on a blank page becomes a picture of its own, in the chat: the AI and the image model then both see
/// the drawing itself, and he can go back to it. (Drawn on a photo, the lines go along on top of the photo instead.)
Future<void> _keepDrawing() async {
  final p = _s.project, sc = p?.scene;
  if (p == null || sc == null || p.version?.note != 'blank' || sc.elements.isNotEmpty || !sc.marks.any((m) => m.type == 'sketch')) return;
  try {
    await newBase(await png(await compose(await currentBase(), sc, marks: 'all')), 'sketch');
  } catch (_) {/* not saved: it still goes along as lines on the page */}
}

/// [shown] is what his bubble says when the sentence sent is longer (a tap like "Make it real").
Future<void> runTurn(String sentence, {String? shown, bool autoFix = false}) async {
  sentence = sentence.trim();
  if (sentence.isEmpty || _s.busy != null) return;
  final answer = RegExp(r'^__(go|change):(\w+)$').firstMatch(sentence);
  if (answer != null) return _answer(answer.group(1)!, answer.group(2)!);
  _s.project ??= _s.newProject();
  final lang = _ar.hasMatch(sentence) ? 'ar' : 'en';
  final pid = _s.project!.id;
  bool here() => _s.project?.id == pid;
  void reply(String text, {List<Chip2>? chips, String? rule, String? fix}) {
    if (here()) _s.addMessage('agent', text, chips: chips, rule: rule, fix: fix);
  }

  _s.update(() {
    _s.busy = _s.t('thinking'); // claim the turn now, so a double tap can't send twice
    _s.hint = _s.awaiting = _s.selected = null;
    _s.draft = '';
  });
  await _keepDrawing();
  _s.addMessage('user', shown ?? sentence);
  if (RegExp(r'^(Untitled idea|New idea|فكرة جديدة)$').hasMatch(_s.project!.name)) _s.edit((p) => p.name = (shown ?? sentence).substring(0, math.min(48, (shown ?? sentence).length)), undoable: false);
  _autoFixing = autoFix;
  try {
    if (_s.project!.current == null) await newBase(await blankBoard('1:1'), 'blank', announce: false);
    final project = _s.project!;
    final scene = Scene.fromJson(project.scene.toJson()); // the exact scene Claude plans on is the scene that gets rendered
    // The size labels Ammarc drew itself ("+10 cm") are for him, not marks of his: Claude never sees them as M1, M2.
    scene.marks.removeWhere((m) => m.uid.startsWith('auto'));
    scene.drawing = project.version!.note == 'sketch';
    final base = await currentBase();
    final w = base.width, h = base.height;
    final empty = project.version!.note == 'blank' && scene.elements.isEmpty && scene.marks.isEmpty;
    final overlay = await compose(base, scene, marks: 'all', tags: true);
    final first = project.messages.where((m) => m.role == 'user' && m.text.trim().isNotEmpty).firstOrNull;
    final history = [
      // How the idea started (its purpose), even when that is older than the last few messages.
      if (first != null && project.messages.length > 10) {'role': 'user', 'text': '(how this idea started) ${first.text.substring(0, math.min(600, first.text.length))}'},
      for (final m in project.messages.sublist(math.max(0, project.messages.length - 9), project.messages.length - 1))
        {'role': m.role, 'text': m.text.isEmpty && m.version != null ? (m.role == 'user' ? '(sent a photo)' : '(showed a picture)') : m.text.substring(0, math.min(1000, m.text.length))}
    ];
    // The memory: how it started, the picture before this one, what each step changed or missed, what he accepted.
    final path = project.path, now = path.last;
    final before = path.length > 2 ? path[path.length - 2] : null; // the first picture is sent as the first
    Future<String?> old(Version? v) async => v == null || v.note == 'blank' ? null : await forClaude(await loadImage(Api.i.fileUrl(v.file)), max: 768);
    String cut(String? s, int n) => (s ?? '').substring(0, math.min(n, (s ?? '').length));
    final res = await Api.i.job('turn', {
      'kind': now.parent != null ? 'made' : const {'blank', 'sketch', 'workshop'}.contains(now.note) ? now.note : 'photo',
      'trail': [for (final v in path.skip(math.max(0, path.length - 12))) {'asked': v.parent == null ? '' : cut(v.note, 300), 'did': cut(v.did, 600), 'missed': cut(v.missed, 400)}],
      'design': now.design ?? const [],
      'first': path.length > 1 ? await old(path.first) : null,
      'previous': await old(before),
      'sentence': sentence, 'lang': lang, 'w': w, 'h': h, 'scene': scene.toJson(), 'history': history,
      'instructions': _s.folderNotes[project.folder] ?? '', // the project's standing instructions, if it's in one
      'base': empty ? null : await forClaude(base, max: 1536), // small bolts and thin pencil lines have to be readable
      'refs': [for (final r in await _refPhotos()) await forClaude(r)],
      'overlay': empty ? null : await forClaude(overlay, max: 1536),
    }) as Map<String, dynamic>;
    if (!here()) return;
    final plan = res['plan'] as Map<String, dynamic>;
    // "I'll … Go?": only when the planner says a wrong picture is likely (a size, see-through, an unclear target);
    // clear edits just draw. Not right after he answered "This one?".
    final drawing = plan['action'] == 'edit' || plan['action'] == 'generate';
    final confirm = drawing && !autoFix && !_justAnswered && plan['confirm'] == true;
    _justAnswered = false;
    // A question's choices read short (the choice), a guess's alternative reads as the alternative itself.
    final asking = plan['action'] == 'reply';
    final assumptions = [for (final a in plan['assumptions'] as List) Chip2(asking && (a['text'] as String).isNotEmpty ? a['text'] as String : a['alt'] as String, a['alt'] as String)];
    final rule = plan['rule_suggestion'] as String? ?? '';
    // A correction is learned on the server straight away (res['learned']); he only hears that it was.
    final learned = res['learned'] == true;
    final key = confirm ? uid().replaceAll('-', '') : '';
    final ar = _s.lang == 'ar';
    final chips = [
      if (confirm) ...[Chip2(ar ? 'يلا، ارسم' : 'Go', '__go:$key'), Chip2(ar ? 'غيّر' : 'Change', '__change:$key')],
      ...assumptions,
    ];
    reply((plan['reply'] as String?)?.isNotEmpty == true ? plan['reply'] as String : '…', chips: chips.isEmpty ? null : chips, rule: rule.isEmpty || learned ? null : rule);
    if (learned) _s.say(_s.t('ruleLearned'));

    switch (plan['action']) {
      case 'reply':
        final guess = _boxes(plan);
        if (guess.isNotEmpty) {
          // "This one?": his picture with Claude's best guess outlined, before anything is drawn.
          _s.update(() => _s.busy = _s.t('thinking'));
          final peek = await Api.i.upload(await png(await outlined(base, guess)));
          if (here()) _s.edit((p) => p.messages.lastWhere((m) => m.role == 'agent').peek = peek, undoable: false); // on the question itself
        }
        if (guess.isNotEmpty) _justAnswered = true; // his "Yes" to "This one?" goes straight to drawing
        // A reply stays in the chat. It used to open the sketch page whenever nothing was marked, so every plain
        // chat answer ("hey") threw him into sketching. If Claude asks where, he taps Mark himself.
        return;
      case 'make_part':
        _s.update(() => _s.busy = _s.t('rendering'));
        await Api.i.post('/api/part', {'plan': plan, if (!empty) 'photo': await dataUrl(await _fit1024(base))}); // from his photo, not from its name
        reply(_s.t('partMade'));
        return;
    }
    if (confirm) {
      final guess = _boxes(plan);
      if (guess.isNotEmpty) {
        final peek = await Api.i.upload(await png(await outlined(base, guess)));
        if (here()) _s.edit((p) => p.messages.lastWhere((m) => m.role == 'agent').peek = peek, undoable: false);
      }
      _waiting[key] = (sentence: sentence, plan: plan, lang: lang, scene: scene, base: base, pid: pid, at: _s.project!.current);
      return; // nothing is drawn until he taps Go
    }
    await _render(sentence, plan, lang, scene, base, reply, here);
  } catch (e) {
    await (await SharedPreferences.getInstance()).remove(_pendingKey);
    reply(friendlyError(e));
  } finally {
    _s.update(() {
      _s.busy = null;
      _s.preview = null;
    });
  }
}

/// "5 cm wider than the tube" → "+5 cm"; "make it 80 cm" → "80 cm"; no figure → null.
String? sizeLabel(String s) {
  s = s.replaceAllMapped(RegExp('[٠-٩]'), (d) => '${d[0]!.codeUnitAt(0) - 0x660}'); // ٥ → 5
  final m = RegExp(r'(\d+(?:[.,]\d+)?)\s*(cm|mm|m\b|سم|ملم|سنتي|متر)', caseSensitive: false).firstMatch(s);
  if (m == null) return null;
  final unit = const {'سم': 'cm', 'سنتي': 'cm', 'ملم': 'mm', 'متر': 'm'}[m.group(2)] ?? m.group(2)!.toLowerCase();
  final more = RegExp(r'wider|bigger|larger|longer|taller|more|أوسع|أكبر|أطول|زيادة', caseSensitive: false).hasMatch(s);
  final less = RegExp(r'narrower|smaller|shorter|less|أضيق|أصغر|أقصر', caseSensitive: false).hasMatch(s);
  return '${more ? '+' : less ? '−' : ''}${m.group(1)} $unit';
}

bool _justAnswered = false;
final _waiting = <String, ({String sentence, Map<String, dynamic> plan, String lang, Scene scene, ui.Image base, String pid, String? at})>{};

/// His answer to "I'll … Go?": Go draws exactly the plan he saw; Change drops it and waits for his words.
Future<void> _answer(String kind, String key) async {
  final w = _waiting.remove(key);
  final ar = _s.lang == 'ar';
  _s.edit((p) {
    for (final m in p.messages.where((m) => m.chips?.any((c) => c.send.endsWith(':$key')) ?? false)) {
      m.chips = m.chips!.where((c) => !c.send.startsWith('__')).toList();
    }
  }, undoable: false);
  final pid = _s.project?.id;
  void reply(String text, {List<Chip2>? chips, String? rule, String? fix}) {
    if (_s.project?.id == pid) _s.addMessage('agent', text, chips: chips, rule: rule, fix: fix);
  }

  // The picture changed since he saw the plan (undo, another edit): drawing it now would use an old base.
  if (w == null || w.pid != pid || w.at != _s.project?.current) return _s.say(ar ? 'أرسل طلبك مرة ثانية.' : 'Please send that again.');
  if (kind == 'change') {
    _s.addMessage('user', ar ? 'غيّر' : 'Change');
    return reply(ar ? 'تمام. قل شنو تبي بالضبط.' : 'OK. Tell me what you want instead.');
  }
  _s.addMessage('user', ar ? 'يلا، ارسم' : 'Go');
  _s.update(() => _s.busy = _s.t('rendering'));
  try {
    await _render(w.sentence, w.plan, w.lang, w.scene, w.base, reply, () => _s.project?.id == pid);
  } catch (e) {
    await (await SharedPreferences.getInstance()).remove(_pendingKey);
    reply(friendlyError(e));
  } finally {
    _s.update(() {
      _s.busy = null;
      _s.preview = null;
    });
  }
}

/// Select tool: he taps a thing on the photo; Claude finds the whole object there and it is outlined, named,
/// and becomes the target of his next sentence. One picked object at a time: a new tap replaces it.
Future<void> pickAt(double x, double y) async {
  if (_s.busy != null) return;
  final ar = _s.lang == 'ar';
  _s.update(() => _s.busy = ar ? 'أدوّر عليه…' : 'Finding it…');
  try {
    final base = await currentBase();
    final r = await Api.i.post('/api/locate', {'image': await forClaude(base), 'x': x / base.width * 100, 'y': y / base.height * 100, 'lang': _s.lang}) as Map;
    if (r['found'] != true) {
      _s.update(() => _s.hint = ar ? 'ما فيه شي هني. اضغط على القطعة نفسها.' : 'Nothing to pick there. Tap on the part itself.');
      return;
    }
    final W = base.width.toDouble(), H = base.height.toDouble();
    double at(String k, double d) => ((r[k] as num).toDouble().clamp(0.0, 100.0)) / 100 * d;
    final x0 = at('x0', W), y0 = at('y0', H), x1 = at('x1', W), y1 = at('y1', H);
    final name = (r['name'] as String?)?.trim() ?? '';
    _s.edit((p) {
      p.scene.marks.removeWhere((m) => m.uid.startsWith('pick'));
      // The object's own outline when Claude traced one (the highlight then covers only it); its box otherwise.
      final outline = [for (final q in (r['outline'] as List? ?? const [])) [((q as List)[0] as num).toDouble().clamp(0.0, 100.0) / 100 * W, (q[1] as num).toDouble().clamp(0.0, 100.0) / 100 * H]];
      final pts = outline.length >= 3 ? [...outline, outline.first] : [[x0, y0], [x1, y0], [x1, y1], [x0, y1], [x0, y0]];
      p.scene.marks.add(Mark(uid: 'pick${uid()}', type: 'pen', points: pts, text: name.isEmpty ? null : name));
    });
    HapticFeedback.lightImpact();
    _s.update(() => _s.hint = ar ? 'اخترت: $name. قل وش تبي تغيّر فيه.' : 'Picked: $name. Now say what to change.');
  } catch (e) {
    _s.oops(e);
  } finally {
    _s.update(() => _s.busy = null);
  }
}

void _askWhere(String sentence) => _s.update(() {
      _s.tool = Tool.brush;
      _s.hint = _s.t('tapWhere');
      _s.awaiting = sentence;
    });

/// What the image model works on: the picture with what he placed and drew, and which part of it may change.
/// Making a picture and picking one up after a restart both go through here, so both come out the same shape.
Future<({ui.Image base, ui.Image composite, Masks? masks, bool nowhere})> _frame(Map<String, dynamic> plan, Scene scene, ui.Image base) async {
  var composite = await compose(base, scene, marks: 'sketch'); // photo + dropped elements + his drawing, no red marks
  final w = base.width, h = base.height, short = math.min(w, h);
  // A new shape (phone wallpaper, banner): the picture goes on a bigger canvas and only the new space is painted.
  final ratio = switch (plan['aspect']) { 'portrait' => 2 / 3, 'landscape' => 3 / 2, 'square' => 1.0, _ => null };
  if (ratio != null && ((w / h) - ratio).abs() > 0.03 && !scene.drawing) {
    final (wide, region) = await extendCanvas(composite, ratio);
    base = (await extendCanvas(base, ratio)).$1;
    return (base: base, composite: wide, masks: buildMasks(region, base.width, base.height, 0, math.max(4, (math.min(base.width, base.height) * 0.02).round())), nowhere: false);
  }
  if (plan['action'] != 'edit' || plan['region'] == 'whole') return (base: base, composite: composite, masks: null, nowhere: false);
  final region = await regionMask(scene, plan['region'] as String, w, h, boxes: _boxes(plan));
  if (region == null) return (base: base, composite: composite, masks: null, nowhere: true);
  final expand = ((math.min(25.0, math.max(0.0, (plan['expand_pct'] as num).toDouble())) / 100) * short).round();
  return (base: base, composite: composite, masks: buildMasks(region, w, h, expand, math.max(4, (short * 0.012).round())), nowhere: false);
}

Future<void> _render(String sentence, Map<String, dynamic> plan, String lang, Scene scene, ui.Image base,
    void Function(String, {List<Chip2>? chips, String? rule, String? fix}) reply, bool Function() here) async {
  final parent = _s.project!.current;
  final f = await _frame(plan, scene, base);
  if (f.nowhere) {
    // An edit with nothing marked would regenerate the whole picture: ask for the spot instead.
    reply(_s.t('tapWhere'));
    _askWhere(sentence);
    return;
  }
  base = f.base;
  final w = base.width, h = base.height, composite = f.composite, masks = f.masks;
  String? mask;

  _s.update(() => _s.busy = _s.t('rendering'));
  final basePx = await rgba(base);
  final (W, H) = apiSize(w, h);
  if (masks != null) mask = await apiMask(masks.paintable, w, h, W, H);
  // Only when Claude says his words point at the earlier photo; otherwise an old photo would leak into unrelated edits.
  final refs = <String>[if (plan['use_ref'] == true) for (final r in await _refPhotos()) await dataUrl(await _fit1024(r))];
  // Back from 3D to real: the site's own photo goes along, so the place looks like his plant again.
  final path = _s.project!.path;
  if (refs.isEmpty && plan['job'] == 'look' && plan['style'] == 'photo' && path.length > 1 && path.last.look == '3d_render' && path.first.note == 'photo') {
    refs.add(await dataUrl(await _fit1024(await loadImage(Api.i.fileUrl(path.first.file)))));
  }
  for (final e in scene.elements.where((e) => e.kind == 'part').take(8 - refs.length)) {
    refs.add(await dataUrl(await _fit1024(await loadImage(Api.i.abs(e.url)))));
  }

  // The picture is made on the server as a job. It's remembered on the phone too, so if the app is closed or
  // reloaded while it's being made, it's picked up and finished on the next open (resumeRender).
  final job = Api.i.newJobId();
  final pending = {'job': job, 'project': _s.project!.id, 'sentence': sentence, 'plan': plan, 'scene': scene.toJson(), 'parent': parent, 'lang': lang};
  await (await SharedPreferences.getInstance()).setString(_pendingKey, jsonEncode(pending));
  // Preview frames are shown as they arrive: blending each one back into the photo cost seconds on a phone, per
  // frame, and was one cause of the lag. Only the final picture is blended in.
  final res = await Api.i.job('render', {'plan': plan, 'scene': scene.toJson(), 'image': await dataUrl(await scaled(composite, W, H)), 'mask': mask, 'refs': refs, 'size': '${W}x$H'}, id: job,
      onPartial: (b64) {
    if (here() && _s.busy != null) _s.update(() => _s.preview = base64Decode(b64));
  }) as Map;
  await _finish(pending, await _pasted(res['b64'] as String, w, h, basePx, masks, plan), base, here, reply);
}

const _pendingKey = 'pendingRender';

List<List<double>> _boxes(Map<String, dynamic> plan) => [
      for (final b in (plan['remove_boxes'] as List? ?? const []))
        [for (final k in ['x0', 'y0', 'x1', 'y1']) ((b as Map)[k] as num).toDouble().clamp(0.0, 100.0)]
    ];

Future<ui.Image> _pasted(String b64, int w, int h, Uint8List basePx, Masks? masks, Map plan) async {
  final result = await scaled(await decode(base64Decode(b64)), w, h);
  final see = (plan['see_through'] as num? ?? 0).toDouble().clamp(0.0, 0.9);
  final mix = see == 0 ? 1.0 : plan['see_through_existing'] == true ? see : 1 - see;
  return masks == null ? result : fromRgba(pasteBack(basePx, await rgba(result), masks.soft, masks.ring, mix), w, h);
}

/// A picture that was still being made when the app closed: wait for it and put it in the chat. Called at start-up.
Future<void> resumeRender() async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(_pendingKey);
  if (raw == null || _s.busy != null) return;
  final pending = jsonDecode(raw) as Map<String, dynamic>;
  if (_s.project?.id != pending['project']) await _s.openId(pending['project'] as String).catchError((_) {});
  final p = _s.project;
  final parent = p?.versions.where((v) => v.id == pending['parent']).firstOrNull;
  if (p == null || p.id != pending['project'] || parent == null) {
    await prefs.remove(_pendingKey);
    return;
  }
  final pid = p.id;
  bool here() => _s.project?.id == pid;
  void reply(String text, {List<Chip2>? chips, String? rule, String? fix}) {
    if (here()) _s.addMessage('agent', text, chips: chips, rule: rule, fix: fix);
  }

  _s.update(() => _s.busy = _s.t('rendering'));
  try {
    final plan = pending['plan'] as Map<String, dynamic>;
    final scene = Scene.fromJson(pending['scene'] as Map<String, dynamic>);
    final base = await loadImage(Api.i.fileUrl(parent.file));
    final f = await _frame(plan, scene, base);
    final w = f.base.width, h = f.base.height;
    final res = await Api.i.poll(pending['job'] as String) as Map;
    await _finish(pending, await _pasted(res['b64'] as String, w, h, await rgba(f.base), f.masks, plan), f.base, here, reply);
  } catch (e) {
    await prefs.remove(_pendingKey);
    reply(friendlyError(e));
  } finally {
    _s.update(() {
      _s.busy = null;
      _s.preview = null;
    });
  }
}

String friendlyError(Object e) => _s.plain(e);

Future<void> _finish(Map<String, dynamic> pending, ui.Image last, ui.Image base, bool Function() here,
    void Function(String, {List<Chip2>? chips, String? rule, String? fix}) reply) async {
  final sentence = pending['sentence'] as String, plan = pending['plan'] as Map<String, dynamic>, lang = pending['lang'] as String;
  final scene = Scene.fromJson(pending['scene'] as Map<String, dynamic>);
  final parent = pending['parent'] as String?;
  final masked = plan['action'] == 'edit' && plan['region'] != 'whole';
  if (!here()) return;

  final finalPng = await png(last);
  _s.update(() {
    _s.preview = finalPng;
    _s.busy = _s.t('saving');
  });
  final file = await Api.i.upload(finalPng);
  await (await SharedPreferences.getInstance()).remove(_pendingKey); // safe on the server now
  if (!here()) return;
  final v = Version(id: uid(), file: file, note: sentence.substring(0, math.min(140, sentence.length)), parent: parent, at: DateTime.now().millisecondsSinceEpoch,
      did: plan['change'] as String?, look: plan['style'] as String?, design: (plan['design'] as List?)?.cast<String>());
  // What was rendered is now part of the picture; dimensions, notes and anything not in the plan's scene stay.
  final used = {...scene.elements.map((e) => e.uid), ...scene.marks.where((m) => m.type != 'dimension' && m.type != 'text').map((m) => m.uid)};
  final keepScale = masked; // a local edit keeps the camera, so the scale still holds
  _s.edit((p) {
    p.versions.add(v);
    p.current = v.id;
    // The reply Claude wrote for this turn now carries the picture it made.
    // (After his "Go" the last message is his, so the picture gets its own bubble below it.)
    final m = p.messages.isNotEmpty && p.messages.last.role == 'agent' ? p.messages.last : Message(id: '', role: 'agent', text: '');
    if (m.id.isEmpty) {
      p.messages.add(Message(id: uid(), role: 'agent', text: '', version: v.id));
    } else {
      m.version = v.id;
    }
    p.scene.elements.removeWhere((e) => used.contains(e.uid));
    p.scene.marks.removeWhere((m) => used.contains(m.uid));
    if (!keepScale) p.scene.pxPerCm = null;
    // The image model can't hold an exact size, so the size he asked for is drawn on as a blue dimension label
    // (shown in exports "with my marks and sizes"); he can drag or delete it like any of his own.
    final size = sizeLabel(sentence);
    final box = _boxes(plan).firstOrNull;
    if (size != null && box != null && masked) {
      final y = (math.min(100.0, box[3] + 3) / 100) * last.height;
      p.scene.marks.removeWhere((m) => m.type == 'dimension' && m.text == size); // asking again doesn't stack labels
      p.scene.marks.add(Mark(uid: 'auto${uid()}', type: 'dimension', points: [[box[0] / 100 * last.width, y], [box[2] / 100 * last.width, y]], text: size));
    }
  });
  _s.update(() => _s.tool = Tool.select);
  _check(sentence, plan, base, last, lang, reply, v.id);
}

Future<void> _check(String sentence, Map<String, dynamic> plan, ui.Image before, ui.Image after, String lang, void Function(String, {List<Chip2>? chips, String? rule, String? fix}) reply, String version) async {
  final pid = _s.project?.id;
  try {
    final c = await Api.i.post('/api/check', {'sentence': sentence, 'plan': plan, 'before': await forClaude(before), 'after': await forClaude(after), 'lang': lang}) as Map;
    if (c['ok'] == true || (c['issue'] as String? ?? '').isEmpty) return;
    // A see-through blend is made after the model, so the check (which compares against the solid plan) can't judge it.
    if ((plan['see_through'] as num? ?? 0) > 0) return;
    // Remembered with the picture, so "again" or a complaint is answered with what was missed, not from scratch.
    if (_s.project?.id == pid) _s.edit((p) => p.versions.where((v) => v.id == version).firstOrNull?.missed = c['issue'] as String, undoable: false);
    final fix = (c['fix'] as String?) ?? '';
    // A visible mistake is fixed once without asking him: he shouldn't have to spot it and ask again.
    // The fixed picture isn't checked a second time; if it's still off, the issue shows with a Fix it button.
    if (fix.isNotEmpty && !_autoFixing) {
      for (var i = 0; i < 100 && _s.busy != null; i++) {
        await Future.delayed(const Duration(milliseconds: 100)); // the turn that made the picture is still closing
      }
      if (_s.busy == null) {
        await runTurn(fix, shown: _s.t('fixingIt'), autoFix: true);
        return;
      }
    }
    reply(c['issue'] as String, fix: fix.isEmpty ? null : fix);
  } catch (_) {/* best effort: never block him on the check */}
}

/// Recognise: which Workshop parts are in the current picture.
Future<Map<String, dynamic>> recogniseParts() async {
  final base = await currentBase();
  final s = math.min(1.0, 1024 / math.max(base.width, base.height));
  final img = await dataUrl(await scaled(base, (base.width * s).round(), (base.height * s).round()));
  return (await Api.i.post('/api/recognise', {'image': img, 'lang': _s.lang})) as Map<String, dynamic>;
}

/// Put a Workshop assembly on the photo as one element: its picture, plus every part and join in words.
Future<void> addWorkshop(Uint8List png, String description, List<double> sizeCm) async {
  if (_s.busy != null) return _s.say(_s.t('waitBusy'));
  if (_s.project?.current == null) await newBase(await blankBoard('1:1'), 'blank');
  final base = await currentBase();
  final w = base.width.toDouble(), h = base.height.toDouble(), short = math.min(w, h);
  final file = await Api.i.upload(png);
  final aspect = sizeCm[0] / sizeCm[1];
  final px = _s.project!.scene.pxPerCm;
  var ew = px != null ? (sizeCm[0] * px).clamp(short * 0.05, w * 0.95) : short * 0.5;
  var eh = ew / aspect;
  if (eh > h * 0.9) (ew, eh) = (h * 0.9 * aspect, h * 0.9);
  final e = SceneElement(
    uid: uid(), kind: 'part', ref: 'workshop', name: _s.t('workshopName'),
    prompt: 'Workshop assembly, exact geometry to keep. $description',
    url: '/files/$file', x: w / 2, y: h / 2, w: ew, h: eh, sizeCm: [sizeCm[0].roundToDouble(), sizeCm[1].roundToDouble()],
  );
  _s.edit((p) => p.scene.elements.add(e));
  _s.update(() {
    _s.selected = e.uid;
    _s.tool = Tool.select;
  });
}

/// Drop a catalog element onto the board, true to scale when he set one.
/// One of his own parts (made from a photo with "make it an element"), placed in the middle of the picture to drag into place.
Future<void> addMyPart(String file, String name) async {
  if (_s.busy != null) return _s.say(_s.t('waitBusy'));
  if (_s.project?.current == null) return _s.say(_s.t('partNeedsPhoto'));
  final base = await currentBase();
  final art = await loadImage(Api.i.fileUrl(file));
  final short = math.min(base.width, base.height).toDouble(), ew = short * 0.3, eh = ew * art.height / art.width;
  final e = SceneElement(uid: uid(), kind: 'part', ref: 'mine', name: name, prompt: name, url: '/files/$file', x: base.width / 2, y: base.height / 2, w: ew, h: eh);
  _s.edit((p) => p.scene.elements.add(e));
  _s.update(() {
    _s.selected = e.uid;
    _s.tool = Tool.select;
  });
}

Future<void> addCatalog(CatalogItem item) async {
  if (_s.busy != null) return _s.say(_s.t('waitBusy'));
  if (_s.project?.current == null) await newBase(await blankBoard('1:1'), 'blank'); // shows in the chat, so the idea isn't empty
  final base = await currentBase();
  final w = base.width.toDouble(), h = base.height.toDouble(), short = math.min(w, h);
  final url = '/elements/${item.id}.svg';
  final art = await loadArt(Api.i.abs(url));
  final aspect = art.size.width / art.size.height;
  final px = _s.project!.scene.pxPerCm;
  double ew, eh;
  if (px != null) {
    ew = (item.size[0] * px).clamp(short * 0.03, short * 0.95);
    eh = ew / aspect;
  } else {
    ew = short * 0.28;
    eh = ew / aspect;
    if (eh > short * 0.5) {
      ew *= (short * 0.5) / eh;
      eh = short * 0.5;
    }
  }
  final e = SceneElement(uid: uid(), kind: 'catalog', ref: item.id, name: item.en, prompt: item.prompt, url: url, x: w / 2, y: h / 2, w: ew, h: eh, hinge: item.hinge, sizeCm: item.size);
  _s.edit((p) => p.scene.elements.add(e));
  _s.update(() {
    _s.selected = e.uid;
    _s.tool = Tool.select;
  });
}
