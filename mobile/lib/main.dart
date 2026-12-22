// Ammarc, native: the same server and the same loop as the website, with its own screens, gestures and drawing.
// Builds for Android (APK) and for the web, where the iPhone adds it to the home screen.
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'state.dart';
import 'brand.dart';
import 'chat.dart';
import 'workshop/gallery.dart';
import 'workshop/workshop_view.dart';


void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.dark));
  AppState.i.boot();
  // Going to the background (another app, a call, the lock button) saves at once; coming back picks up any pending
  // save and any picture that was being made meanwhile.
  AppLifecycleListener(onHide: AppState.i.paused, onShow: AppState.i.resumed);
  runApp(AmmarcApp());
}

class AmmarcApp extends StatelessWidget {
  const AmmarcApp({super.key});
  @override
  // Rebuilds only when sign-in, language or theme change. It used to rebuild the whole app on every change of state
  // (each pen point, each preview frame), one of the causes of the lag.
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppState.i.shell,
        builder: (context, _) {
          final s = AppState.i;
          SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: darkMode ? Brightness.light : Brightness.dark, statusBarBrightness: darkMode ? Brightness.dark : Brightness.light));
          return MaterialApp(
            key: ValueKey(darkMode), // a theme switch repaints every screen from the new palette
            title: 'Ammarc',
            // Strips and lists scroll with a finger, a mouse or a pen alike.
            scrollBehavior: const MaterialScrollBehavior().copyWith(dragDevices: PointerDeviceKind.values.toSet()),
            navigatorKey: navKey,
            debugShowCheckedModeBanner: false,
            theme: brandTheme(),
            builder: (context, child) => Directionality(textDirection: TextDirection.ltr /* layout stays LTR in Arabic too; Arabic text still reads right-to-left */, child: child!),
            // Splash, sign-in and the app cross-fade into each other instead of cutting.
            home: AnimatedSwitcher(
              duration: Duration(milliseconds: MediaQuery.maybeDisableAnimationsOf(context) == true ? 0 : 420),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(key: ValueKey(s.authed), child: s.authed == null
                ? _Splash()
                : !s.authed!
                    ? Login()
                    // Check pages for the Workshop, reachable by address on the web build (/m/?gallery).
                    : Uri.base.queryParameters.containsKey('gallery')
                        ? PartsGallery(arabic: s.lang == 'ar')
                        : Uri.base.queryParameters.containsKey('workshop')
                            ? WorkshopView(arabic: s.lang == 'ar')
                            : ChatHome()),
            ),
          );
        },
      );
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  // The lockup, mark + name, about 60% of the screen wide (sized after the Claude app's opening screen). Same size
  // and place as the web page's loading screen (web_brand/splash.html), so the hand-over is invisible.
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: warmPaper,
        body: Stack(children: [
          ListenableBuilder(
            listenable: AppState.i,
            builder: (c, _) => !AppState.i.stuck
                ? SizedBox.shrink()
                : Align(alignment: Alignment(0, 0.35), child: Text(AppState.i.t('offlineTrying'), textAlign: TextAlign.center, style: ui(15, color: graphiteSoft))),
          ),
          Center(child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr /* same as the loading page in Arabic too */, children: [
            SnapMark(size: 108, tile: true), // the tile is paper on paper: only its clear space shows
            SizedBox(width: 2),
            Text('Ammarc', style: display(46)),
          ])),
        ]),
      );
}

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final pw = TextEditingController();
  String? error;
  bool busy = false;

  Future<void> go() async {
    if (busy || pw.text.isEmpty) return;
    setState(() => busy = true);
    try {
      if (!await AppState.i.login(pw.text)) setState(() => error = AppState.i.t('wrong'));
    } catch (e) {
      setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppState.i.t;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(24),
            child: Container(
              constraints: BoxConstraints(maxWidth: 380),
              padding: EdgeInsets.all(28),
              decoration: BoxDecoration(color: warmPaper, borderRadius: BorderRadius.circular(24), border: Border.all(color: paperLine, width: 1.5)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                Align(alignment: AlignmentDirectional.centerStart, child: Wordmark(size: 22)),
                SizedBox(height: 8),
                Text(t('tagline'), style: TextStyle(color: muted)),
                SizedBox(height: 22),
                TextField(
                  controller: pw,
                  obscureText: true,
                  autofocus: true,
                  onSubmitted: (_) => go(),
                  decoration: InputDecoration(labelText: t('password'), errorText: error, border: OutlineInputBorder()),
                ),
                SizedBox(height: 16),
                SizedBox(height: 52, child: FilledButton(onPressed: busy ? null : go, child: busy ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(t('signIn')))),
                SizedBox(height: 8),
                TextButton(onPressed: () => AppState.i.setLang(AppState.i.lang == 'en' ? 'ar' : 'en'), child: Text(t('language'))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
