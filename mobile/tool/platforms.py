"""Run after `flutter create .`: give the generated Android/iOS/web projects what Ammarc needs.
Each section runs only if that platform was generated (Render builds web only).
ponytail: the platform folders are generated in CI rather than committed; commit them once someone builds locally."""
import json
import pathlib
import plistlib
import re

root = pathlib.Path(__file__).resolve().parent.parent

man = root / 'android/app/src/main/AndroidManifest.xml'
if man.exists():
    s = man.read_text()
    perms = ''.join(f'    <uses-permission android:name="android.permission.{p}"/>\n' for p in ('INTERNET', 'RECORD_AUDIO'))
    if 'RECORD_AUDIO' not in s:
        s = s.replace('<application', perms + '    <application', 1)
    s = re.sub(r'android:label="[^"]*"', 'android:label="Ammarc"', s, count=1)
    man.write_text(s)
    # Debug builds may talk to a plain-http demo server (the emulator reaches this PC at 10.0.2.2).
    dbg = root / 'android/app/src/debug/AndroidManifest.xml'
    d = dbg.read_text()
    if 'usesCleartextTraffic' not in d:
        d = d.replace('</manifest>', '    <application android:usesCleartextTraffic="true"/>\n</manifest>')
    dbg.write_text(d)
    print('android patched')

plist = root / 'ios/Runner/Info.plist'
if plist.exists():
    p = plistlib.loads(plist.read_bytes())
    p.update({
        'CFBundleDisplayName': 'Ammarc',
        'NSCameraUsageDescription': 'Take a photo of the spot you want to change.',
        'NSPhotoLibraryUsageDescription': 'Choose a photo of the spot you want to change.',
        'NSMicrophoneUsageDescription': 'Say your idea instead of typing it.',
    })
    plist.write_bytes(plistlib.dumps(p))
    print('ios patched')

# Web (the iPhone home-screen app): name, brand icons, and the logo loading screen. Done here, not by
# flutter_launcher_icons, because Render's build can't run that tool and the iPhone got Flutter's logo.
wm = root / 'web/manifest.json'
if wm.exists():
    import shutil
    brand = root / 'web_brand'
    for f in (brand / 'icons').iterdir():
        shutil.copy(f, root / 'web/icons' / f.name)
    shutil.copy(brand / 'favicon.png', root / 'web/favicon.png')
    m = json.loads(wm.read_text())
    m.update({'name': 'Ammarc', 'short_name': 'Ammarc', 'description': 'Say it. See it built.',
              'background_color': '#F4EEDF', 'theme_color': '#F4EEDF', 'start_url': '.', 'display': 'standalone'})
    wm.write_text(json.dumps(m, indent=2))
    idx = root / 'web/index.html'
    h = idx.read_text(encoding='utf-8')
    h = re.sub(r'<title>.*?</title>', '<title>Ammarc</title>', h, flags=re.S)
    h = re.sub(r'<meta name="description" content="[^"]*">', '<meta name="description" content="Say it. See it built.">', h)
    h = re.sub(r'<meta name="apple-mobile-web-app-title" content="[^"]*">', '<meta name="apple-mobile-web-app-title" content="Ammarc">', h)
    h = re.sub(r'<meta name="apple-mobile-web-app-status-bar-style" content="[^"]*">', '<meta name="apple-mobile-web-app-status-bar-style" content="default">', h)
    h = re.sub(r'<link rel="apple-touch-icon" href="[^"]*">', '<link rel="apple-touch-icon" href="icons/apple-touch-icon.png">', h)
    # Phone width from the first paint: without it the loading screen lays out on a 980 px page and shows at
    # about 45% size until Flutter adds its own viewport tag. (The template's own tag is commented out.)
    if not re.search(r'^\s*<meta name="viewport"', h, re.M):
        h = h.replace('<head>', '<head>\n  <meta name="viewport" content="width=device-width, initial-scale=1">', 1)
    if 'name="theme-color"' not in h:
        h = h.replace('</head>', '  <meta name="theme-color" content="#F4EEDF">\n</head>', 1)
    h = re.sub(r'\s*<!--splash-->.*?<!--/splash-->', '', h, flags=re.S)  # a cached web/ is re-patched cleanly
    h = h.replace('<body>', '<body>\n' + (brand / 'splash.html').read_text(encoding='utf-8').strip(), 1)
    idx.write_text(h, encoding='utf-8')
    print('web patched')
