import 'dart:convert';

import '../domain/models.dart';
import '../domain/word_book.dart';
import 'diary_store.dart';

/// Every change to the registered words, kept until the app is closed.
class WordHistory {
  WordHistory._(this._store);
  static final _all = Expando<WordHistory>();
  static WordHistory of(DiaryStore store) =>
      _all[store] ??= WordHistory._(store);

  final DiaryStore _store;
  final _steps = <(List<RegisteredWord>, List<RegisteredWord>)>[];
  int _at = 0;

  static String _key(DiarySettings settings) =>
      jsonEncode(storedWords(registeredWords(settings)));
  static String _keyOf(List<RegisteredWord> words) =>
      jsonEncode(storedWords(words));

  // Restoring a backup changes the words as well. Never undo across that.
  bool _fits(List<RegisteredWord> words) =>
      _keyOf(words) == _key(_store.state.settings);
  bool get canUndo => _at > 0 && _fits(_steps[_at - 1].$2);
  bool get canRedo => _at < _steps.length && _fits(_steps[_at].$1);

  Future<void> change(
    List<RegisteredWord> Function(List<RegisteredWord>) edit,
  ) async {
    late List<RegisteredWord> before, after;
    await _store.updateSettings((settings) {
      before = registeredWords(settings);
      after = readWords(storedWords(edit(before.toList())));
      return {wordsKey: storedWords(after)};
    });
    if (_keyOf(before) == _keyOf(after)) return;
    if (_at > 0 && _keyOf(_steps[_at - 1].$2) != _keyOf(before)) {
      _steps.clear();
      _at = 0;
    }
    _steps
      ..removeRange(_at, _steps.length)
      ..add((before, after));
    _at++;
  }

  Future<void> undo() async {
    if (!canUndo) return;
    final words = _steps[_at - 1].$1;
    await _store.updateSettings((_) => {wordsKey: storedWords(words)});
    _at--;
  }

  Future<void> redo() async {
    if (!canRedo) return;
    final words = _steps[_at].$2;
    await _store.updateSettings((_) => {wordsKey: storedWords(words)});
    _at++;
  }
}
