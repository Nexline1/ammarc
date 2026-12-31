// One app-wide state, like the web app's store: the open idea, undo/redo, the busy stage, autosave.
import 'brand.dart' show darkMode;
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'i18n.dart';
import 'models.dart';
import 'turn.dart' show resumeRender;

enum Tool { select, sketch, brush, pen, point, arrow, text, eraser }

final _rand = math.Random.secure();
String uid([int n = 12]) => List.generate(n, (_) => '0123456789abcdef'[_rand.nextInt(16)]).join();
String uuid() {
  final h = uid(32);
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-4${h.substring(13, 16)}-${'89ab'[_rand.nextInt(4)]}${h.substring(17, 20)}-${h.substring(20)}';
}

class AppState extends ChangeNotifier {
  AppState._();
  static final AppState i = AppState._();

  String lang = 'en';
  bool? authed; // null = still checking
  bool demo = false;
  Project? project;
  List<ProjectSummary> projects = [];
  Map<String, String> folderNotes = {}; // project name → its standing instructions for Claude
  String? busy; // what the app is doing right now, in his language
  Uint8List? preview; // a render streaming in
  Tool tool = Tool.select;
  String? selected; // element or mark uid
  String? hint; // "Tap where" and friends
  String? awaiting; // the sentence to re-send once he taps where
  String draft = '';
  int brushSize = 1; // 0 small, 1 medium, 2 large: a share of the picture's short side
  int ink = 0, inkSize = 1; // the pencil's colour and width (inks, inkShare)
  bool peek = false; // held down: show the picture before this change
  int fitRequest = 0; // bumped by the Fit button; the board re-fits when it changes
  String? toast;
  final List<String> _past = [], _future = [];
  Timer? _save;

  String t(String key) => tr(lang, key);
  bool get canUndo => _past.isNotEmpty && busy == null;
  bool get canRedo => _future.isNotEmpty && busy == null;

  void update([VoidCallback? fn]) {
    fn?.call();
    notifyListeners();
  }

  void say(String text) {
    toast = text;
    notifyListeners();
  }

  /// Night shift: the dark brand theme. Light paper stays the main look.
  Future<void> setDark(bool on) async {
    darkMode = on;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool('dark', on);
  }

  Future<void> setLang(String l) async {
    lang = l;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('lang', l);
  }

  Future<void> boot() async {
    final prefs = await SharedPreferences.getInstance();
    lang = prefs.getString('lang') ?? (PlatformDispatcher.instance.locale.languageCode == 'ar' ? 'ar' : 'en');
    darkMode = prefs.getBool('dark') ?? false;
    await Api.i.init();
    Api.i.onAuth = () => update(() => authed = false);
    // No signal or a server error is not "signed out": keep the opening screen, say so there, and keep trying.
    for (var tries = 0;; tries++) {
      try {
        final st = await Api.i.get('/api/status') as Map;
        demo = st['mock'] == true;
        cloudBackup = st['cloudBackup'] == true;
        signInOn = st['auth'] == true;
        final ok = st['auth'] != true || st['authed'] == true || await _probe();
        if (ok) await openLast(); // before the page shows, so it opens on his idea instead of flashing an empty one
        authed = ok;
        notifyListeners();
        if (ok) resumeRender(); // a picture that was being made when the app closed
        return;
      } on AuthError {
        return update(() => authed = false);
      } catch (_) {
        update(() => stuck = tries > 0);
        await Future.delayed(Duration(seconds: math.min(2 + tries * 2, 10)));
      }
    }
  }

  bool stuck = false; // opening, but the server can't be reached yet

  // Native apps keep their own cookie, which /api/status (a cookie-less check on some platforms) can't see.
  Future<bool> _probe() async {
    try {
      await Api.i.get('/api/projects');
      return true;
    } on AuthError {
      return false;
    }
  }

  bool cloudBackup = false; // the server copies everything to Supabase as it is made
  bool signInOn = false; // the server asks for a password

  Future<void> signOut() async {
    // Finish saving while still signed in (offline: give up after 8 s; the save stays pending and goes on next sign-in).
    await _flush().timeout(Duration(seconds: 8), onTimeout: () {});
    await Api.i.logout();
    authed = false;
    notifyListeners();
  }

  Future<bool> login(String pw) async {
    final ok = await Api.i.login(pw);
    if (ok) {
      authed = true;
      notifyListeners();
      if (_dirty) await _flush(); // a save that was turned away while signed out goes through now, before anything else opens
      await openLast();
      resumeRender();
    }
    return ok;
  }

  Future<void> refreshProjects() async {
    projects = [for (final p in await Api.i.get('/api/projects') as List) ProjectSummary.fromJson(p)];
    try {
      folderNotes = Map<String, String>.from(await Api.i.get('/api/folders') as Map);
    } catch (_) {} // an older server without project instructions
    notifyListeners();
  }

  Future<void> setFolderNotes(String name, String text) async {
    await Api.i.put('/api/folders', {'name': name, 'instructions': text});
    if (text.trim().isEmpty) {
      folderNotes.remove(name);
    } else {
      folderNotes[name] = text;
    }
    notifyListeners();
  }

  Future<void> openLast() async {
    await refreshProjects();
    final last = (await SharedPreferences.getInstance()).getString('project');
    // Only the idea this device had open. A new phone or browser starts on the start screen: falling back to the
    // newest idea would open whatever someone else is working on right now, and two devices editing one idea
    // overwrite each other.
    final id = projects.where((p) => p.id == last).firstOrNull?.id;
    Project? p;
    try {
      if (id != null) p = Project.fromJson(await Api.i.get('/api/projects/$id'));
    } on ApiError {/* that one idea can't be read: the app still opens, on a new one */}
    open(p ?? newProject());
  }

  Project newProject([String? name, String? folder]) => Project(id: uuid(), name: name ?? t('untitled'), folder: folder, updatedAt: DateTime.now().millisecondsSinceEpoch);

  /// Put an idea in a project (folder), or take it out with null. The open idea changes in place so its next
  /// autosave doesn't put it back.
  Future<void> moveTo(String id, String? folder) => change(id, (p) => p.folder = folder);

  /// Rename, pin or move an idea from the list, open or not.
  Future<void> change(String id, void Function(Project p) fn) async {
    if (project?.id == id) {
      edit(fn, undoable: false);
      await _flush();
    } else {
      final p = Project.fromJson(await Api.i.get('/api/projects/$id'));
      fn(p);
      await Api.i.put('/api/projects/$id', p.toJson());
    }
    await refreshProjects();
  }

  /// A deleted idea leaves the list at once; the server keeps it in the recycle bin (Settings) for 30 days.
  Future<void> deleteIdea(String id) async {
    if (project?.id == id) {
      if (busy != null) return say(t('waitBusy'));
      open(newProject()); // the open idea would save itself straight back
    }
    projects.removeWhere((p) => p.id == id);
    notifyListeners();
    try {
      await Api.i.delete('/api/projects/$id');
    } catch (e) {
      oops(e);
    }
  }

  Future<void> openId(String id) async => open(Project.fromJson(await Api.i.get('/api/projects/$id')));

  void open(Project p) {
    if (busy != null) return say(t('waitBusy'));
    _flush();
    project = p;
    _past.clear();
    _future.clear();
    selected = hint = awaiting = null;
    preview = null;
    tool = Tool.select;
    notifyListeners();
    SharedPreferences.getInstance().then((s) => s.setString('project', p.id));
  }

  /// Change the open idea. Undoable edits snapshot it first; everything autosaves.
  void edit(void Function(Project p) fn, {bool undoable = true}) {
    final p = project;
    if (p == null) return;
    if (undoable) {
      _past.add(_snap(p));
      if (_past.length > 60) _past.removeAt(0);
      _future.clear();
    }
    fn(p);
    p.updatedAt = DateTime.now().millisecondsSinceEpoch;
    notifyListeners();
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 700), _flush);
  }

  // Undo snapshots leave the chat and the pictures out: undo moves back to an earlier picture and scene, but a
  // picture once in the chat stays in the chat (undo used to drop it from the list, and it vanished from the chat).
  String _snap(Project p) => jsonEncode(p.toJson()
    ..remove('messages')
    ..remove('versions'));
  void _restore(String s) {
    final old = project!;
    project = Project.fromJson({
      ...jsonDecode(s) as Map<String, dynamic>,
      'messages': [for (final m in old.messages) m.toJson()],
      'versions': [for (final v in old.versions) v.toJson()],
    });
    edit((_) {}, undoable: false); // notify + autosave
  }

  void undo() {
    if (!canUndo) return;
    _future.insert(0, _snap(project!));
    _restore(_past.removeLast());
    selected = null;
  }

  void redo() {
    if (!canRedo) return;
    _past.add(_snap(project!));
    _restore(_future.removeAt(0));
    selected = null;
  }

  // One save at a time, newest last: two saves racing could land out of order and the older one (without the
  // newest picture) would win. A save that fails because the phone is offline or in the background stays pending
  // and quietly goes again on the next change, on return to the app, or after a short wait; no message for that.
  Future<void>? _saving;
  bool _dirty = false;
  Future<void> _flush() async {
    _save?.cancel();
    _save = null;
    final p = project;
    if (p == null || (p.versions.isEmpty && p.messages.isEmpty)) return; // an empty idea isn't worth a file
    _dirty = true;
    if (_saving != null) return; // the running save picks this up when it finishes
    _saving = () async {
      var fails = 0;
      while (_dirty) {
        _dirty = false;
        final snap = project;
        if (snap == null || (snap.versions.isEmpty && snap.messages.isEmpty)) break;
        try {
          await Api.i.put('/api/projects/${snap.id}', snap.toJson());
          fails = 0;
        } on AuthError {
          _dirty = true;
          break;
        } catch (e) {
          _dirty = true;
          if (++fails == 6) say(t('saveFailed')); // only after about a minute of trying, and only once
          await Future.delayed(Duration(seconds: fails < 4 ? 2 * fails : 10));
        }
      }
    }();
    try {
      await _saving;
    } finally {
      _saving = null;
    }
  }

  /// The app is going to the background: save now (the 700 ms autosave might not get to run).
  /// Plain words for what went wrong; never raw technical text. A dropped connection (the app was in the background,
  /// no signal) says so in one line; the daily cap explains itself.
  String plain(Object e) {
    final m = '$e';
    if (e is AuthError) return t('errAuth');
    if (m == 'gone') return t('errGone');
    if (m.contains('limit')) return m;
    if (m == 'offline' || RegExp(r'ClientException|XMLHttpRequest|SocketException|Failed host lookup|Connection', caseSensitive: false).hasMatch(m)) return t('errOffline');
    return t('errRetry');
  }

  void oops(Object e) => say(plain(e));

  /// What the app's outer shell depends on; notifies only when one of them really changes.
  final shell = ValueNotifier<(bool?, String, bool)>((null, 'en', false));
  @override
  void notifyListeners() {
    super.notifyListeners();
    shell.value = (authed, lang, darkMode);
  }

  void paused() => _flush();
  void resumed() {
    if (_dirty) _flush();
  }

  void addMessage(String role, String text, {List<Chip2>? chips, String? rule, String? fix, String? version, String? peek}) => edit((p) {
        p.messages.add(Message(id: uid(), role: role, text: text, chips: chips, rule: rule, fix: fix, version: version, peek: peek));
        if (p.messages.length > 200) p.messages.removeAt(0);
      }, undoable: false);

  void removeItem(String id) => edit((p) {
        p.scene.elements.removeWhere((e) => e.uid == id);
        p.scene.marks.removeWhere((m) => m.uid == id);
        if (selected == id) selected = null;
      });
}
