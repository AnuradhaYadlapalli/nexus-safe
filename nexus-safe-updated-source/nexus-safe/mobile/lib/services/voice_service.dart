import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum VoiceState { idle, listening, unavailable }

/// Voice-triggered assistance. Recognition is best effort: it depends on the
/// device, the microphone permission and the language model installed. It is
/// never always-on and it is not guaranteed to work.
class VoiceAssistanceService {
  VoiceAssistanceService({SpeechToText? speech}) : _speech = speech ?? SpeechToText();

  final SpeechToText _speech;
  VoiceState state = VoiceState.idle;
  String? errorMessage;
  String lastWords = '';

  bool _onKeyword(String words) {
    final normalized = words.toLowerCase();
    return normalized.contains('help nexus') ||
        normalized.contains('nexus help') ||
        normalized.contains('nexus safe');
  }

  Future<bool> _ensureReady() async {
    if (_speech.isAvailable) return true;
    try {
      final available = await _speech.initialize(
        onError: _handleError,
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            state = VoiceState.idle;
          }
        },
      );
      if (!available) {
        state = VoiceState.unavailable;
        errorMessage =
            'Speech recognition is not available on this device or the '
            'microphone permission was denied.';
      }
      return available;
    } catch (_) {
      state = VoiceState.unavailable;
      errorMessage = 'Speech recognition could not start.';
      return false;
    }
  }

  void _handleError(SpeechRecognitionError error) {
    state = VoiceState.unavailable;
    errorMessage = error.errorMsg == 'error_no_match'
        ? 'No speech was recognised. Try again.'
        : 'Speech recognition error: ${error.errorMsg}.';
  }

  /// Listens once for the assistance keyword. Returns the words heard.
  Future<String> listen({required void Function() onKeyword}) async {
    lastWords = '';
    errorMessage = null;
    final ready = await _ensureReady();
    if (!ready) return '';
    state = VoiceState.listening;
    try {
      await _speech.listen(
        onResult: (result) {
          lastWords = result.recognizedWords;
          if (_onKeyword(lastWords)) {
            _speech.stop();
            state = VoiceState.idle;
            onKeyword();
          }
        },
        listenOptions: SpeechListenOptions(
          listenFor: const Duration(seconds: 12),
          pauseFor: const Duration(seconds: 4),
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.confirmation,
        ),
      );
    } catch (_) {
      state = VoiceState.unavailable;
      errorMessage = 'The microphone could not be started.';
    }
    return lastWords;
  }

  Future<void> stop() async {
    if (_speech.isListening) await _speech.stop();
    state = VoiceState.idle;
  }
}
