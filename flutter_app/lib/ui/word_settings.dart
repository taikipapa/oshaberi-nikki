import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../domain/word_book.dart';
import '../services/subscription.dart';
import 'settings_divider.dart';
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

  Future<void> _edit([RegisteredWord? word]) async {
    // The plan can end while this page is open.
    if (!_billing.active) {
      final join = await showPremiumOffer(context, '言葉の登録');
      if (join == true && mounted) await widget.openPlan();
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (_) => _WordDialog(store: widget.store, word: word),
    );
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final words = registeredWords(widget.store.state.settings);
    final full = words.length >= wordLimit;
    return Scaffold(
      appBar: AppBar(
        bottom: const SettingsDivider(),
        title: const Text('言葉の登録'),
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
                            'よく使う言葉を登録すると\n音声入力でその言葉になります\n\n例 ゆうな → 優菜',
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
                                'ひらがなやカタカナで出た時のみです\n別の漢字で出た時は変わりません',
                                style: TextStyle(height: 1.45),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text('${words.length} / $wordLimit個'),
                        const Divider(),
                        for (final word in words)
                          ListTile(
                            key: ValueKey('word-${word.reading}'),
                            contentPadding: EdgeInsets.zero,
                            title: Text(word.word),
                            subtitle: Text(word.reading),
                            trailing: const Icon(Icons.chevron_right, size: 20),
                            onTap: () => _edit(word),
                          ),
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
                      onPressed: full ? null : () => _edit(),
                      icon: const Icon(Icons.add),
                      label: Text(full ? '登録は$wordLimit個までです' : '言葉を追加'),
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

// Keep each line whole when the text size is large.
Widget _fit(Widget child) => FittedBox(
  fit: BoxFit.scaleDown,
  alignment: Alignment.centerLeft,
  child: child,
);

class _WordDialog extends StatefulWidget {
  const _WordDialog({required this.store, this.word});
  final DiaryStore store;
  final RegisteredWord? word;
  @override
  State<_WordDialog> createState() => _WordDialogState();
}

TextStyle _hint(BuildContext context) => TextStyle(
  color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .5),
);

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

  Future<void> _write({required bool delete}) async {
    if (_busy) return;
    final word = cleanWord(_word.text), reading = cleanReading(_reading.text);
    final old = widget.word?.reading;
    if (!delete) {
      final taken = registeredWords(widget.store.state.settings)
          .any((w) => w.reading == reading && w.reading != old);
      setState(() {
        _saveError = null;
        _wordError = word.isEmpty
            ? '言葉を入力してください'
            : !validWord(word)
            ? '$wordLength文字までです'
            : null;
        _readingError = reading.isEmpty
            ? 'ふりがなを入力してください'
            : reading.length > wordLength
            ? '$wordLength文字までです'
            : !validReading(reading)
            ? 'ひらがな2文字以上で\n入力してください'
            : taken
            ? '同じふりがなの言葉があります'
            : null;
      });
      if (_wordError != null || _readingError != null) return;
    }
    setState(() => _busy = true);
    try {
      await widget.store.updateSettings((settings) {
        final item = RegisteredWord(word, reading);
        final words = registeredWords(settings).toList();
        final at = words.indexWhere((w) => w.reading == old);
        if (delete) {
          if (at >= 0) words.removeAt(at);
        } else if (at >= 0) {
          words[at] = item;
        } else {
          if (words.length >= wordLimit) throw StateError('Word limit');
          words.add(item);
        }
        return {wordsKey: storedWords(words)};
      });
      if (mounted) Navigator.pop(context);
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
    title: Text(widget.word == null ? '言葉を追加' : '登録した言葉'),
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
              hintText: '例 優菜',
              hintStyle: _hint(context),
              floatingLabelBehavior: FloatingLabelBehavior.always,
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
              hintText: '例 ゆうな',
              hintStyle: _hint(context),
              floatingLabelBehavior: FloatingLabelBehavior.always,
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
    actions: [
      if (widget.word != null)
        TextButton(
          key: const ValueKey('word-delete'),
          onPressed: _busy ? null : () => _write(delete: true),
          child: const Text('削除'),
        ),
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('キャンセル'),
      ),
      TextButton(
        key: const ValueKey('word-save'),
        onPressed: _busy ? null : () => _write(delete: false),
        child: Text(widget.word == null ? '登録' : '保存'),
      ),
    ],
  );
}
