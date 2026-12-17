/// A hypothesis replaces the current session preview; it is never appended to
/// the committed text on every callback. Session tokens reject late callbacks.
class SpeechDraft {
  SpeechDraft([this.text = '']);
  String text;
  String preview = '';
  int _generation = 0;
  bool active = false;
  String _before = '';
  String _after = '';
  String get visible =>
      active && preview.isNotEmpty ? '$_before$preview$_after' : text;
  int begin({int? selectionStart, int? selectionEnd}) {
    if (active) throw StateError('Speech session already active');
    final start = (selectionStart ?? text.length).clamp(0, text.length);
    final end = (selectionEnd ?? start).clamp(start, text.length);
    _before = text.substring(0, start);
    _after = text.substring(end);
    preview = '';
    active = true;
    return ++_generation;
  }

  bool result(int token, String words) {
    if (!active || token != _generation) return false;
    preview = words;
    return true;
  }

  bool finish(int token) {
    if (!active || token != _generation) return false;
    // Preserve the original selection if no speech was received.
    if (preview.isNotEmpty) text = visible;
    preview = '';
    active = false;
    _generation++;
    return true;
  }

  void replace(String value) {
    if (active) throw StateError('Stop speech before manual editing');
    text = value;
  }
}
