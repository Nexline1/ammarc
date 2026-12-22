// Projects, like ChatGPT's: named folders that hold his ideas ("K5 FTA suction pipe", "Blower room"). An idea's
// project is just a name on the idea (Project.folder), so a project lives as long as one idea is in it; a new
// project with nothing in it yet is remembered on this device until its first idea is saved.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'brand.dart';
import 'models.dart';
import 'state.dart';

AppState get _s => AppState.i;
String _t(String en, String ar) => _s.lang == 'ar' ? ar : en;
const _emptyKey = 'projects.empty';

const _monEn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _monAr = ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'];
String _date(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms), now = DateTime.now();
  final m = (_s.lang == 'ar' ? _monAr : _monEn)[d.month - 1];
  final day = _s.lang == 'ar' ? '${d.day} $m' : '$m ${d.day}';
  return d.year == now.year ? day : '$day, ${d.year}';
}

/// Every project name, newest activity first, with its ideas. Empty new projects (this device) come first.
Future<List<(String, List<ProjectSummary>)>> _projects() async {
  final by = <String, List<ProjectSummary>>{};
  for (final p in _s.projects) {
    if (p.folder != null) (by[p.folder!] ??= []).add(p);
  }
  final prefs = await SharedPreferences.getInstance();
  final empty = (prefs.getStringList(_emptyKey) ?? []).where((n) => !by.containsKey(n)).toList();
  prefs.setStringList(_emptyKey, empty); // ones that got an idea are real now
  final full = by.entries.toList()..sort((a, b) => b.value.first.updatedAt.compareTo(a.value.first.updatedAt));
  return [for (final n in empty.reversed) (n, <ProjectSummary>[]), for (final e in full) (e.key, e.value)];
}

Future<String?> askName(BuildContext context, {String? current, String? title}) {
  final c = TextEditingController(text: current);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title ?? (current == null ? _t('New project', 'مشروع جديد') : _t('Rename project', 'غيّر اسم المشروع'))),
      content: TextField(
        controller: c, autofocus: true, maxLength: 80, textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: _t('e.g. K5 FTA suction pipe', 'مثلاً أنبوب شفط K5 FTA')),
        onSubmitted: (v) => Navigator.pop(d, v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: Text(_t('Cancel', 'إلغاء'))),
        FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: Text(_t('Save', 'حفظ'))),
      ],
    ),
  ).then((v) => v == null || v.isEmpty ? null : v);
}

Future<void> _remember(String name) async {
  final prefs = await SharedPreferences.getInstance();
  prefs.setStringList(_emptyKey, {...prefs.getStringList(_emptyKey) ?? [], name}.toList());
}

/// The project's newest picture as its cover (a folder icon while it has none).
Widget _folderIcon([String? thumb]) => ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: 56, height: 56,
        color: paperDeep,
        child: thumb == null
            ? Icon(Icons.folder_outlined, color: graphite, size: 24)
            : Image.network(Api.i.fileUrl(thumb), headers: Api.i.imageHeaders, fit: BoxFit.cover, cacheWidth: 168, errorBuilder: (c, e, s) => Icon(Icons.folder_outlined, color: graphite, size: 24)),
      ),
    );

/// The list of projects, with search and +.
class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key});
  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  final _q = TextEditingController();
  List<(String, List<ProjectSummary>)> _all = [];

  @override
  void initState() {
    super.initState();
    _load();
    _s.refreshProjects().then((_) => _load()).catchError((_) {});
  }

  Future<void> _load() async {
    final all = await _projects();
    if (mounted) setState(() => _all = all);
  }

  Future<void> _new() async {
    final name = await askName(context);
    if (name == null || !mounted) return;
    if (!_all.any((p) => p.$1 == name)) await _remember(name);
    await _load();
    if (mounted) await Navigator.push(context, MaterialPageRoute(builder: (_) => ProjectPage(name)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    // Search finds a project by its own name or by the name of any idea inside it.
    final shown = q.isEmpty ? _all : _all.where((p) => p.$1.toLowerCase().contains(q) || p.$2.any((i) => i.name.toLowerCase().contains(q))).toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(_t('Projects', 'المشاريع'), style: TextStyle(fontWeight: FontWeight.w600)),
        centerTitle: true,
        actions: [IconButton(tooltip: _t('New project', 'مشروع جديد'), icon: Icon(Icons.add_rounded), onPressed: _new)],
      ),
      body: Column(children: [
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      q.isNotEmpty ? _t('Nothing matches.', 'ما في شي يطابق.') : _t('No projects yet. Tap + to make one, then put ideas in it.', 'ما في مشاريع للحين. اضغط + وسوّ واحد، وحط فيه أفكارك.'),
                      textAlign: TextAlign.center, style: TextStyle(color: graphiteSoft),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  itemCount: shown.length,
                  itemBuilder: (c, i) {
                    final (name, ideas) = shown[i];
                    return Container(
                      margin: EdgeInsets.fromLTRB(12, 4, 12, 4),
                      decoration: BoxDecoration(color: paperRaised, borderRadius: BorderRadius.circular(18), border: Border.all(color: paperLine)),
                      child: ListTile(
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      leading: _folderIcon(ideas.where((x) => x.thumb != null).firstOrNull?.thumb),
                      trailing: Icon(Icons.chevron_right_rounded, color: graphiteSoft),
                      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: display(17, weight: 600)),
                      subtitle: Text(ideas.isEmpty ? _t('Empty', 'فاضي') : '${_date(ideas.first.updatedAt)} · ${ideas.length} ${_t(ideas.length == 1 ? 'idea' : 'ideas', 'فكرة')}', style: TextStyle(color: graphiteSoft)),
                      onTap: () async {
                        await Navigator.push(context, MaterialPageRoute(builder: (_) => ProjectPage(name)));
                        _load();
                      },
                    ));
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: TextField(
              controller: _q,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: _t('Search', 'ابحث'),
                prefixIcon: Icon(Icons.search_rounded),
                filled: true, fillColor: paperDeep,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// One project: its ideas, newest first, and a new idea that starts inside it.
class ProjectPage extends StatefulWidget {
  const ProjectPage(this.name, {super.key});
  final String name;
  @override
  State<ProjectPage> createState() => _ProjectPageState();
}

class _ProjectPageState extends State<ProjectPage> {
  late String name = widget.name;
  List<ProjectSummary> get ideas => _s.projects.where((p) => p.folder == name).toList();

  void _openIdea(Project p) {
    _s.open(p);
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _instructions() async {
    final c = TextEditingController(text: _s.folderNotes[name] ?? '');
    final text = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(_t('Project instructions', 'تعليمات المشروع')),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: c, autofocus: true, maxLines: 8, minLines: 4, maxLength: 4000,
            decoration: InputDecoration(
              hintText: _t('What Ammarc should always follow in this project, e.g. "Same camera angle as the first photo. Steel grey pipes, DN100. Keep the background exactly as it is."',
                  'شنو لازم يلتزم فيه Ammarc دايماً في هالمشروع، مثلاً "نفس زاوية الصورة الأولى. أنابيب رمادية DN100. خل الخلفية مثل ما هي."'),
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(_t('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: Text(_t('Save', 'حفظ'))),
        ],
      ),
    );
    if (text == null) return;
    try {
      await _s.setFolderNotes(name, text);
    } catch (e) {
      _s.oops(e);
    }
  }

  Future<void> _rename() async {
    final n = await askName(context, current: name);
    if (n == null || n == name) return;
    try {
      for (final i in ideas) {
        await _s.moveTo(i.id, n);
      }
      final notes = _s.folderNotes[name];
      if (notes != null) {
        await _s.setFolderNotes(n, notes);
        await _s.setFolderNotes(name, '');
      }
      final prefs = await SharedPreferences.getInstance();
      final empty = prefs.getStringList(_emptyKey) ?? [];
      if (empty.remove(name)) prefs.setStringList(_emptyKey, [...empty, n]);
      if (mounted) setState(() => name = n);
    } catch (e) {
      _s.oops(e);
    }
  }

  Future<void> _remove() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(_t('Remove this project?', 'تشيل هالمشروع؟')),
        content: Text(_t('Its ideas stay; they go back to the Ideas list.', 'أفكاره ما تنمسح، ترجع لقائمة الأفكار.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(_t('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(_t('Remove', 'شيل'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      for (final i in ideas) {
        await _s.moveTo(i.id, null);
      }
      if (_s.folderNotes.containsKey(name)) await _s.setFolderNotes(name, '');
      final prefs = await SharedPreferences.getInstance();
      prefs.setStringList(_emptyKey, (prefs.getStringList(_emptyKey) ?? [])..remove(name));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      _s.oops(e);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _s,
        builder: (context, _) {
          final list = ideas;
          return Scaffold(
            appBar: AppBar(
              title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600)),
              centerTitle: true,
              actions: [
                PopupMenuButton<String>(
                  onSelected: (v) => v == 'rename' ? _rename() : _remove(),
                  itemBuilder: (_) => [
                    PopupMenuItem(value: 'rename', child: Text(_t('Rename', 'غيّر الاسم'))),
                    PopupMenuItem(value: 'remove', child: Text(_t('Remove project', 'شيل المشروع'))),
                  ],
                ),
              ],
            ),
            body: ListView(padding: EdgeInsets.symmetric(vertical: 8), children: [
              // The project's own memory: what Ammarc follows on every idea in it.
              Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Material(
                  color: paperDeep,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _instructions,
                    child: Padding(
                      padding: EdgeInsets.all(14),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(Icons.tune_rounded, color: copper, size: 20),
                        SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_t('Instructions', 'التعليمات'), style: TextStyle(fontWeight: FontWeight.w600, color: graphite)),
                            SizedBox(height: 2),
                            Text(
                              (_s.folderNotes[name] ?? '').isEmpty
                                  ? _t('Tell Ammarc what to always follow in this project, so every picture comes out the same way.', 'قول لـ Ammarc شنو يلتزم فيه دايماً في هالمشروع، عشان كل صورة تطلع بنفس الطريقة.')
                                  : _s.folderNotes[name]!,
                              maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(color: graphiteSoft),
                            ),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
              ListTile(
                leading: Icon(Icons.edit_square, color: copper),
                title: Text(_t('New idea in this project', 'فكرة جديدة في هالمشروع'), style: TextStyle(fontWeight: FontWeight.w600, color: graphite)),
                onTap: () => _openIdea(_s.newProject(null, name)),
              ),
              Divider(height: 1, color: paperLine),
              if (list.isEmpty)
                Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(_t('No ideas here yet. Start one above, or hold an idea in the side menu and move it here.', 'ما في أفكار هني للحين. ابدأ وحدة فوق، أو اضغط مطوّل على فكرة في القائمة الجانبية وانقلها هني.'),
                      textAlign: TextAlign.center, style: TextStyle(color: graphiteSoft)),
                ),
              for (final i in list)
                ListTile(
                  title: Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: graphite)),
                  subtitle: Text(_date(i.updatedAt), style: TextStyle(color: graphiteSoft)),
                  onTap: () async {
                    try {
                      await _s.openId(i.id);
                      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                    } catch (e) {
                      _s.oops(e);
                    }
                  },
                ),
            ]),
          );
        },
      );
}

/// Hold an idea in the side menu: put it in a project, a new one, or take it out.
Future<void> moveIdeaSheet(BuildContext context, ProjectSummary idea) async {
  final names = [for (final p in await _projects()) p.$1];
  if (!context.mounted) return;
  final pick = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ListView(shrinkWrap: true, children: [
        Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text(_t('Move "${idea.name}" to', 'انقل "${idea.name}" إلى'), style: TextStyle(fontWeight: FontWeight.w600))),
        ListTile(leading: Icon(Icons.create_new_folder_outlined), title: Text(_t('New project…', 'مشروع جديد…')), onTap: () => Navigator.pop(c, '\u0000new')),
        for (final n in names)
          ListTile(
            leading: Icon(Icons.folder_outlined),
            title: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: n == idea.folder ? Icon(Icons.check_rounded, color: copper) : null,
            onTap: () => Navigator.pop(c, n),
          ),
        if (idea.folder != null)
          ListTile(leading: Icon(Icons.folder_off_outlined), title: Text(_t('Take out of project', 'طلّعها من المشروع')), onTap: () => Navigator.pop(c, '\u0000out')),
      ]),
    ),
  );
  if (pick == null || !context.mounted) return;
  final String? to = switch (pick) { '\u0000out' => null, '\u0000new' => await askName(context), _ => pick };
  if (pick == '\u0000new' && to == null) return;
  try {
    await _s.moveTo(idea.id, to);
    _s.say(to == null ? _t('Taken out of the project.', 'طلعت من المشروع.') : _t('Moved to $to.', 'انتقلت إلى $to.'));
  } catch (e) {
    _s.oops(e);
  }
}
