import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../services/voice_input.dart';

class DiaryInputResult {
  const DiaryInputResult(this.text, {required this.accepted});
  final String text;
  final bool accepted;
}

/// The editor lends its single native voice owner. Only this temporary buffer
/// changes before OK; the original diary remains untouched by redo or close.
class DiaryInputModal extends StatefulWidget {
  const DiaryInputModal({
    super.key,
    required this.mode,
    required this.baseline,
    required this.initialText,
    required this.voice,
    required this.onDraft,
    this.onAccepting,
  });
  final VoidCallback? onAccepting;
  final String mode, baseline, initialText;
  final VoiceInput voice;
  final Future<bool> Function(Map<String, dynamic>) onDraft;
  @override
  State<DiaryInputModal> createState() => _DiaryInputModalState();
}

class _DiaryInputModalState extends State<DiaryInputModal>
    with WidgetsBindingObserver {
  late final TextEditingController _buffer;
  TextEditingController? _frozen;
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _draftTimer;
  bool _operation = false, _canPop = false, _listening = false;
  bool _draftFailed = false, _closingFailed = false;
  bool get _voiceMode => widget.mode == 'voice';
  @override
  void initState() {
    super.initState();
    _buffer = TextEditingController(text: widget.initialText)
      ..addListener(_scheduleDraft);
    widget.voice.addListener(_onVoice);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_voiceMode) {
        _startTake();
      } else {
        _focus.requestFocus();
      }
    });
  }

  void _scheduleDraft() {
    if (_operation) return;
    _closingFailed = false;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 700), _persist);
  }

  Future<bool> _persist() async {
    final saved = await widget.onDraft({
      'mode': widget.mode,
      'baseline': widget.baseline,
      'text': _buffer.text,
      'accepted': false,
    });
    if (mounted && _draftFailed == saved) setState(() => _draftFailed = !saved);
    return saved;
  }

  void _onVoice() {
    if (!mounted) return;
    if (_listening) {
      final text = widget.voice.text;
      if (_buffer.text != text) {
        _buffer.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
    setState(() {});
  }

  void _startTake() {
    if (!mounted || !_voiceMode || widget.voice.active || widget.voice.busy) {
      return;
    }
    _listening = true;
    unawaited(
      widget.voice.start(
        _buffer.text,
        selectionStart: _buffer.text.length,
        selectionEnd: _buffer.text.length,
      ),
    );
  }

  Future<void> _stop() async {
    await widget.voice.stop();
    _onVoice();
    _listening = false;
  }

  Future<void> _finish(bool accepted) async {
    if (_operation) return;
    setState(() => _operation = true);
    if (accepted) {
      // Keep the visible transcript stable while the recognizer flushes its
      // final event into the separate buffer used for persistence.
      _frozen = TextEditingController.fromValue(_buffer.value);
      widget.onAccepting?.call();
    }
    _draftTimer?.cancel();
    await _stop();
    if (!mounted) return;
    final saved = await _persist();
    if (!mounted) return;
    if (!saved && !accepted) {
      setState(() {
        _operation = false;
        _closingFailed = true;
      });
      return;
    }
    _focus.unfocus();
    setState(() => _canPop = true);
    Navigator.pop(context, DiaryInputResult(_buffer.text, accepted: accepted));
  }

  Future<void> _redo() async {
    if (_operation) return;
    setState(() => _operation = true);
    _draftTimer?.cancel();
    await _stop();
    if (!mounted) return;
    _buffer.value = TextEditingValue(
      text: widget.baseline,
      selection: TextSelection.collapsed(offset: widget.baseline.length),
    );
    await _persist();
    if (!mounted) return;
    setState(() => _operation = false);
    if (_voiceMode) {
      _startTake();
    } else {
      _focus.requestFocus();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;
    if (state == AppLifecycleState.inactive && widget.voice.preparing) {
      unawaited(_persist());
      return;
    }
    unawaited(() async {
      await _stop();
      await _persist();
    }());
  }

  @override
  Widget build(BuildContext context) {
    final voice = widget.voice;
    final status = _operation
        ? '入力を整理しています…'
        : voice.active && !voice.recognizing
        ? '音声入力を準備しています'
        : voice.active
        ? '音声入力中…'
        : voice.message ?? '音声入力は停止しています';
    return PopScope(
      canPop: _canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_finish(false));
      },
      child: Dialog(
        key: const ValueKey('input-modal'),
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        child: SizedBox(
          width: 520,
          height: 440,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _voiceMode ? '音声入力' : '手入力',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (_draftFailed)
                        Flexible(
                          child: TextButton(
                            key: const ValueKey('draft-retry'),
                            onPressed: _operation
                                ? null
                                : () => _closingFailed
                                      ? _finish(false)
                                      : _persist(),
                            child: const FittedBox(child: Text('保存失敗・再試行')),
                          ),
                        ),
                      IconButton(
                        key: const ValueKey('input-close'),
                        tooltip: '閉じる・書きかけを残す',
                        onPressed: _operation ? null : () => _finish(false),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                if (_voiceMode)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.mic_none),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            status,
                            key: const ValueKey('voice-status'),
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: TextField(
                    key: const ValueKey('modal-input'),
                    controller: _frozen ?? _buffer,
                    focusNode: _focus,
                    scrollController: _scroll,
                    autofocus: !_voiceMode,
                    readOnly: _voiceMode || _operation,
                    showCursor: !_voiceMode,
                    enableInteractiveSelection: !_voiceMode,
                    expands: true,
                    minLines: null,
                    maxLines: null,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    textAlignVertical: TextAlignVertical.top,
                    decoration: InputDecoration(
                      labelText: '日記の内容',
                      hintText: _voiceMode ? '話した言葉がここに表示されます' : 'ここに入力',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 56,
                  child: Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          key: const ValueKey('input-redo'),
                          onPressed: _operation ? null : _redo,
                          child: const Text('やり直す'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('input-ok'),
                          onPressed: _operation ? null : () => _finish(true),
                          child: const Text('OK'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.voice.removeListener(_onVoice);
    if (widget.voice.active || widget.voice.busy) {
      unawaited(widget.voice.stop());
    }
    _frozen?.dispose();
    _buffer.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }
}
