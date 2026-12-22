// The same contract as shared/types.ts on the server. Plans stay raw JSON: the app only reads a few fields
// and passes the rest straight back to /api/render.
typedef Json = Map<String, dynamic>;
typedef Pt = List<double>; // [x, y] in base-image pixels

List<Pt> _pts(List l) => [for (final p in l) [(p[0] as num).toDouble(), (p[1] as num).toDouble()]];

class SceneElement {
  SceneElement({required this.uid, required this.kind, required this.ref, required this.name, required this.prompt, required this.x, required this.y, required this.w, required this.h, this.rotation = 0, this.flipX = false, this.hinge, this.sizeCm, this.quad, required this.url});
  final String uid, kind, ref, name, prompt, url;
  double x, y, w, h, rotation;
  bool flipX;
  String? hinge;
  List<double>? sizeCm;
  // Fitted to perspective: the picture's four corners (TL, TR, BR, BL) in the element's own box, -0.5…0.5.
  List<Pt>? quad;

  factory SceneElement.fromJson(Json j) => SceneElement(
        uid: j['uid'], kind: j['kind'], ref: j['ref'], name: j['name'], prompt: j['prompt'], url: j['url'],
        x: (j['x'] as num).toDouble(), y: (j['y'] as num).toDouble(), w: (j['w'] as num).toDouble(), h: (j['h'] as num).toDouble(),
        rotation: (j['rotation'] as num).toDouble(), flipX: j['flipX'] as bool, hinge: j['hinge'],
        sizeCm: j['sizeCm'] == null ? null : [for (final v in j['sizeCm']) (v as num).toDouble()],
        quad: j['quad'] == null ? null : _pts(j['quad']),
      );
  Json toJson() => {'uid': uid, 'kind': kind, 'ref': ref, 'name': name, 'prompt': prompt, 'x': x, 'y': y, 'w': w, 'h': h, 'rotation': rotation, 'flipX': flipX, 'hinge': hinge, 'sizeCm': sizeCm, if (quad != null) 'quad': quad, 'url': url};
}

class Mark {
  Mark({required this.uid, required this.type, required this.points, this.text, this.width, this.color});
  final String uid, type; // pen | point | arrow | dimension | text | erase | sketch (a line he drew of the thing itself)
  final List<Pt> points;
  String? text;
  final double? width; // pen: a brush stroke this thick paints an area; sketch: the pencil's width
  final String? color; // sketch only: a name from inks
  factory Mark.fromJson(Json j) => Mark(uid: j['uid'], type: j['type'], points: _pts(j['points']), text: j['text'], width: (j['width'] as num?)?.toDouble(), color: j['color']);
  Json toJson() => {'uid': uid, 'type': type, 'points': points, if (text != null) 'text': text, if (width != null) 'width': width, if (color != null) 'color': color};
}

class Scene {
  Scene({List<SceneElement>? elements, List<Mark>? marks, this.pxPerCm, this.drawing = false}) : elements = elements ?? [], marks = marks ?? [];
  final List<SceneElement> elements;
  final List<Mark> marks;
  double? pxPerCm;
  bool drawing; // sent with a request: the picture itself is his hand drawing, not a photo
  factory Scene.fromJson(Json j) => Scene(
        elements: [for (final e in j['elements'] as List) SceneElement.fromJson(e)],
        marks: [for (final m in j['marks'] as List) Mark.fromJson(m)],
        pxPerCm: (j['scale']?['pxPerCm'] as num?)?.toDouble(),
        drawing: j['drawing'] == true,
      );
  Json toJson() => {'elements': [for (final e in elements) e.toJson()], 'marks': [for (final m in marks) m.toJson()], if (pxPerCm != null) 'scale': {'pxPerCm': pxPerCm}, if (drawing) 'drawing': true};
}

class Version {
  Version({required this.id, required this.file, required this.note, this.parent, required this.at, this.did, this.missed, this.look, this.design});
  final String id, file, note;
  final String? parent;
  final int at;
  // The memory of the idea. It sits on the picture, so going back to an earlier one brings back what was true then.
  final String? did, look; // what this picture changed; its style (photo, 3d_render, drawing)
  String? missed; // what the check found wrong with it
  final List<String>? design; // everything he has accepted up to here
  factory Version.fromJson(Json j) => Version(id: j['id'], file: j['file'], note: j['note'], parent: j['parent'], at: (j['at'] as num).toInt(),
      did: j['did'], missed: j['missed'], look: j['look'], design: (j['design'] as List?)?.cast<String>());
  Json toJson() => {'id': id, 'file': file, 'note': note, 'parent': parent, 'at': at,
      if (did != null) 'did': did, if (missed != null) 'missed': missed, if (look != null) 'look': look, if (design != null) 'design': design};
}

class Chip2 {
  Chip2(this.label, this.send);
  final String label, send;
}

class Message {
  Message({required this.id, required this.role, required this.text, this.chips, this.rule, this.fix, this.version, this.peek});
  final String id, role, text;
  List<Chip2>? chips; // cleared once a Go / Change is answered
  final String? rule, fix;
  String? peek; // a picture shown with a question ("This one?"): not a version of the idea
  String? version; // the picture this message shows in the chat
  factory Message.fromJson(Json j) => Message(
        id: j['id'], role: j['role'], text: j['text'], rule: j['rule'], fix: j['fix'], version: j['version'], peek: j['peek'],
        chips: j['chips'] == null ? null : [for (final c in j['chips']) Chip2(c['label'], c['send'])],
      );
  Json toJson() => {
        'id': id, 'role': role, 'text': text,
        if (chips != null) 'chips': [for (final c in chips!) {'label': c.label, 'send': c.send}],
        if (rule != null) 'rule': rule, if (fix != null) 'fix': fix, if (version != null) 'version': version, if (peek != null) 'peek': peek,
      };
}

class Project {
  Project({required this.id, required this.name, required this.updatedAt, List<Version>? versions, this.current, Scene? scene, List<Message>? messages, this.pitch, this.folder, this.pinned = false})
      : versions = versions ?? [], scene = scene ?? Scene(), messages = messages ?? [];
  final String id;
  String name;
  String? folder; // the project it sits in (Projects page), null = loose idea
  bool pinned; // stays at the top of the list
  int updatedAt;
  final List<Version> versions;
  String? current;
  Scene scene;
  final List<Message> messages;

  /// Back to just before message [id]: it and everything after it leave the chat, and the picture he is editing is
  /// the one it was then. The later pictures stay in the file, only out of the chat.
  void rewindTo(String id) {
    final i = messages.indexWhere((m) => m.id == id);
    if (i < 0) return;
    final next = messages.skip(i + 1).where((m) => m.version != null).firstOrNull;
    if (next != null) {
      final was = current;
      // A picture Ammarc made knows what it was made from; a photo he sent replaced whatever the chat showed last.
      current = next.role == 'agent'
          ? versions.where((v) => v.id == next.version).firstOrNull?.parent
          : messages.take(i).where((m) => m.version != null).lastOrNull?.version;
      if (current != was) scene.marks.removeWhere((m) => m.type != 'dimension' && m.type != 'text'); // they were for the other picture
    }
    messages.removeRange(i, messages.length);
  }
  Json? pitch; // kept as-is so the web app's proposal deck still finds it

  Version? get version => versions.where((v) => v.id == current).firstOrNull;

  /// The pictures that led to the current one, first to last. Pictures he went back from are not on it.
  List<Version> get path {
    final out = <Version>[];
    for (var v = version; v != null && !out.contains(v);) {
      out.insert(0, v);
      final up = v.parent;
      v = versions.where((x) => x.id == up).firstOrNull;
    }
    return out;
  }
  factory Project.fromJson(Json j) => Project(
        id: j['id'], name: j['name'], updatedAt: (j['updatedAt'] as num).toInt(), current: j['current'],
        versions: [for (final v in j['versions'] as List) Version.fromJson(v)],
        scene: Scene.fromJson(j['scene']),
        messages: [for (final m in j['messages'] as List) Message.fromJson(m)],
        pitch: j['pitch'], folder: j['folder'], pinned: j['pinned'] == true,
      );
  Json toJson() => {
        'id': id, 'name': name, 'updatedAt': updatedAt, 'current': current,
        'versions': [for (final v in versions) v.toJson()], 'scene': scene.toJson(),
        'messages': [for (final m in messages) m.toJson()], if (pitch != null) 'pitch': pitch, if (folder != null) 'folder': folder, if (pinned) 'pinned': true,
      };
  Project copy() => Project.fromJson(toJson());
}

class ProjectSummary {
  ProjectSummary(this.id, this.name, this.updatedAt, this.thumb, [this.folder, this.pinned = false]);
  final String id, name;
  final int updatedAt;
  final String? thumb, folder;
  final bool pinned;
  factory ProjectSummary.fromJson(Json j) => ProjectSummary(j['id'], j['name'], (j['updatedAt'] as num).toInt(), j['thumb'], j['folder'], j['pinned'] == true);
}

class CatalogItem {
  CatalogItem(this.id, this.cat, this.en, this.ar, this.syn, this.size, this.hinge, this.prompt);
  final String id, cat, en, ar, prompt;
  final List<String> syn;
  final List<double> size;
  final String? hinge;
  factory CatalogItem.fromJson(Json j) => CatalogItem(j['id'], j['cat'], j['en'], j['ar'], [for (final s in j['syn']) s as String], [for (final v in j['size']) (v as num).toDouble()], j['hinge'], j['prompt']);
}
