// Ammarc, native: the same server and the same loop as the website, with its own screens, gestures and drawing.
// Builds for Android (APK) and for the web, where the iPhone adds it to the home screen.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'state.dart';
import 'brand.dart';
import 'chat.dart';
import 'workshop/gallery.dart';
import 'workshop/workshop_view.dart';


void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.dark));
  AppState.i.boot();
  runApp(const AmmarcApp());
}

class AmmarcApp extends StatelessWidget {
  const AmmarcApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: AppState.i,
        builder: (context, _) {
          final s = AppState.i;
          return MaterialApp(
            title: 'Ammarc',
            navigatorKey: navKey,
            debugShowCheckedModeBanner: false,
            theme: brandTheme(),
            builder: (context, child) => Directionality(textDirection: s.lang == 'ar' ? TextDirection.rtl : TextDirection.ltr, child: child!),
            // Splash, sign-in and the app cross-fade into each other instead of cutting.
            home: AnimatedSwitcher(
              duration: Duration(milliseconds: MediaQuery.maybeDisableAnimationsOf(context) == true ? 0 : 420),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(key: ValueKey(s.authed), child: s.authed == null
                ? const _Splash()
                : !s.authed!
                    ? const Login()
                    // Check pages for the Workshop, reachable by address on the web build (/m/?gallery).
                    : Uri.base.queryParameters.containsKey('gallery')
                        ? PartsGallery(arabic: s.lang == 'ar')
                        : Uri.base.queryParameters.containsKey('workshop')
                            ? WorkshopView(arabic: s.lang == 'ar')
                            : const ChatHome()),
            ),
          );
        },
      );
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  // Same mark, size and place as the web page's loading screen (tool/platforms.py), so the hand-over is invisible.
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: warmPaper,
        body: Center(
          child: Container(
            width: 112,
            height: 112,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(25), boxShadow: const [
              BoxShadow(color: Color(0x1F3A2A14), blurRadius: 24, offset: Offset(0, 10)),
              BoxShadow(color: Color(0x143A2A14), blurRadius: 3, offset: Offset(0, 1)),
            ]),
            child: const SnapMark(size: 112, tile: true),
          ),
        ),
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
            padding: const EdgeInsets.all(24),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 380),
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(color: warmPaper, borderRadius: BorderRadius.circular(24), border: Border.all(color: paperLine, width: 1.5)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                const Align(alignment: AlignmentDirectional.centerStart, child: Wordmark(size: 22)),
                const SizedBox(height: 8),
                Text(t('tagline'), style: const TextStyle(color: muted)),
                const SizedBox(height: 22),
                TextField(
                  controller: pw,
                  obscureText: true,
                  autofocus: true,
                  onSubmitted: (_) => go(),
                  decoration: InputDecoration(labelText: t('password'), errorText: error, border: const OutlineInputBorder()),
                ),
                const SizedBox(height: 16),
                SizedBox(height: 52, child: FilledButton(onPressed: busy ? null : go, child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : Text(t('signIn')))),
                const SizedBox(height: 8),
                TextButton(onPressed: () => AppState.i.setLang(AppState.i.lang == 'en' ? 'ar' : 'en'), child: Text(t('language'))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
