import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

class AccessibilityService extends ChangeNotifier {
  final FlutterTts _tts = FlutterTts();
  final stt.SpeechToText _speechToText = stt.SpeechToText();

  bool _isTtsEnabled = true;
  bool _isSttEnabled = true;
  double _speechRate = 0.5;
  double _textScale = 1.0;

  bool get isTtsEnabled => _isTtsEnabled;
  bool get isSttEnabled => _isSttEnabled;
  double get speechRate => _speechRate;
  double get textScale => _textScale;

  void setTtsEnabled(bool enabled) {
    _isTtsEnabled = enabled;
    notifyListeners();
  }

  void setSttEnabled(bool enabled) {
    _isSttEnabled = enabled;
    notifyListeners();
  }

  void setSpeechRate(double rate) {
    _speechRate = rate;
    _tts.setSpeechRate(rate);
    notifyListeners();
  }

  void setTextScale(double scale) {
    _textScale = scale;
    notifyListeners();
  }

  Future<void> speak(String text) async {
    if (_isTtsEnabled) {
      await _tts.speak(text);
    }
  }

  Future<bool> initializeSpeech() async {
    return await _speechToText.initialize();
  }

  Future<void> startListening(Function(String) onResult) async {
    if (_isSttEnabled && _speechToText.isAvailable) {
      await _speechToText.listen(onResult: (result) {
        onResult(result.recognizedWords);
      });
    }
  }

  Future<void> stopListening() async {
    await _speechToText.stop();
  }
}