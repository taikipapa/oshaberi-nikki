import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../data/word_history.dart';
import '../domain/word_book.dart';
import '../domain/word_fix.dart';
import '../services/subscription.dart';
import 'fit_text.dart';
import 'settings_divider.dart';
import 'theme.dart';
import 'theme_settings.dart' show showPremiumOffer;

/// Only members can open this page. Words stay on the device after the plan
/// ends and work again when it resumes.
class WordSettings extends StatefulWidget {
  const WordSettings({super.key, required this.store, required this.openPlan});
  final DiaryStore store;
  final Future<void> Function() openPlan;
  @override
  State<WordSettings> createState() => _WordSettingsState();
}

class _WordSettingsState extends State<WordSettings> {
  late final Subscription _billing = subscription;
  @override
  void initState() {
    super.initState();
    _billing.addListener(_changed);
  }

  @override
  void dispose() {
    _billing.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  // The words whose mistakes are shown. All start closed.
  final _open = <String>{};

  // The plan can end while this page is open.
  Future<bool> _member() async {
    if (_billing.active) return true;
    final join = await showPremiumOffer(context, '言葉の登録');
    if (join == true && mounted) await widget.openPlan();
    return false;
  }

  Future<void> _edit([RegisteredWord? word]) async {
    if (!await _member() || !mounted) return;
    final reading = await showDialog<String>(
      context: context,
      builder: (_) => _WordDialog(store: widget.store, word: word),
    );
    // Keep an open word open when its reading is corrected.
    if (word != null && reading != null && _open.remove(word.id)) {
      _open.add(reading);
    }
    // Without a reading, only the words listed inside it are replaced.
    if (word == null && reading != null && !validReading(reading)) {
      _open.add(reading);
    }
    _changed();
  }

  Future<void> _addMistake(RegisteredWord word) async {
    if (!await _member() || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _MistakeDialog(store: widget.store, word: word),
    );
    _changed();
  }

  late final _history = WordHistory.of(widget.store);
  bool _working = false;

  // Nothing is asked before deleting. The arrows bring it back.
  Future<void> _run(Future<void> Function() change) async {
    if (_working || !await _member() || !mounted) return;
    setState(() => _working = true);
    try {
      await change();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('保存できませんでした\nもう一度お試しください')),
        );
      }
    }
    if (mounted) setState(() => _working = false);
  }

  Widget _item(RegisteredWord word) {
    final id = word.id;
    final open = _open.contains(id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: open,
          child: ListTile(
            key: ValueKey('word-$id'),
            contentPadding: EdgeInsets.zero,
            title: Text(word.word),
            subtitle: word.reading.isEmpty ? null : Text(word.reading),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: ValueKey('word-edit-$id'),
                  tooltip: '${word.word}を編集',
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: () => _edit(word),
                ),
                IconButton(
                  key: ValueKey('word-delete-$id'),
                  tooltip: '${word.word}を削除',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () => _run(
                    () => _history.change(
                      (words) => words..removeWhere((w) => w.id == id),
                    ),
                  ),
                ),
                Icon(open ? Icons.expand_less : Icons.expand_more),
              ],
            ),
            onTap: () =>
                setState(() => open ? _open.remove(id) : _open.add(id)),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(left: 16, bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (word.mistakes.isNotEmpty)
                  const FitText(
                    '間違って出る言葉',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                for (final text in word.mistakes)
                  Row(
                    children: [
                      Expanded(child: Text(text)),
                      IconButton(
                        key: ValueKey('mistake-delete-$text'),
                        tooltip: '$textを削除',
                        icon: const Icon(Icons.delete_outline, size: 20),
                        onPressed: () => _run(
                          () => _changeMistakes(
                            widget.store,
                            id,
                            (list) => list.where((t) => t != text).toList(),
                          ),
                        ),
                      ),
                    ],
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: ValueKey('mistake-add-$id'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.only(right: 12),
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: () => _addMistake(word),
                    icon: const Icon(Icons.add, size: 20),
                    label: const FitText('間違って出る言葉を追加'),
                  ),
                ),
              ],
            ),
          ),
        const Divider(height: 1),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final words = registeredWords(widget.store.state.settings);
    return Scaffold(
      appBar: AppBar(
        bottom: const SettingsDivider(),
        title: const FitText('言葉の登録'),
        actions: [
          IconButton(
            key: const ValueKey('word-undo'),
            tooltip: '元に戻す',
            onPressed: !_working && _history.canUndo
                ? () => _run(_history.undo)
                : null,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            key: const ValueKey('word-redo'),
            tooltip: '元に戻した操作をもう一度行う',
            onPressed: !_working && _history.canRedo
                ? () => _run(_history.redo)
                : null,
            icon: const Icon(Icons.redo_rounded),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    key: const ValueKey('word-list'),
                    padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _fit(
                          const Text(
                            'よく使う言葉を登録すると\n音声入力でその言葉になります',
                            style: TextStyle(height: 1.45),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _fit(
                          const Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.warning_rounded,
                                color: Color(0xffe9ad00),
                                size: 20,
                              ),
                              SizedBox(width: 8),
                              Text(
                                '違う言葉で出てしまう時は\n言葉を開いてその言葉も登録してください',
                                style: TextStyle(height: 1.45),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        SwitchListTile(
                          key: const ValueKey('word-ask'),
                          contentPadding: EdgeInsets.zero,
                          value: asksFixedWords(widget.store.state.settings),
                          onChanged: _working
                              ? null
                              : (value) => _run(
                                  () => widget.store.updateSettings(
                                    (_) => {askFixedWordsKey: value},
                                  ),
                                ),
                          title: const FitText('直した言葉の登録を聞く'),
                          subtitle: const FitText('音声の文章を直してOKを押した時'),
                        ),
                        const Divider(height: 1),
                        if (words.isEmpty) const _Sample(),
                        for (final word in words) _item(word),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const ValueKey('word-add'),
                      style: FilledButton.styleFrom(
                        textStyle: Theme.of(context).textTheme.labelLarge,
                      ),
                      onPressed: () => _edit(),
                      icon: const Icon(Icons.add),
                      label: const FitText('言葉を追加'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows what an entry looks like until the first word is registered.
class _Sample extends StatelessWidget {
  const _Sample();
  @override
  Widget build(BuildContext context) {
    final muted = DiaryTheme.colours(context).muted;
    return Column(
      key: const ValueKey('word-sample'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          textColor: muted,
          title: const FitText('例　優菜'),
          subtitle: const FitText('ゆうな'),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 16, bottom: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FitText(
                '間違って出る言葉',
                style: TextStyle(color: muted, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              FitText('優奈', style: TextStyle(color: muted)),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

// Keep each line whole when the text size is large.
Widget _fit(Widget child) => FittedBox(
  fit: BoxFit.scaleDown,
  alignment: Alignment.centerLeft,
  child: child,
);

Future<void> _changeMistakes(
  DiaryStore store,
  String id,
  List<String> Function(List<String>) change,
) => WordHistory.of(store).change(
  (words) => [
    for (final word in words)
      word.id == id
          ? RegisteredWord(word.word, word.reading, change(word.mistakes))
          : word,
  ],
);

class _WordDialog extends StatefulWidget {
  const _WordDialog({required this.store, this.word});
  final DiaryStore store;
  final RegisteredWord? word;
  @override
  State<_WordDialog> createState() => _WordDialogState();
}

class _WordDialogState extends State<_WordDialog> {
  late final _word = TextEditingController(text: widget.word?.word);
  late final _reading = TextEditingController(text: widget.word?.reading);
  final _next = FocusNode();
  String? _wordError, _readingError, _saveError;
  bool _busy = false;
  @override
  void dispose() {
    _word.dispose();
    _reading.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _write() async {
    if (_busy) return;
    final word = cleanWord(_word.text), reading = cleanReading(_reading.text);
    final old = widget.word?.id;
    final others = registeredWords(widget.store.state.settings)
        .where((w) => w.id != old);
    final optional = reading.isEmpty && !needsReading(word);
    final taken = !optional && others.any((w) => w.reading == reading);
    final twice = others.any(
      (w) => w.word == word && (optional || w.reading.isEmpty),
    );
    final mistaken = others.any(
      (w) => w.mistakes.any((t) => mistakeKey(t) == mistakeKey(word)),
    );
    final misread = others.any(
      (w) => w.mistakes.any((t) => mistakeKey(t) == reading),
    );
    setState(() {
      _saveError = null;
      _wordError = word.isEmpty
          ? '言葉を入力してください'
          : !validWord(word)
          ? '$wordLength文字までです'
          : mistaken
          ? '間違って出る言葉に\n登録されています'
          : twice
          ? 'すでに登録されています'
          : null;
      _readingError = optional || (word.isEmpty && reading.isEmpty)
          ? null
          : reading.isEmpty
          ? 'ふりがなを入力してください'
          : reading.length > wordLength
          ? '$wordLength文字までです'
          : !validReading(reading)
          ? 'ひらがな2文字以上で\n入力してください'
          : taken
          ? '同じふりがなの言葉があります'
          : misread
          ? '間違って出る言葉に\n登録されています'
          : null;
    });
    if (_wordError != null || _readingError != null) return;
    setState(() => _busy = true);
    try {
      await WordHistory.of(widget.store).change((words) {
        final at = words.indexWhere((w) => w.id == old);
        final item = RegisteredWord(word, reading, [
          if (at >= 0)
            ...words[at].mistakes.where(
              (text) => mistakeKey(text) != mistakeKey(word),
            ),
        ]);
        at >= 0 ? words[at] = item : words.add(item);
        return words;
      });
      if (mounted) Navigator.pop(context, reading.isEmpty ? word : reading);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _saveError = '保存できませんでした\nもう一度お試しください';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    title: FitText(widget.word == null ? '言葉を追加' : '登録した言葉'),
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('word-text'),
            controller: _word,
            autofocus: widget.word == null,
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => _next.requestFocus(),
            decoration: InputDecoration(
              labelText: '言葉',
              errorText: _wordError,
              errorMaxLines: 2,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const ValueKey('word-reading'),
            controller: _reading,
            focusNode: _next,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              labelText: 'ふりがな',
              errorText: _readingError,
              errorMaxLines: 2,
            ),
          ),
          if (_saveError != null) ...[
            const SizedBox(height: 12),
            Text(
              _saveError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
    ),
    // Equal widths keep each button's touch area the same and apart.
    actions: [
      Row(
        children: [
          _action('word-cancel', 'キャンセル', () => Navigator.pop(context)),
          _action('word-save', widget.word == null ? '登録' : '保存', _write),
        ],
      ),
    ],
  );

  Widget _action(String key, String label, VoidCallback onPressed) =>
      _dialogAction(key, label, _busy ? null : onPressed);
}

/// Offers to register a word corrected after speaking. Returns the words to
/// use from now on.
Future<List<RegisteredWord>> offerWord(
  BuildContext context,
  DiaryStore store,
  WordFix fix,
) async {
  await showDialog<void>(
    context: context,
    builder: (_) => fix.wrong
        ? _WrongDialog(store: store, fix: fix)
        : _FixDialog(store: store, fix: fix),
  );
  return registeredWords(store.state.settings);
}

class _FixDialog extends StatefulWidget {
  const _FixDialog({required this.store, required this.fix});
  final DiaryStore store;
  final WordFix fix;
  @override
  State<_FixDialog> createState() => _FixDialogState();
}

class _FixDialogState extends State<_FixDialog> {
  late final _reading = TextEditingController(text: widget.fix.reading);
  late final _known = registeredWords(widget.store.state.settings)
      .any((w) => w.word == widget.fix.word);
  late final _ask =
      !widget.fix.kana && !_known && needsReading(widget.fix.word);
  String? _error;
  bool _busy = false;
  @override
  void dispose() {
    _reading.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final fix = widget.fix;
    final reading = fix.kana
        ? toHiragana(fix.heard)
        : _ask
        ? cleanReading(_reading.text)
        : '';
    if (_ask) {
      final taken = registeredWords(widget.store.state.settings)
          .any((w) => w.reading == reading);
      final error = reading.isEmpty
          ? 'ふりがなを入力してください'
          : reading.length > wordLength
          ? '$wordLength文字までです'
          : !validReading(reading)
          ? 'ひらがな2文字以上で\n入力してください'
          : taken
          ? '同じふりがなの言葉があります'
          : null;
      setState(() => _error = error);
      if (error != null) return;
    }
    setState(() => _busy = true);
    try {
      await WordHistory.of(widget.store).change((words) {
        final at = words.indexWhere((w) => w.word == fix.word);
        if (at < 0) {
          words.add(
            RegisteredWord(fix.word, reading, [if (!fix.kana) fix.heard]),
          );
        } else {
          final old = words[at];
          words[at] = RegisteredWord(old.word, old.reading, [
            ...old.mistakes,
            fix.heard,
          ]);
        }
        return words;
      });
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '保存できませんでした\nもう一度お試しください';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      title: const FitText('次からこう出しますか？', textAlign: TextAlign.center),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FitText(
              '${widget.fix.heard} → ${widget.fix.word}',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge,
            ),
            if (_ask) ...[
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('fix-reading'),
                controller: _reading,
                autofocus: widget.fix.reading.isEmpty,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: '${widget.fix.word}のふりがな',
                  errorText: _error,
                  errorMaxLines: 2,
                ),
              ),
            ] else if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 14),
            const FitText('設定の「言葉の登録」で変更できます', textAlign: TextAlign.center),
          ],
        ),
      ),
      actions: [
        Row(
          children: [
            _dialogAction(
              'fix-no',
              'いいえ',
              _busy ? null : () => Navigator.pop(context),
            ),
            _dialogAction('fix-yes', '登録', _busy ? null : _save),
          ],
        ),
      ],
    );
  }
}

/// Asks whether an entry that changed a word it should not is still wanted.
class _WrongDialog extends StatefulWidget {
  const _WrongDialog({required this.store, required this.fix});
  final DiaryStore store;
  final WordFix fix;
  @override
  State<_WrongDialog> createState() => _WrongDialogState();
}

class _WrongDialogState extends State<_WrongDialog> {
  String? _error;
  bool _busy = false;

  Future<void> _remove() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await WordHistory.of(widget.store).change(
        (words) => [
          for (final word in words)
            word.word == widget.fix.word
                ? RegisteredWord(word.word, word.reading, [
                    ...word.mistakes.where((text) => text != widget.fix.heard),
                  ])
                : word,
        ],
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '保存できませんでした\nもう一度お試しください';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      title: const FitText('この登録を消しますか？', textAlign: TextAlign.center),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FitText(
              '${widget.fix.heard} → ${widget.fix.word}',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 14),
            const FitText('登録してあるので変わりました', textAlign: TextAlign.center),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        Row(
          children: [
            _dialogAction(
              'wrong-no',
              'いいえ',
              _busy ? null : () => Navigator.pop(context),
            ),
            _dialogAction('wrong-yes', '消す', _busy ? null : _remove),
          ],
        ),
      ],
    );
  }
}

Widget _dialogAction(String key, String label, VoidCallback? onPressed) =>
    Expanded(
      child: TextButton(
        key: ValueKey(key),
        style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
        onPressed: onPressed,
        child: FitText(label),
      ),
    );

/// Adds one spelling at a time, so no separator has to be explained.
class _MistakeDialog extends StatefulWidget {
  const _MistakeDialog({required this.store, required this.word});
  final DiaryStore store;
  final RegisteredWord word;
  @override
  State<_MistakeDialog> createState() => _MistakeDialogState();
}

class _MistakeDialogState extends State<_MistakeDialog> {
  final _text = TextEditingController();
  String? _error;
  bool _busy = false;
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final text = cleanWord(_text.text);
    final words = registeredWords(widget.store.state.settings);
    final error = text.isEmpty
        ? '言葉を入力してください'
        : text.length > wordLength
        ? '$wordLength文字までです'
        : !validMistake(text)
        ? text.length < 2
              ? '漢字のほかは\n2文字以上で入力してください'
              : '数字や記号だけでは\n登録できません'
        : words.any((w) => mistakeKey(w.word) == mistakeKey(text))
        ? '登録した言葉と同じです'
        : words.any((w) => w.reading == mistakeKey(text))
        ? '登録したふりがなと同じです'
        : words.any(
            (w) => w.mistakes.any((t) => mistakeKey(t) == mistakeKey(text)),
          )
        ? 'すでに登録されています'
        : null;
    setState(() {
      _error = error;
      _busy = error == null;
    });
    if (error != null) return;
    try {
      await _changeMistakes(
        widget.store,
        widget.word.id,
        (list) => [...list, text],
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '保存できませんでした\nもう一度お試しください';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    title: const FitText('間違って出る言葉', textAlign: TextAlign.center),
    content: SizedBox(
      width: 400,
      child: TextField(
        key: const ValueKey('mistake-text'),
        controller: _text,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(errorText: _error, errorMaxLines: 2),
      ),
    ),
    actions: [
      Row(
        children: [
          _dialogAction(
            'mistake-cancel',
            'キャンセル',
            _busy ? null : () => Navigator.pop(context),
          ),
          _dialogAction('mistake-save', '登録', _busy ? null : _save),
        ],
      ),
    ],
  );
}
