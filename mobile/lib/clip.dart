// Copy a picture to the clipboard. Browsers can (Clipboard API); the phone apps fall back to the share sheet,
// which has "Copy" on both iPhone and Android.
export 'clip_none.dart' if (dart.library.js_interop) 'clip_web.dart';
