import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show LongPressGestureRecognizer;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart'
    show UndoDirection, UndoManager, UndoManagerClient;

import 'dart:math' as math;

import 'diary_scene.dart';
import 'fit_text.dart';
import 'theme_catalog.dart';
import 'theme.dart';

import 'package:material_ui/material_ui.dart';

import '../domain/word_book.dart';
import '../domain/word_fix.dart';
import '../domain/voice_noise.dart';
import '../services/voice_input.dart';
import '../services/subscription.dart';

class DiaryInputResult {
  const DiaryInputResult(this.text, {required this.accepted});
  final String text;
  final bool accepted;
}

/// The editor lends its single native voice owner. Only this temporary buffer
/// changes before OK; the original diary remains untouched by redo or close.
/// Asks before text that exists nowhere else is thrown away.
Future<bool> confirmDiscard(
  BuildContext context, {
  required String warning,
  required String stay,
  required String leave,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const FitText('保存していない日記があります'),
        content: Text(warning),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(stay),
          ),
          TextButton(
            key: const ValueKey('discard-unsaved'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(leave),
          ),
        ],
      ),
    ) ??
    false;

class DiaryInputModal extends StatefulWidget {
  const DiaryInputModal({
    super.key,
    required this.mode,
    required this.baseline,
    required this.initialText,
    required this.voice,
    required this.portrait,
    required this.scene,
    required this.character,
    this.onAccepting,
    this.onKeepInput,
    this.words = const [],
    this.tip,
    this.onWordFixed,
  });

  /// Asks whether to register a corrected word, and gives the words to use.
  final Future<List<RegisteredWord>> Function(BuildContext, WordFix)?
  onWordFixed;
  final String? tip;
  final List<RegisteredWord> words;
  final Future<void> Function(String)? onAccepting;
  final VoidCallback? onKeepInput;
  final String mode, baseline, initialText, character;
  final DiarySceneLayout scene;
  final VoiceInput voice;
  final Widget Function(double height) portrait;
  @override
  State<DiaryInputModal> createState() => _DiaryInputModalState();
}

class _DiaryInputModalState extends State<DiaryInputModal>
    with WidgetsBindingObserver, UndoManagerClient {
  late final TextEditingController _buffer;
  TextEditingController? _frozen;
  final _focus = FocusNode();
  final _scroll = ScrollController();
  bool _pausing = false;
  bool _operation = false, _canPop = false, _listening = false;
  // The text before each take. The first one is where this visit started.
  late final _takes = [widget.baseline];
  // The time already used when each of those texts was reached.
  final _takeUsed = [Duration.zero];
  bool _foreground = true;
  final _elapsed = Stopwatch();
  Duration _minimumUsed = Duration.zero;
  Duration _usedBefore = Duration.zero;
  Duration get _usedTime {
    final used = _usedBefore + _elapsed.elapsed;
    return used > _minimumUsed ? used : _minimumUsed;
  }

  Timer? _deadline, _ticker, _waiting;

  // Nothing is charged for silence, but the microphone is not left open.
  static const _patience = Duration(seconds: 60);
  late final Subscription _billing = subscription;
  bool _used = false;
  bool _paidTake = false;
  Duration get _limit => Duration(seconds: _billing.active ? 300 : 60);
  Duration get _remaining => _limit - _usedTime;
  bool get _canStart => _remaining > Duration.zero;
  bool _editing = false;
  final _voiceField = GlobalKey();
  void _beginEdit() {
    if (_operation || !_used || _listening || _editing) return;
    _resetEdits();
    setState(() => _editing = true);
    // Request focus on the mounted editor, including taps on the pen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _editing && !_focus.hasFocus) _focus.requestFocus();
    });
  }

  // Lifting the finger inside the bubble opens the editor, however long it was
  // held. Only a gesture that actually scrolled the words is left alone.
  final _bubble = GlobalKey();
  int? _press;
  double _pressOffset = 0;
  double get _offset => _scroll.hasClients ? _scroll.offset : 0;
  void _bubbleDown(PointerDownEvent e) {
    _press = _press == null ? e.pointer : -1;
    _pressOffset = _offset;
  }

  void _bubbleUp(PointerUpEvent e) {
    final own = _press == e.pointer;
    _press = null;
    final box = _bubble.currentContext?.findRenderObject() as RenderBox?;
    if (!own ||
        box == null ||
        !(Offset.zero & box.size).contains(box.globalToLocal(e.position)) ||
        (_offset - _pressOffset).abs() > 1) {
      return;
    }
    _beginEdit();
  }

  // Claim a held press before the field does, or it would select a word that
  // the next key would then replace.
  late final _holdGestures = <Type, GestureRecognizerFactory>{
    LongPressGestureRecognizer:
        GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
          () => LongPressGestureRecognizer(
            duration: const Duration(milliseconds: 400),
          ),
          (press) => press.onLongPress = () {},
        ),
  };

  // Steps made with the keyboard since this edit began. The first one is the
  // spoken text, so undo can never go behind it and erase what was said.
  final _edits = <TextEditingValue>[];
  int _editAt = 0;
  bool _stepping = false;
  Timer? _editGroup;
  @override
  bool get canUndo =>
      _editing &&
      !_operation &&
      _edits.isNotEmpty &&
      (_editAt > 0 || _buffer.text != _edits[_editAt].text);
  @override
  bool get canRedo =>
      _editing &&
      !_operation &&
      _edits.isNotEmpty &&
      _editAt < _edits.length - 1 &&
      _buffer.text == _edits[_editAt].text;

  void _resetEdits() {
    _editGroup?.cancel();
    _edits
      ..clear()
      ..add(_buffer.value.copyWith(composing: TextRange.empty));
    _editAt = 0;
    _typed.clear();
  }

  void _recordEdit() {
    if (!_editing || _stepping || _operation || _edits.isEmpty) return;
    final value = _buffer.value;
    final typing = value.composing.isValid && !value.composing.isCollapsed;
    _typed.see(
      value.text,
      typing ? value.composing.start : null,
      typing ? value.composing.end : null,
      value.selection.extentOffset,
    );
    // Unconfirmed kana become one step once the conversion is settled.
    if (typing) return;
    _commitEdit();
    _ownPlatformUndo();
  }

  void _commitEdit() {
    if (_buffer.text == _edits[_editAt].text) return;
    final value = _buffer.value.copyWith(composing: TextRange.empty);
    _edits.removeRange(_editAt + 1, _edits.length);
    // Holding delete or typing quickly makes one step, not one per letter.
    if (_editAt > 0 && (_editGroup?.isActive ?? false)) {
      _edits[_editAt] = value;
    } else {
      _edits.add(value);
      _editAt++;
      _editGroup = Timer(const Duration(milliseconds: 500), () {});
    }
  }

  void _step(int by) {
    _editGroup?.cancel();
    _editAt += by;
    _stepping = true;
    _buffer.value = _edits[_editAt];
    _stepping = false;
    _focus.requestFocus();
    _ownPlatformUndo();
    setState(() {});
  }

  @override
  void undo() {
    if (!canUndo) return;
    _editGroup?.cancel();
    _commitEdit();
    _step(-1);
  }

  @override
  void redo() {
    if (canRedo) _step(1);
  }

  @override
  void handlePlatformUndo(UndoDirection direction) =>
      direction == UndoDirection.undo ? undo() : redo();

  // The text field keeps its own history, which includes the words as they
  // were being recognized. Send the shake and three-finger gestures here.
  void _ownPlatformUndo() {
    if (_focus.hasFocus) {
      UndoManager.client = this;
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        UndoManager.setUndoState(canUndo: canUndo, canRedo: canRedo);
      }
    } else if (UndoManager.client == this) {
      UndoManager.client = null;
    }
  }

  void _applyEdit() {
    if (_operation || !_editing) return;
    _focus.unfocus();
    setState(() => _editing = false);
    if (_edits.isNotEmpty) unawaited(_offerWord(_edits.first.text));
  }

  late List<RegisteredWord> _words = widget.words;
  final _typed = TypedReadings();

  // Asked once for each correction while the app is running.
  static final _asked = <WordFix>{};
  Future<void> _offerWord(String before) async {
    final ask = widget.onWordFixed;
    final after = _buffer.text;
    // One question for each corrected word, in the order they were written.
    while (mounted && ask != null && _billing.active) {
      final fix =
          findWordFix(
            before,
            after,
            words: _words,
            typed: _typed,
            declined: _asked,
          ) ??
          findWrongWord(before, after, words: _words, declined: _asked);
      if (fix == null) return;
      _asked.add(fix);
      _words = await ask(context, fix);
    }
  }

  void _stopClock() {
    _waiting?.cancel();
    _waiting = null;
    _elapsed.stop();
    _deadline?.cancel();
    _ticker?.cancel();
  }

  void _accessChanged() {
    if (!mounted) return;
    if (_listening && !_billing.active && _paidTake) {
      unawaited(_pause());
    }
    setState(() {});
  }

  void _syncClock() {
    if (!widget.voice.recognizing || !_listening || _operation) {
      _stopClock();
      return;
    }
    if (_elapsed.isRunning) return;
    // The time counts from the first words, so the advice can be read.
    if (!widget.voice.heard) {
      _waiting ??= Timer(_patience, () {
        if (mounted && _listening) unawaited(_pause());
      });
      return;
    }
    _waiting?.cancel();
    _waiting = null;
    final startedAt = _usedTime;
    final cap = _limit;
    _elapsed.start();
    _deadline = Timer(_remaining, () {
      _minimumUsed = cap;
      if (mounted && _listening) unawaited(_pause());
    });
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      _minimumUsed = startedAt + Duration(seconds: timer.tick);
      if (!mounted) return;
      if (_paidTake && !_billing.active) {
        unawaited(_pause());
      } else {
        setState(() {});
      }
    });
  }

  bool get _voiceMode => widget.mode == 'voice';
  // Choosing voice input is the request to listen. Show the gauge from the
  // first frame, not a start microphone that would only flash past.
  late bool _opening = _voiceMode;
  @override
  void initState() {
    super.initState();
    _buffer = TextEditingController(text: widget.initialText);
    widget.voice.addListener(_onVoice);
    if (_voiceMode) {
      _billing.addListener(_accessChanged);
      _buffer.addListener(_recordEdit);
    }
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_voiceMode) {
        _focus.requestFocus();
      } else {
        // Registered after the text field's own listener so this one wins.
        _focus.addListener(_ownPlatformUndo);
        _startTake();
        if (!_listening) setState(() => _opening = false);
      }
    });
  }

  void _onVoice() {
    if (!mounted) return;
    if (widget.voice.recognizing || !widget.voice.active) _opening = false;
    if (_listening) {
      _syncClock();
      final text = widget.voice.text;
      if (_buffer.text != text) {
        _buffer.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
      if (!widget.voice.active) {
        _listening = false;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_focus.hasFocus && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
    setState(() {});
  }

  void _startTake() {
    if (!mounted ||
        _operation ||
        !_foreground ||
        !_canStart ||
        !_voiceMode ||
        widget.voice.active ||
        widget.voice.busy) {
      return;
    }
    _focus.unfocus();
    _paidTake = _billing.active;
    _used = true;
    if (_takes.last != _buffer.text) {
      _takes.add(_buffer.text);
      _takeUsed.add(_usedTime);
    }
    _listening = true;
    unawaited(
      widget.voice.start(
        _buffer.text,
        remainingMs: _remaining.inMilliseconds.clamp(1, 300000),
        longForm: _paidTake,
        words: _paidTake ? _words : const [],
        selectionStart: _buffer.text.length,
        selectionEnd: _buffer.text.length,
      ),
    );
  }

  Future<void> _stop() async {
    _stopClock();
    await widget.voice.stop();
    _onVoice();
    _listening = false;
  }

  Future<void> _pause() async {
    if (_operation || !_listening) return;
    setState(() => _pausing = _operation = true);
    await _stop();
    if (!mounted) return;
    setState(() => _pausing = _operation = false);
  }

  // The system back action also works while text is present, unlike the
  // on-screen back button. Stop listening first so the last words are kept.
  Future<void> _systemBack() async {
    if (_operation) return;
    if (_listening) await _pause();
    if (!mounted || _operation) return;
    if (_buffer.text.isNotEmpty && _buffer.text != widget.baseline) {
      final discard = await confirmDiscard(
        context,
        warning: 'このまま戻ると消えます',
        stay: '入力を続ける',
        leave: '消して戻る',
      );
      if (!mounted) return;
      if (!discard) {
        widget.onKeepInput?.call();
        return;
      }
    }
    await _finish(false);
  }

  Future<void> _finish(bool accepted) async {
    if (_operation ||
        (accepted &&
            _voiceMode &&
            (_editing || _listening || widget.voice.active))) {
      return;
    }
    setState(() => _operation = true);
    if (accepted) {
      // Keep the visible transcript stable while the recognizer flushes its
      // final event into the separate buffer used for persistence.
      _frozen = TextEditingController.fromValue(_buffer.value);
    }
    await _stop();
    if (!mounted) return;
    _focus.unfocus();
    if (accepted) await widget.onAccepting?.call(_buffer.text);
    if (!mounted) return;
    if (accepted) {
      final route = ModalRoute.of<DiaryInputResult>(context);
      if (route != null && route.isActive) {
        Navigator.of(context)
            .removeRoute(route, DiaryInputResult(_buffer.text, accepted: true));
        return;
      }
    }
    setState(() => _canPop = true);
    Navigator.pop(context, DiaryInputResult(_buffer.text, accepted: accepted));
  }

  Future<void> _redo() async {
    if (_operation) return;
    if (!_voiceMode) {
      // Clear composing text and selection together without touching the saved entry.
      _buffer.clear();
      _focus.requestFocus();
      return;
    }
    setState(() => _operation = true);
    await _stop();
    if (!mounted) return;
    // Undo one take at a time so earlier takes never vanish together.
    while (_takes.length > 1 && _takes.last == _buffer.text) {
      _takes.removeLast();
      _takeUsed.removeLast();
    }
    // Undone words give their time back, so speaking again works at once.
    _elapsed.reset();
    _usedBefore = _minimumUsed = _takeUsed.last;
    _buffer.value = TextEditingValue(
      text: _takes.last,
      selection: TextSelection.collapsed(offset: _takes.last.length),
    );
    if (!mounted) return;
    setState(() => _operation = false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) return;
    if (state == AppLifecycleState.inactive &&
        widget.voice.preparing &&
        !widget.voice.recognizing) {
      return;
    }
    if (_operation) return;
    if (_voiceMode && _listening) {
      unawaited(_pause());
      return;
    }
    unawaited(_stop());
  }

  // While the keyboard is still closing this must not leave the whole screen.
  Widget _back(BuildContext context, {bool overlay = false}) => TextButton(
    key: const ValueKey('input-close'),
    style: _voiceMode && !_editing
        ? null
        : TextButton.styleFrom(
            foregroundColor: DiaryTheme.colours(context).muted,
          ),
    onPressed: _operation
        ? null
        : _editing || overlay
        ? _applyEdit
        : () => _finish(false),
    child: const FittedBox(fit: BoxFit.scaleDown, child: Text('戻る')),
  );

  Widget _steps() => Row(
    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
    children: [
      IconButton(
        key: const ValueKey('edit-undo'),
        tooltip: '元に戻す',
        onPressed: canUndo ? undo : null,
        icon: const Icon(Icons.undo_rounded, size: 28),
      ),
      IconButton(
        key: const ValueKey('edit-redo'),
        tooltip: '元に戻した操作をもう一度行う',
        onPressed: canRedo ? redo : null,
        icon: const Icon(Icons.redo_rounded, size: 28),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final voice = widget.voice;
    final finishing = _frozen == null && (_operation || voice.ending);
    final status = finishing
        ? '音声を確定中'
        : voice.recognizing
        ? '聞き取り中'
        : voice.active
        ? '音声入力を準備しています'
        : _remaining <= Duration.zero
        ? '上限に達しました'
        : !_used
        ? '待機中'
        : '停止中';
    final tight =
        _voiceMode && (_editing || MediaQuery.viewInsetsOf(context).bottom > 0);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.paddingOf(context);
    const editorHeight = 440.0;
    final availableBottom =
        MediaQuery.sizeOf(context).height - keyboard - safe.bottom;
    final editorBottom = math.min(
      availableBottom - 16,
      (safe.top + availableBottom + editorHeight) / 2,
    );
    final scene = widget.scene;
    final showMessage =
        _voiceMode &&
        !voice.active &&
        _used &&
        voice.message != null &&
        !tight &&
        !_operation;
    final inlineVoice = _voiceMode && !tight;
    final undo =
        _voiceMode &&
        _buffer.text.isNotEmpty &&
        _takes.any((text) => text != _buffer.text);
    final enabled = !finishing && (voice.active || (_canStart && !voice.busy));
    final action = voice.active
        ? '停止'
        : _canStart
        ? !_used
              ? '音声入力を開始'
              : '続けて話す'
        : '';
    final label = finishing || action.isEmpty ? status : '$status　$action';
    final theme = Theme.of(context);
    final hintStyle = TextStyle(
      color: hintInk(
        theme.textTheme.bodyLarge?.color ?? theme.colorScheme.onSurface,
        DiaryTheme.colours(context).card,
      ),
      fontSize: inlineVoice ? 16 : null,
      height: inlineVoice ? 1.45 : null,
    );
    final accent = DiaryTheme.colours(context).accent;
    final micColor = voiceControlInk(
      accent,
      theme.scaffoldBackgroundColor,
      theme.colorScheme.surface,
    );
    // The time is used up, so the microphone cannot be started again.
    final spent = _used && !voice.active && !_canStart;
    final startColor = spent
        ? theme.colorScheme.onSurface.withValues(alpha: .45)
        : micColor;
    // Keep the gauge mounted until the final transcript and stop callback
    // have both arrived. Never show the start microphone in between.
    final showGauge = _opening || voice.recognizing || voice.ending || _pausing;
    final stopped = _used && !voice.active && !_listening && !finishing;
    final showPen = inlineVoice && stopped;
    const diameter = 124.0;
    final sideWidth = math.min(74.0, (scene.width - diameter) / 2 - 6);
    // Keep the same editable state and iOS text input connection when
    // moving from the comment bubble into the keyboard overlay.
    final field = Stack(
      key: _voiceMode ? _voiceField : null,
      fit: StackFit.expand,
      children: [
        TextField(
          key: const ValueKey('modal-input'),
          controller: _frozen ?? _buffer,
          focusNode: _focus,
          scrollController: _scroll,
          autofocus: !_voiceMode,
          readOnly: _listening || _operation || (_voiceMode && !_used),
          style: inlineVoice
              ? const TextStyle(fontSize: 16, height: 1.45)
              : null,
          showCursor: !_listening && !_operation,
          enableInteractiveSelection: !_operation,
          onTap: _voiceMode ? _beginEdit : null,
          onChanged: _voiceMode
              ? (value) => setState(() {
                  _editing = true;
                  _ownPlatformUndo();
                })
              : null,
          expands: true,
          minLines: null,
          maxLines: null,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          textAlignVertical: TextAlignVertical.top,
          decoration: InputDecoration(
            border: _voiceMode && !tight ? InputBorder.none : null,
            enabledBorder: _voiceMode && !tight ? InputBorder.none : null,
            focusedBorder: _voiceMode && !tight ? InputBorder.none : null,
            disabledBorder: _voiceMode && !tight ? InputBorder.none : null,
            filled: _voiceMode && !tight ? false : null,
            contentPadding: _voiceMode && !tight
                // Always reserve the pen so stopping never rewraps the text.
                ? const EdgeInsets.fromLTRB(14, 12, 52, 10)
                : null,
            hintMaxLines: 2,
            hintStyle: hintStyle,
            isDense: inlineVoice ? true : null,
            labelText: inlineVoice ? null : '日記の内容',
            // A silent take leaves the stopped transcript visibly empty.
            hintText: inlineVoice ? null : 'ここに入力',
            // A hidden hint still takes part in the layout. Its taller
            // fallback font would push existing words down.
            hint: !inlineVoice || stopped || _buffer.text.isNotEmpty
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FitText(
                        voicePrompts[widget.character] ?? 'ゆっくり話してね',
                        style: hintStyle,
                      ),
                      if (widget.tip != null) ...[
                        const SizedBox(height: 12),
                        FitText(
                          widget.tip!,
                          key: const ValueKey('voice-tip'),
                          style: hintStyle,
                        ),
                      ],
                    ],
                  ),
          ),
        ),
        if (showPen)
          Positioned(
            right: 2,
            bottom: 2,
            child: IconButton(
              key: const ValueKey('voice-edit-pen'),
              tooltip: '本文を編集',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _beginEdit,
            ),
          ),
      ],
    );
    final actions = <Widget>[
      if (_voiceMode && !tight) ...[
        const SizedBox(height: 8),
        SizedBox(
          height: 136,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Semantics(
                label: label,
                button: true,
                enabled: enabled,
                liveRegion: true,
                onTap: showGauge && _listening ? _pause : null,
                child: showGauge
                    ? SizedBox.expand(
                        key: const ValueKey('voice-stop'),
                        child: _ListeningGauge(
                          levels: voice.levels,
                          // Freeze once the system stops listening by itself.
                          onStop: _pause,
                          live: !finishing && !_opening,
                          color: micColor,
                        ),
                      )
                    : IconButton(
                        key: ValueKey(
                          voice.active
                              ? 'voice-stop'
                              : !_used
                              ? 'voice-start'
                              : _canStart
                              ? 'voice-continue'
                              : 'voice-off',
                        ),
                        onPressed: !enabled
                            ? null
                            : voice.active
                            ? () => _pause()
                            : _startTake,
                        style: IconButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: Size.square(diameter),
                          maximumSize: Size.square(diameter),
                          fixedSize: Size.square(diameter),
                          iconSize: diameter,
                          shape: const CircleBorder(),
                        ),
                        icon: Container(
                          width: diameter,
                          height: diameter,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(width: 2.5, color: startColor),
                            color: Theme.of(context).colorScheme.surface,
                          ),
                          child: Icon(
                            spent ? Icons.mic_off_rounded : Icons.mic,
                            color: startColor,
                            size: diameter * .54,
                          ),
                        ),
                      ),
              ),
              if ((!_used && !_opening) || stopped)
                Positioned(
                  left: 0,
                  bottom: 0,
                  width: sideWidth,
                  height: 50,
                  child: stopped && undo
                      ? TextButton(
                          key: const ValueKey('input-redo'),
                          style: TextButton.styleFrom(padding: EdgeInsets.zero),
                          onPressed: _redo,
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: FitText('やり直す'),
                          ),
                        )
                      : _back(context),
                ),
              if (stopped)
                Positioned(
                  right: 0,
                  bottom: 0,
                  width: sideWidth,
                  height: 50,
                  child: FilledButton(
                    key: const ValueKey('input-ok'),
                    style: FilledButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => _finish(true),
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: FitText('保存'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
      if (!inlineVoice) ...[
        const SizedBox(height: 8),
        SizedBox(
          height: 56,
          child: Row(
            children: [
              Expanded(
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _buffer,
                  builder: (context, value, _) => _voiceMode
                      ? canUndo || canRedo
                            ? _steps()
                            : _back(context, overlay: true)
                      : value.text.isEmpty
                      ? _back(context)
                      : TextButton(
                          key: const ValueKey('input-redo'),
                          onPressed: _redo,
                          child: const FitText('やり直す'),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('input-ok'),
                  onPressed: _operation
                      ? null
                      : tight
                      ? _applyEdit
                      : () => _finish(true),
                  child: const Text('OK'),
                ),
              ),
            ],
          ),
        ),
      ],
    ];
    final dialog = Dialog(
      key: const ValueKey('input-modal'),
      insetPadding: const EdgeInsets.all(16),
      child: SizedBox(
        width: 520,
        height: editorHeight,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: field),
              ...actions,
            ],
          ),
        ),
      ),
    );
    return PopScope(
      canPop: _canPop,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (tight) {
          _applyEdit();
          return;
        }
        unawaited(_systemBack());
      },
      child: AbsorbPointer(
        absorbing: _frozen != null,
        child: !_voiceMode
            ? dialog
            : Material(
                type: MaterialType.transparency,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Positioned.fromRect(
                        rect: scene.bodyOrigin & scene.bodySize,
                        child: ColoredBox(
                          color: Theme.of(context).scaffoldBackgroundColor,
                        ),
                      ),
                      Positioned.fromRect(
                        rect: scene.portraitRect,
                        child: ClipRect(
                          clipper: _PortraitClip(
                            tight
                                ? math.max(
                                    0,
                                    scene.portraitRect.bottom - editorBottom,
                                  )
                                : 0,
                          ),
                          child: ExcludeSemantics(
                            child: widget.portrait(scene.portraitHeight),
                          ),
                        ),
                      ),
                      if (!tight) ...[
                        Positioned.fromRect(
                          rect: scene.bubbleRect,
                          child: Listener(
                            key: _bubble,
                            onPointerDown: showPen ? _bubbleDown : null,
                            onPointerUp: showPen ? _bubbleUp : null,
                            onPointerCancel: (_) => _press = null,
                            child: RawGestureDetector(
                              behavior: HitTestBehavior.opaque,
                              excludeFromSemantics: true,
                              gestures: showPen ? _holdGestures : const {},
                              child: DecoratedBox(
                                key: const ValueKey('voice-comment'),
                                decoration: BoxDecoration(
                                  color: DiaryTheme.colours(context).card,
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: DiaryTheme.colours(context).border,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(1),
                                  child: Column(
                                    children: [
                                      if (showMessage)
                                        SizedBox(
                                          height: 36,
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              voice.message!,
                                              textAlign: TextAlign.center,
                                            ),
                                          ),
                                        ),
                                      Expanded(
                                        child: IgnorePointer(
                                          ignoring: _listening,
                                          child: field,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: scene.bubbleRect.left,
                          top: scene.bodyOrigin.dy + scene.controlsTop,
                          width: scene.width,
                          height: scene.actionHeight,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: actions,
                          ),
                        ),
                      ] else ...[
                        GestureDetector(
                          onTap: _applyEdit,
                          child: const ColoredBox(
                            key: ValueKey('voice-shade'),
                            color: Colors.black54,
                          ),
                        ),
                        SafeArea(child: dialog),
                      ],
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopClock();
    _editGroup?.cancel();
    if (UndoManager.client == this) UndoManager.client = null;
    if (_voiceMode) _billing.removeListener(_accessChanged);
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

// Reacts when a finger that came down inside is also lifted inside, whatever
// it did in between and however long it stayed.
class _LiftArea extends StatefulWidget {
  const _LiftArea({required this.onLift, required this.child});
  final VoidCallback onLift;
  final Widget child;
  @override
  State<_LiftArea> createState() => _LiftAreaState();
}

class _LiftAreaState extends State<_LiftArea> {
  int? _pointer;
  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (e) => _pointer = e.pointer,
    onPointerCancel: (_) => _pointer = null,
    onPointerUp: (e) {
      final own = _pointer == e.pointer;
      _pointer = null;
      final box = context.findRenderObject()! as RenderBox;
      if (own &&
          (Offset.zero & box.size).contains(box.globalToLocal(e.position))) {
        widget.onLift();
      }
    },
    child: widget.child,
  );
}

class _ListeningGauge extends StatefulWidget {
  const _ListeningGauge({
    required this.levels,
    required this.live,
    required this.onStop,
    required this.color,
  });
  final bool live;
  final VoidCallback onStop;
  final Stream<double> levels;
  final Color color;
  @override
  State<_ListeningGauge> createState() => _ListeningGaugeState();
}

class _ListeningGaugeState extends State<_ListeningGauge>
    with SingleTickerProviderStateMixin {
  final history = VoiceMeterHistory();
  // Flows for as long as the gauge is shown, including before any speech.
  late final Ticker ticker = createTicker(history.advance);
  late StreamSubscription<double> subscription;
  bool reduceMotion = false;

  final gate = VoiceNoiseGate();

  void sample(double level) {
    if (!widget.live) return;
    final voice = gate.apply(level);
    if (reduceMotion) {
      history.push(voice);
      return;
    }
    history.sample(voice);
  }

  @override
  void initState() {
    super.initState();
    subscription = widget.levels.listen(sample);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) history.columns = VoiceMeterHistory.capacity;
    _flow();
  }

  void _flow() {
    if (reduceMotion || !widget.live) {
      ticker.stop();
    } else if (!ticker.isActive) {
      history.resetClock();
      ticker.start();
    }
  }

  @override
  void didUpdateWidget(_ListeningGauge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.levels != oldWidget.levels) {
      subscription.cancel();
      subscription = widget.levels.listen(sample);
    }
    if (widget.live != oldWidget.live) _flow();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: _LiftArea(
      onLift: widget.onStop,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: 44,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: DiaryTheme.colours(context).accent
                    .withValues(alpha: .09),
                borderRadius: BorderRadius.circular(28),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 6,
                ),
                child: RepaintBoundary(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        key: const ValueKey('voice-wave'),
                        painter: _VoiceWave(
                          history,
                          widget.live
                              ? widget.color
                              : widget.color.withValues(alpha: .2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            right: 6,
            bottom: 0,
            child: Icon(Icons.mic_off_rounded, size: 32, color: widget.color),
          ),
        ],
      ),
    ),
  );
  @override
  void dispose() {
    subscription.cancel();
    ticker.dispose();
    history.dispose();
    super.dispose();
  }
}

// Age zero is the rightmost column. Hold a sparse native sample for
// at most two columns and never synthesize speech from transcription.
class VoiceMeterHistory extends ChangeNotifier {
  static const interval = 50000, capacity = 192;
  final _values = List<double>.filled(capacity, 0);
  int _head = 0, _tick = 0;
  // Columns that have entered from the right since the microphone started.
  int columns = 0;
  double _peak = 0, _held = 0, fraction = 0;
  bool _fresh = false;
  double at(int age) =>
      age >= _values.length ? 0 : _values[(_head - age) % _values.length];

  void resetClock() {
    _tick = 0;
    fraction = _peak = _held = 0;
  }

  void sample(double level) {
    _peak = _fresh ? math.max(_peak, level) : level;
    _fresh = true;
    _held = level;
  }

  void push(double value) {
    _head = (_head + 1) % _values.length;
    _values[_head] = value;
    columns = math.min(columns + 1, _values.length);
    notifyListeners();
  }

  void advance(Duration elapsed) {
    final t = elapsed.inMicroseconds / interval;
    final target = t.floor();
    fraction = t - target;
    if (target == _tick) {
      notifyListeners();
      return;
    }
    _tick = math.max(_tick, target - _values.length);
    while (_tick < target) {
      _tick++;
      push(_peak);
      _fresh = false;
      _peak = _held;
      _held = 0;
    }
  }
}

class _VoiceWave extends CustomPainter {
  _VoiceWave(this.history, this.color) : super(repaint: history);
  final VoiceMeterHistory history;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 5.5;
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3.4;
    final mid = size.height / 2;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (
      int age = 0;
      age < history.columns && age * step < size.width + step;
      age++
    ) {
      final x = size.width - (age + .5 + history.fraction) * step;
      final height = history.at(age) * math.max(0.0, mid - 2);
      if (height == 0) {
        canvas.drawCircle(Offset(x, mid), paint.strokeWidth / 2, paint);
      } else {
        canvas.drawLine(
          Offset(x, mid - height),
          Offset(x, mid + height),
          paint,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VoiceWave old) =>
      old.color != color || old.history != history;
}

class _PortraitClip extends CustomClipper<Rect> {
  const _PortraitClip(this.trim);
  final double trim;
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width, math.max(0.0, size.height - trim));
  @override
  bool shouldReclip(_PortraitClip oldClipper) => trim != oldClipper.trim;
}

const voicePrompts = <String, String>{
  'leon': '僕でよければ聞くよ',
  'miria': 'ゆっくり聞かせてくださいね',
  'himari': '先輩のお話が聞きたいです！',
  'chiyobaa': 'お茶でも飲みながら話そうかね',
  'genjii': 'ゆるりと聞かせておくれ',
  'aoi': 'お好きなところからどうぞ',
  'tsubaki': '静かに耳を傾けますね',
  'yui': 'どこから話してもいいのよ',
  'jiiyamaru': '殿のお話を伺いましょう',
  'pochi': 'お耳をぴんと立ててるワン',
  'nyao': 'のんびり聞くニャ',
  'pandamaru': 'ごろごろしながら聞くパン',
  'pontarou': 'お話を聞く準備は万全です',
  'takeru': '気楽に話してみい',
  'emi': 'なんでも聞くで',
  'lulu': '星を眺める気分で話そう',
  'serina': 'どうぞごゆっくりお話しあそばせ',
  'kaito': 'さあ何から話そうか',
  'haru': '君のペースで聞かせてね',
  'sakura': 'のんびりお話ししようねぇ',
  'hana': 'どんなことがあったのかな？',
  'akane': 'ゆっくり聞かせてくれん？',
  'alice': 'どんなお話が始まるの？',
  'asahi': '君の話に耳を傾けるよ',
  'chikage': 'ふと心に浮かぶことはある？',
  'chitose': 'よろしければお聞かせください',
  'crow': '静かなひとときに何を語ろうか',
  'dorabou': '空の旅の話でもしようか',
  'eve': 'お話を伺ってもよろしいですか？',
  'fukuro': 'さて何から話そうかの',
  'gou': '遠慮はいらんぞ',
  'haneul': '君の声をゆっくり聞かせて',
  'hinata': 'おしゃべりの時間だね！',
  'hiyoko': 'お話聞きたいピヨ',
  'iori': 'どの場面から話そうか？',
  'itsuki': 'まとまってなくてもいいよ',
  'jun': '君の話を静かに聞いているよ',
  'kasumi': 'どんな景色が浮かんだの？',
  'keisuke': '私がゆっくり伺いますね',
  'koharu': 'そなたの話を聞こうぞ',
  'kotaro': '冒険の話を聞かせてほしいな',
  'kureha': 'ねえ何から話しましょうか？',
  'kurumi': '思い出の袋を一緒に開けよう',
  'lilith': 'あなたの話に興味があるの',
  'maou': '我に語りたいことは何だ？',
  'marine': '波の音みたいにゆっくりどうぞ',
  'masato': 'せっかくだし少し話そうか',
  'miirakun': '君の話なら何千年でも聞けるよ',
  'minho': '君のペースで話してみて',
  'mitsuka': 'こっそり聞かせてくれる？',
  'mochikichi': 'もぐもぐしながら聞くね',
  'momoka': 'ねえねえどんな一日だった？',
  'musashi': '拙者がお話を伺うでござる',
  'nagisa': 'なんでも聞いちゃうよ！',
  'natsume': '気になることでもあった？',
  'noah': 'どんなことが心に残った？',
  'nonta': 'のんびりお話ししようよぉ',
  'okanemochi': '値のつかぬ話ほど面白いものじゃ',
  'penta': 'どんな足跡が残りましたか？',
  'pukari': 'ぷかぷか浮かびながら聞くよ',
  'pyoko': 'お耳をすませてるよ',
  'reika': 'あなたのお話を聞かせてね',
  'reina': '何か心に残ってるの？',
  'ren': '君のことをもう少し聞きたいな',
  'riku': '君の話ならいつでも聞くよ',
  'rinka': 'どんな瞬間に心が動いた？',
  'ritsu': '心に残ったことはありますか？',
  'rui': '私が聴き役になるわ',
  'ryu': 'お前の話を聞こう',
  'sae': 'さあ何があったんだい？',
  'sayuri': 'お好きな話から始めましょう',
  'sennin': 'さて何が心に浮かんだかのう？',
  'seojin': '君の言葉で聞いてみたいな',
  'shion': '今も光っている場面はある？',
  'shiromaru': 'そばでゆっくり聞くよ',
  'shizuru': 'どんな音が心に残りましたか？',
  'sora': 'どんな場面を歌にしたい？',
  'souta': 'いつもみたいに話そうぜ',
  'suzu': 'ほなゆっくり聞かせてな',
  'takumi': 'どんな余韻が残っていますか？',
  'yujin': 'どんな気分だったのかな？',
  'yumebaku': '夢に出てきそうな場面はある？',
  'yura': '何色の気持ちが残ったの？',
};
