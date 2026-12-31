// Settings: how the app looks, keeping his work safe (cloud copy, backup file), the Workshop and the account.
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'brand.dart';
import 'state.dart';
import 'workshop/gallery.dart';

AppState get _s => AppState.i;
String _t(String en, String ar) => _s.lang == 'ar' ? ar : en;

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String? busy; // 'save' | 'restore' while one runs
  int? lastSaved; // when he last downloaded a backup (ms)

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => lastSaved = p.getInt('lastBackup'));
    });
  }

  Future<void> _download() async {
    setState(() => busy = 'save');
    try {
      final bytes = await Api.i.bytes('/api/backup');
      final day = DateTime.now().toIso8601String().substring(0, 10);
      final name = 'ammarc-backup-$day.json';
      await SharePlus.instance.share(ShareParams(files: [XFile.fromData(bytes, mimeType: 'application/json', name: name)], fileNameOverrides: [name]));
      final now = DateTime.now().millisecondsSinceEpoch;
      (await SharedPreferences.getInstance()).setInt('lastBackup', now);
      if (mounted) setState(() => lastSaved = now);
    } catch (e) {
      _s.oops(e);
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  Future<void> _restore() async {
    final pick = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true);
    final data = pick?.files.single.bytes;
    if (data == null) return;
    setState(() => busy = 'restore');
    try {
      final r = await Api.i.post('/api/backup', jsonDecode(utf8.decode(data)) as Object) as Map;
      await _s.refreshProjects();
      _s.say(_t('Back in: ${r['ideas']} ideas, ${r['pictures']} pictures. Nothing newer was replaced.', 'رجعت: ${r['ideas']} فكرة و${r['pictures']} صورة. ما تغيّر شي أحدث.'));
    } on FormatException {
      _s.say(_t('That file is not an Ammarc backup.', 'هذا الملف مو نسخة احتياطية من Ammarc.'));
    } catch (e) {
      _s.oops(e);
    } finally {
      if (mounted) setState(() => busy = null);
    }
  }

  Future<void> _clearWorkshop() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('workshop.draft');
    await p.remove('workshop.draft.photo');
    // An empty, newer table on the server too, or the next open would bring the old build back from there.
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final slot in ['free', 'photo']) {
      await Api.i.put('/api/workshop/$slot', {'at': now}).catchError((_) => null);
    }
    _s.say(_t('Saved Workshop tables cleared.', 'انمسحت طاولات الورشة المحفوظة.'));
  }

  String _ago(int ms) {
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (d.inDays >= 1) return _t('${d.inDays} days ago', 'قبل ${d.inDays} يوم');
    if (d.inHours >= 1) return _t('${d.inHours} h ago', 'قبل ${d.inHours} ساعة');
    return _t('just now', 'الحين');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _s,
        builder: (context, _) => Directionality(
          textDirection: TextDirection.ltr,
          child: Scaffold(
            backgroundColor: warmPaper,
            appBar: AppBar(
              backgroundColor: warmPaper,
              surfaceTintColor: Colors.transparent,
              foregroundColor: graphite,
              title: Text(_t('Settings', 'الإعدادات'), style: ui(17, weight: 600, color: graphite)),
            ),
            body: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 640),
                child: ListView(padding: EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
                  _head(_t('YOUR WORK IS SAFE', 'شغلك بأمان')),
                  _card([
                    ListTile(
                      leading: Icon(_s.cloudBackup ? Icons.cloud_done_rounded : Icons.cloud_off_rounded, color: _s.cloudBackup ? Color(0xFF1FA85A) : copper),
                      title: Text(_s.cloudBackup ? _t('Cloud copy is on', 'النسخة السحابية شغّالة') : _t('Cloud copy is off', 'النسخة السحابية طافية'), style: ui(15, weight: 600, color: graphite)),
                      subtitle: Text(
                          _s.cloudBackup
                              ? _t('Every idea and picture is copied as you work, so a server restart loses nothing.', 'كل فكرة وصورة تنحفظ أول بأول، فلو السيرفر رجع من جديد ما يضيع شي.')
                              : _t('Download a backup now and then. Ask whoever runs Ammarc to connect Supabase to turn this on.', 'نزّل نسخة احتياطية كل فترة. واطلب من اللي يدير Ammarc يربط Supabase عشان تشتغل.'),
                          style: ui(13, color: graphiteSoft)),
                    ),
                    _div(),
                    ListTile(
                      leading: _spin('save', Icons.download_rounded),
                      title: Text(_t('Download a backup', 'نزّل نسخة احتياطية'), style: ui(15, weight: 600, color: graphite)),
                      subtitle: Text(
                          lastSaved == null
                              ? _t('Every idea, picture, learned rule and saved part, in one file.', 'كل الأفكار والصور والقواعد والقطع، في ملف واحد.')
                              : _t('Last one ${_ago(lastSaved!)}.', 'آخر وحدة ${_ago(lastSaved!)}.'),
                          style: ui(13, color: graphiteSoft)),
                      onTap: busy == null ? _download : null,
                    ),
                    _div(),
                    ListTile(
                      leading: _spin('restore', Icons.settings_backup_restore_rounded),
                      title: Text(_t('Restore from a backup', 'رجّع من نسخة احتياطية'), style: ui(15, weight: 600, color: graphite)),
                      subtitle: Text(_t('Adds back what is missing. Never replaces newer work.', 'يرجّع الناقص بس. ما يمسح شغل أحدث.'), style: ui(13, color: graphiteSoft)),
                      onTap: busy == null ? _restore : null,
                    ),
                    _div(),
                    ListTile(
                      leading: Icon(Icons.delete_outline_rounded, color: graphite),
                      title: Text(_t('Recycle bin', 'سلة المحذوفات'), style: ui(15, weight: 600, color: graphite)),
                      subtitle: Text(_t('Deleted chats stay here for 30 days.', 'المحادثات المحذوفة تبقى هني ٣٠ يوم.'), style: ui(13, color: graphiteSoft)),
                      trailing: Icon(Icons.chevron_right_rounded, color: graphiteSoft),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BinPage())),
                    ),
                  ]),
                  _head(_t('LOOK', 'الشكل')),
                  _card([
                    SwitchListTile(
                      secondary: Icon(darkMode ? Icons.dark_mode_rounded : Icons.light_mode_rounded, color: graphite),
                      title: Text(_t('Night shift', 'الوضع الليلي'), style: ui(15, weight: 600, color: graphite)),
                      value: darkMode,
                      activeThumbColor: copper,
                      onChanged: (v) => _s.setDark(v),
                    ),
                    _div(),
                    ListTile(
                      leading: Icon(Icons.translate_rounded, color: graphite),
                      title: Text(_t('Language', 'اللغة'), style: ui(15, weight: 600, color: graphite)),
                      trailing: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [ButtonSegment(value: 'en', label: Text('English')), ButtonSegment(value: 'ar', label: Text('عربي'))],
                        selected: {_s.lang},
                        onSelectionChanged: (v) => _s.setLang(v.first),
                      ),
                    ),
                  ]),
                  _head(_t('WORKSHOP', 'الورشة')),
                  _card([
                    ListTile(
                      leading: Icon(Icons.view_in_ar_rounded, color: graphite),
                      title: Text(_t('All parts', 'كل القطع'), style: ui(15, weight: 600, color: graphite)),
                      subtitle: Text(_t('Every part, its sizes and how it joins.', 'كل قطعة، مقاساتها وكيف تنركّب.'), style: ui(13, color: graphiteSoft)),
                      trailing: Icon(Icons.chevron_right_rounded, color: graphiteSoft),
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PartsGallery(arabic: _s.lang == 'ar'))),
                    ),
                    _div(),
                    ListTile(
                      leading: Icon(Icons.layers_clear_outlined, color: graphite),
                      title: Text(_t('Clear saved Workshop tables', 'امسح طاولات الورشة المحفوظة'), style: ui(15, weight: 600, color: graphite)),
                      subtitle: Text(_t('The Workshop opens empty next time.', 'الورشة تفتح فاضية المرة الجاية.'), style: ui(13, color: graphiteSoft)),
                      onTap: _clearWorkshop,
                    ),
                  ]),
                  _head(_t('ACCOUNT', 'الحساب')),
                  _card([
                    ListTile(
                      leading: Icon(Icons.verified_user_outlined, color: graphite),
                      title: Text('Ammarc', style: ui(15, weight: 600, color: graphite)),
                      subtitle: Text(_s.demo ? _t('Demo mode: no AI is used, pictures are pretend.', 'وضع تجريبي: بدون ذكاء اصطناعي، الصور تجريبية.') : _t('Connected to the AI.', 'متصل بالذكاء الاصطناعي.'), style: ui(13, color: graphiteSoft)),
                    ),
                    if (_s.signInOn) ...[
                      _div(),
                      ListTile(
                        leading: Icon(Icons.logout_rounded, color: copper),
                        title: Text(_t('Sign out', 'تسجيل الخروج'), style: ui(15, weight: 600, color: copper)),
                        onTap: () async {
                          Navigator.pop(context);
                          await _s.signOut();
                        },
                      ),
                    ],
                  ]),
                ]),
              ),
            ),
          ),
        ),
      );

  Widget _spin(String what, IconData icon) =>
      busy == what ? SizedBox(width: 24, height: 24, child: Padding(padding: EdgeInsets.all(3), child: CircularProgressIndicator(strokeWidth: 2, color: copper))) : Icon(icon, color: graphite);

  Widget _head(String text) => Padding(
        padding: EdgeInsetsDirectional.fromSTEB(6, 22, 6, 8),
        child: Text(text, style: mono(11, weight: 600, color: graphiteSoft).copyWith(letterSpacing: _s.lang == 'ar' ? 0 : 1.4)),
      );

  Widget _card(List<Widget> children) => Container(
        decoration: BoxDecoration(color: paperRaised, borderRadius: BorderRadius.circular(16), border: Border.all(color: paperLine)),
        clipBehavior: Clip.antiAlias,
        child: Column(children: children),
      );

  Widget _div() => Divider(height: 1, indent: 56, color: paperLine);
}

class BinPage extends StatefulWidget {
  const BinPage({super.key});

  @override
  State<BinPage> createState() => _BinPageState();
}

class _BinPageState extends State<BinPage> {
  List<Map>? items;


  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = [for (final p in await Api.i.get('/api/trash') as List) p as Map];
      if (mounted) setState(() => items = r);
    } catch (e) {
      _s.oops(e);
      if (mounted) setState(() => items = []);
    }
  }

  Future<void> _bringBack(Map p) async {
    try {
      await Api.i.post('/api/projects/${p['id']}/restore', {});
      await _s.refreshProjects();
      _s.say(_t('Restored.', 'رجعت.'));
    } catch (e) {
      _s.oops(e);
    }
    await _load();
  }

  Future<void> _forever(Map p) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_t('Delete forever?', 'تحذف نهائياً؟')),
        content: Text(_t('This chat and its pictures can never be restored.', 'هذي المحادثة وصورها ما ترجع أبد.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(_t('Cancel', 'إلغاء'))),
          TextButton(onPressed: () => Navigator.pop(c, true), child: Text(_t('Delete', 'احذف'))),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await Api.i.delete('/api/projects/${p['id']}?forever=1');
    } catch (e) {
      _s.oops(e);
    }
    await _load();
  }

  String _left(Map p) {
    final days = 30 - DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch((p['deletedAt'] as num).toInt())).inDays;
    return _t('$days days left', 'باقي $days يوم');
  }

  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: Scaffold(
          backgroundColor: warmPaper,
          appBar: AppBar(
            backgroundColor: warmPaper,
            surfaceTintColor: Colors.transparent,
            foregroundColor: graphite,
            title: Text(_t('Recycle bin', 'سلة المحذوفات'), style: ui(17, weight: 600, color: graphite)),
          ),
          body: items == null
              ? const Center(child: CircularProgressIndicator())
              : items!.isEmpty
                  ? Center(child: Text(_t('Nothing deleted.', 'ما في شي محذوف.'), style: ui(14, color: graphiteSoft)))
                  : Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 32), children: [
                          for (final p in items!)
                            ListTile(
                              title: Text(p['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: ui(15, weight: 600, color: graphite)),
                              subtitle: Text(_left(p), style: ui(13, color: graphiteSoft)),
                              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                TextButton(onPressed: () => _bringBack(p), child: Text(_t('Restore', 'رجّع'), style: ui(14, weight: 600, color: copper))),
                                IconButton(tooltip: _t('Delete forever', 'احذف نهائياً'), icon: Icon(Icons.delete_forever_outlined, color: graphiteSoft), onPressed: () => _forever(p)),
                              ]),
                            ),
                        ]),
                      ),
                    ),
        ),
      );
}
