import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Hindi / Gujarati / English voice search and audio feedback service.
class VoiceService {
  VoiceService._();

  static final SpeechToText _speech = SpeechToText();
  static final FlutterTts _tts = FlutterTts();
  static bool _ttsReady = false;

  static Future<void> speak(String text, {String language = 'hi'}) async {
    try {
      if (!_ttsReady) {
        await _tts.setSpeechRate(0.48);
        await _tts.setVolume(1.0);
        await _tts.setPitch(1.0);
        _ttsReady = true;
      }
      final locale = switch (language) {
        'gu' => 'gu-IN',
        'en' => 'en-IN',
        _ => 'hi-IN',
      };
      await _tts.setLanguage(locale);
      await _tts.speak(text);
    } catch (_) {
      // Fail silently on unsupported desktop platforms/emulators
    }
  }

  static Future<void> listenOnce({
    required String language,
    required void Function(String recognizedText) onResult,
    void Function(String error)? onError,
  }) async {
    try {
      final available = await _speech.initialize(
        onError: (e) => onError?.call(e.errorMsg),
      );
      if (!available) {
        onError?.call('Voice search unavailable');
        return;
      }
      final localeId = switch (language) {
        'gu' => 'gu_IN',
        'en' => 'en_IN',
        _ => 'hi_IN',
      };
      await _speech.listen(
        localeId: localeId,
        listenFor: const Duration(seconds: 8),
        pauseFor: const Duration(seconds: 3),
        onResult: (result) {
          if (result.recognizedWords.isNotEmpty) {
            onResult(result.recognizedWords);
          }
        },
      );
    } catch (e) {
      onError?.call(e.toString());
    }
  }

  static Future<void> stopListening() async {
    try {
      await _speech.stop();
    } catch (_) {}
  }
}
