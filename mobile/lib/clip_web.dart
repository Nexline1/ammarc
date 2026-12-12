import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Starts the copy at once and hands the browser a promise of the picture: Safari only allows a copy that
/// begins inside the tap, and fetching the picture first would lose that.
Future<bool> copyImage(Future<Uint8List> png) async {
  try {
    final blob = png.then((b) => web.Blob([b.toJS].toJS, web.BlobPropertyBag(type: 'image/png'))).toJS;
    await web.window.navigator.clipboard.write([web.ClipboardItem({'image/png': blob}.jsify() as JSObject)].toJS).toDart;
    return true;
  } catch (_) {
    return false; // an older browser: the share sheet instead
  }
}
