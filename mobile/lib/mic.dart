// Tap to talk: 16 kHz mono PCM from the mic, wrapped as WAV, sent to /api/transcribe. Works the same on
// Android and in the iPhone home-screen app, with no files on disk.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier, kIsWeb;
import 'package:http/http.dart' as http;
import 'package:record/record.dart';

import 'api.dart';
import 'state.dart';

class Mic {
  Mic._();
  static final Mic i = Mic._();
  final _rec = AudioRecorder();
  StreamSubscription<Uint8List>? _sub;
  final _pcm = BytesBuilder(copy: false);
  bool _web = false; // recording through the browser's own recorder (see below)
  String _mime = 'audio/mp4';
  bool get on => _sub != null || _web;
  StreamSubscription<Amplitude>? _amp;

  /// The last ~2 seconds of loudness, 0..1, newest last: what the wave in the message box draws.
  final levels = ValueNotifier<List<double>>(const []);

  void _level(double dbfs) {
    final raw = ((dbfs + 55) / 50).clamp(0.04, 1.0); // -55 dBFS (silence) .. -5 dBFS (loud)
    final prev = levels.value.isEmpty ? raw : levels.value.last;
    final v = prev + (raw - prev) * 0.6; // ease between readings so the wave flows instead of jumping
    final l = [...levels.value, v];
    levels.value = l.length > 48 ? l.sublist(l.length - 48) : l;
  }

  void _stopLevels() {
    _amp?.cancel();
    _amp = null;
    levels.value = const [];
  }

  Future<void> toggle(void Function(String text) onText) async {
    final s = AppState.i;
    if (on) {
      Uint8List audio;
      String mime;
      if (_web) {
        // The browser hands back a blob: link to the finished recording.
        final url = await _rec.stop();
        _web = false;
        _stopLevels();
        s.update();
        audio = url == null ? Uint8List(0) : (await http.get(Uri.parse(url))).bodyBytes;
        mime = _mime;
        if (audio.length < 2000) return s.say(s.t('micEmpty'));
      } else {
        await _rec.stop();
        await _sub?.cancel();
        _sub = null;
        _stopLevels();
        s.update();
        final pcm = _pcm.takeBytes();
        if (pcm.length < 16000) return s.say(s.t('micEmpty')); // under half a second, or no sound came in
        audio = wav(pcm, 16000);
        mime = 'audio/wav';
      }
      s.update(() => s.busy = '…');
      String text;
      try {
        text = await Api.i.transcribe(audio, mime, s.lang);
      } catch (e) {
        s.update(() => s.busy = null);
        return s.oops(e);
      }
      // Clear "busy" BEFORE handing the words on: send() ignores anything while busy, which silently dropped
      // every voice message.
      s.update(() => s.busy = null);
      if (text.trim().isEmpty) return s.say(s.t('micEmpty'));
      onText(text);
      return;
    }
    if (!await _rec.hasPermission()) return s.say(s.t('micDenied'));
    try {
      if (kIsWeb) {
        // iPhone Safari gives raw-audio streams nothing when they start after the permission prompt, so the
        // web app records with MediaRecorder instead: WebM/Opus in Chrome, MP4/AAC in Safari.
        final opus = await _rec.isEncoderSupported(AudioEncoder.opus);
        _mime = opus ? 'audio/webm' : 'audio/mp4';
        await _rec.start(RecordConfig(encoder: opus ? AudioEncoder.opus : AudioEncoder.aacLc, numChannels: 1), path: '');
        _web = true;
      } else {
        final stream = await _rec.startStream(const RecordConfig(encoder: AudioEncoder.pcm16bits, sampleRate: 16000, numChannels: 1));
        _pcm.clear();
        _sub = stream.listen(_pcm.add);
      }
      // Loudness for the live wave. The recorder reports it on the phone and in the browser alike.
      _amp = _rec.onAmplitudeChanged(const Duration(milliseconds: 40)).listen((a) => _level(a.current), onError: (_) {});
      s.update();
    } catch (_) {
      s.say(s.t('micDenied'));
    }
  }
}

/// 44-byte RIFF header in front of 16-bit little-endian mono PCM.
Uint8List wav(Uint8List pcm, int rate) {
  final h = ByteData(44);
  void str(int at, String v) {
    for (var i = 0; i < v.length; i++) {
      h.setUint8(at + i, v.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  h.setUint32(4, 36 + pcm.length, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  h.setUint32(16, 16, Endian.little);
  h.setUint16(20, 1, Endian.little); // PCM
  h.setUint16(22, 1, Endian.little); // mono
  h.setUint32(24, rate, Endian.little);
  h.setUint32(28, rate * 2, Endian.little);
  h.setUint16(32, 2, Endian.little);
  h.setUint16(34, 16, Endian.little);
  str(36, 'data');
  h.setUint32(40, pcm.length, Endian.little);
  return (BytesBuilder()..add(h.buffer.asUint8List())..add(pcm)).takeBytes();
}
