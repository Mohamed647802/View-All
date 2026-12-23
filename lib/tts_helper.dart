import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Singleton controller wrapping native Android TextToSpeech over MethodChannel.
class TtsController {
  TtsController._() {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'onDone') {
        final cb = _onFinished;
        _onFinished = null;
        if (speaking.value) {
          speaking.value = false;
          cb?.call();
        }
      }
    });
  }

  static final TtsController instance = TtsController._();
  static const _ch = MethodChannel('com.viewall/tts');
  static const rates = [0.75, 1.0, 1.25, 1.5, 2.0];

  final speaking = ValueNotifier<bool>(false);
  final rate = ValueNotifier<double>(1.0);
  VoidCallback? _onFinished;

  String detectLang(String text) =>
      RegExp(r'[\u0600-\u06FF]').hasMatch(text) ? 'ar' : 'en';

  Future<void> speak(String text, {VoidCallback? onFinished}) async {
    final clean = text.trim();
    if (clean.isEmpty) {
      speaking.value = false;
      onFinished?.call();
      return;
    }
    _onFinished = onFinished;
    speaking.value = true;
    try {
      await _ch.invokeMethod('speak', {
        'text': clean,
        'lang': detectLang(clean),
        'rate': rate.value,
      });
    } catch (_) {
      speaking.value = false;
      _onFinished = null;
    }
  }

  Future<void> stop() async {
    _onFinished = null;
    speaking.value = false;
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
  }

  double cycleRate() {
    final i = rates.indexOf(rate.value);
    final next = rates[(i + 1) % rates.length];
    rate.value = next;
    return next;
  }
}
