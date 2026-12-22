import 'dart:async';
import 'dart:math' as math;

import 'theme_catalog.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart' show GestureBinding;

import '../services/voice_input.dart';
import '../services/subscription.dart';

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
    required this.portrait,
    required this.onDraft,
    this.onAccepting,
  });
  final VoidCallback? onAccepting;
  final String mode, baseline, initialText;
  final VoiceInput voice;
  final Widget Function(double height) portrait;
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
  late String _takeBase = widget.baseline;
  bool _foreground = true;
  final _elapsed = Stopwatch();
  Duration _minimumUsed = Duration.zero;
  Duration get _usedTime =>
      _elapsed.elapsed > _minimumUsed ? _elapsed.elapsed : _minimumUsed;
  Timer? _deadline, _ticker;
  late final Subscription _billing = subscription;
  bool _used = false;
  bool _paidTake = false;
  Duration get _limit => Duration(seconds: _billing.active ? 300 : 60);
  Duration get _remaining => _limit - _usedTime;
  bool get _canStart =>
      _remaining > Duration.zero && (!_used || _billing.active);
  bool _editing = false;
  String get _time =>
      '${(_remaining.inMilliseconds / 1000).ceil().clamp(0, 300)}秒';

  void _applyEdit() {
    if (_operation || !_editing) return;
    _focus.unfocus();
    setState(() => _editing = false);
    _draftTimer?.cancel();
    unawaited(_persist());
  }

  void _stopClock() {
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

  bool _draftFailed = false, _closingFailed = false;
  bool get _voiceMode => widget.mode == 'voice';
  @override
  void initState() {
    super.initState();
    _buffer = TextEditingController(text: widget.initialText)
      ..addListener(_scheduleDraft);
    widget.voice.addListener(_onVoice);
    if (_voiceMode) _billing.addListener(_accessChanged);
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
    if (_voiceMode && _listening && _draftTimer?.isActive == true) return;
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
        if (!_operation) {
          _draftTimer?.cancel();
          unawaited(_persist());
        }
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
    _takeBase = _buffer.text;
    _listening = true;
    unawaited(
      widget.voice.start(
        _buffer.text,
        remainingMs: _remaining.inMilliseconds.clamp(1, 300000),
        longForm: _paidTake,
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

  Future<void> _pause({bool edit = false}) async {
    if (_operation || !_listening) return;
    final selection = _buffer.selection;
    setState(() => _operation = true);
    _draftTimer?.cancel();
    await _stop();
    if (!mounted) return;
    setState(() => _operation = false);
    if (edit && _foreground) {
      setState(() => _editing = true);
      if (selection.isValid && selection.end <= _buffer.text.length) {
        _buffer.selection = selection;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _foreground && !_listening && !_operation) {
          _focus.requestFocus();
        }
      });
    }
    await _persist();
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
      text: _takeBase,
      selection: TextSelection.collapsed(offset: _takeBase.length),
    );
    await _persist();
    if (!mounted) return;
    setState(() => _operation = false);
    if (!_voiceMode && _foreground) {
      _focus.requestFocus();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) return;
    if (state == AppLifecycleState.inactive &&
        widget.voice.preparing &&
        !widget.voice.recognizing) {
      unawaited(_persist());
      return;
    }
    if (_operation) return;
    if (_voiceMode && _listening) {
      unawaited(_pause());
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
    final finishing = _operation || voice.ending;
    final status = finishing
        ? '音声を確定中'
        : voice.recognizing
        ? '聞き取り中'
        : voice.active
        ? '音声入力を準備しています'
        : _remaining <= Duration.zero
        ? '上限に達しました'
        : '停止中';
    final tight =
        _voiceMode && (_editing || MediaQuery.viewInsetsOf(context).bottom > 0);
    final enlarged = MediaQuery.textScalerOf(context).scale(16) > 20;
    final showMessage =
        _voiceMode &&
        !voice.active &&
        voice.message != null &&
        !tight &&
        !_operation;
    final normalHeight = enlarged ? 350.0 : 326.0;
    final panelHeight = tight
        ? (MediaQuery.sizeOf(context).height < 650 ? 196.0 : 240.0)
        : normalHeight;
    final undo =
        _voiceMode && _buffer.text != _takeBase && _buffer.text.isNotEmpty;
    final enabled = !finishing && (voice.active || (_canStart && !voice.busy));
    final action = voice.active
        ? '停止'
        : _canStart
        ? '続けて話す'
        : '';
    final label = action.isEmpty ? status : '$status　$action';
    final micColor =
        uiForeground(Theme.of(context).colorScheme.surface) == Colors.white
        ? const Color(0xffffa33c)
        : const Color(0xffcd5100);
    final dialog = Dialog(
      key: const ValueKey('input-modal'),
      alignment: _voiceMode ? Alignment.bottomCenter : null,
      insetPadding: _voiceMode
          ? const EdgeInsets.fromLTRB(10, 0, 10, 8)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: SizedBox(
        width: 520,
        height: _voiceMode ? panelHeight : 440,
        child: Padding(
          padding: tight
              ? const EdgeInsets.symmetric(horizontal: 10, vertical: 4)
              : const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_voiceMode)
                SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '手入力',
                          maxLines: 1,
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
              if (showMessage)
                SizedBox(
                  height: 36,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(voice.message!, textAlign: TextAlign.center),
                  ),
                ),
              Expanded(
                child: TextField(
                  key: const ValueKey('modal-input'),
                  controller: _frozen ?? _buffer,
                  focusNode: _focus,
                  scrollController: _scroll,
                  autofocus: !_voiceMode,
                  readOnly: _listening || _operation,
                  style: _voiceMode
                      ? const TextStyle(fontSize: 16, height: 1.45)
                      : null,
                  showCursor: !_listening && !_operation,
                  enableInteractiveSelection: !_operation,
                  onTap: !_voiceMode
                      ? null
                      : () {
                          if (_operation) return;
                          if (_listening) {
                            unawaited(_pause(edit: true));
                          } else {
                            setState(() => _editing = true);
                          }
                        },
                  onChanged: _voiceMode
                      ? (value) => setState(() => _editing = true)
                      : null,
                  expands: true,
                  minLines: null,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: InputDecoration(
                    isDense: _voiceMode ? true : null,
                    labelText: _voiceMode ? null : '日記の内容',
                    hintText: _voiceMode ? '話した言葉がここに表示されます' : 'ここに入力',
                  ),
                ),
              ),
              if (_voiceMode && !tight) ...[
                const SizedBox(height: 8),
                Center(
                  child: Semantics(
                    label: label,
                    button: true,
                    enabled: enabled,
                    liveRegion: true,
                    child: IconButton.filledTonal(
                      key: ValueKey(
                        voice.active
                            ? 'voice-stop'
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
                        minimumSize: const Size.square(80),
                        maximumSize: const Size.square(80),
                        fixedSize: const Size.square(80),
                        iconSize: 44,
                        side: BorderSide(
                          width: 2.5,
                          color: voice.recognizing
                              ? micColor
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        shape: const CircleBorder(),
                        backgroundColor: voice.recognizing
                            ? micColor.withValues(alpha: .14)
                            : Theme.of(context).colorScheme.surface,
                      ),
                      icon: _VoiceMic(
                        active: voice.recognizing,
                        speaking: voice.recognizing && voice.speaking,
                        color: micColor,
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: enlarged ? 34 : 26,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _time,
                      key: const ValueKey('voice-time'),
                      semanticsLabel: '残り$_time',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
              if (_voiceMode && _draftFailed && !tight && !voice.active)
                TextButton(
                  key: const ValueKey('draft-retry'),
                  onPressed: _operation
                      ? null
                      : () => _closingFailed ? _finish(false) : _persist(),
                  child: const FittedBox(child: Text('保存失敗・再試行')),
                ),
              SizedBox(height: _voiceMode ? 6 : 8),
              SizedBox(
                height: _voiceMode ? 50 : 56,
                child:
                    _voiceMode &&
                        !tight &&
                        (voice.active || _listening || finishing)
                    ? null
                    : tight
                    ? FilledButton(
                        key: const ValueKey('voice-edit-ok'),
                        onPressed: _editing && !_operation ? _applyEdit : null,
                        child: const Text(
                          'OK',
                          semanticsLabel: '修正を反映してキーボードを閉じる',
                        ),
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: _voiceMode && undo
                                ? _HoldRedo(onRedo: _redo)
                                : TextButton(
                                    key: ValueKey(
                                      _voiceMode ? 'input-close' : 'input-redo',
                                    ),
                                    onPressed: _operation
                                        ? null
                                        : _voiceMode
                                        ? () => _finish(false)
                                        : _redo,
                                    child: _voiceMode
                                        ? const FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text('戻る'),
                                          )
                                        : const Text('やり直す'),
                                  ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: FilledButton(
                              key: const ValueKey('input-ok'),
                              onPressed: _operation
                                  ? null
                                  : () => _finish(true),
                              child: _voiceMode
                                  ? const FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text('OK（保存）'),
                                    )
                                  : const Text('OK'),
                            ),
                          ),
                        ],
                      ),
              ),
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
        unawaited(_finish(false));
      },
      child: !_voiceMode
          ? dialog
          : ColoredBox(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: SafeArea(
                maintainBottomViewPadding: true,
                child: LayoutBuilder(
                  builder: (context, box) {
                    final bottom = normalHeight + 8;
                    final available = math.max(0.0, box.maxHeight - bottom - 4);
                    final height = math.min(
                      available,
                      math.min(390.0, (box.maxWidth - 24) * 4 / 3),
                    );
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (height > 0)
                          Positioned(
                            bottom: bottom,
                            left: 12,
                            right: 12,
                            height: height,
                            child: ExcludeSemantics(
                              child: widget.portrait(height),
                            ),
                          ),
                        if (tight)
                          const IgnorePointer(
                            child: ColoredBox(
                              key: ValueKey('voice-shade'),
                              color: Color(0x33000000),
                            ),
                          ),
                        dialog,
                      ],
                    );
                  },
                ),
              ),
            ),
    );
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _stopClock();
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

class _VoiceMic extends StatefulWidget {
  const _VoiceMic({
    required this.active,
    required this.speaking,
    required this.color,
  });
  final bool active, speaking;
  final Color color;
  @override
  State<_VoiceMic> createState() => _VoiceMicState();
}

class _VoiceMicState extends State<_VoiceMic>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 560),
  );
  void _sync() {
    if (widget.speaking && !MediaQuery.disableAnimationsOf(context)) {
      if (!_motion.isAnimating) _motion.repeat();
    } else {
      _motion.reset();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_VoiceMic oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AnimatedBuilder(
      animation: _motion,
      builder: (_, child) => Transform.rotate(
        key: const ValueKey('voice-motion'),
        angle: math.sin(_motion.value * 2 * math.pi) * .13,
        alignment: Alignment.bottomCenter,
        child: child,
      ),
      child: Icon(
        widget.active ? Icons.mic : Icons.mic_off_outlined,
        color: widget.active
            ? widget.color
            : Theme.of(context).colorScheme.onSurfaceVariant,
        size: 44,
      ),
    ),
  );
  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }
}

class _HoldRedo extends StatefulWidget {
  const _HoldRedo({required this.onRedo});
  final Future<void> Function() onRedo;
  @override
  State<_HoldRedo> createState() => _HoldRedoState();
}

class _HoldRedoState extends State<_HoldRedo> with WidgetsBindingObserver {
  Timer? _timer;
  int? _pointer;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_watch);
  }

  void _watch(PointerEvent e) {
    if (_pointer != null && e is PointerDownEvent && e.pointer != _pointer) {
      _cancel();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _cancel();
  void _cancel() {
    if (_pointer == null) return;
    _timer?.cancel();
    setState(() => _pointer = null);
  }

  void _down(PointerDownEvent e) {
    if (_pointer != null) {
      _cancel();
      return;
    }
    if (e.buttons != 1) return;
    setState(() => _pointer = e.pointer);
    _timer = Timer(const Duration(milliseconds: 500), () {
      if (!mounted || _pointer != e.pointer) return;
      _cancel();
      if (ModalRoute.of(context)?.isCurrent == true) unawaited(widget.onRedo());
    });
  }

  Future<void> _accessible() async {
    _cancel();
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('今回の入力を取り消しますか？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('取り消す'),
          ),
        ],
      ),
    );
    if (mounted && yes == true) await widget.onRedo();
  }

  @override
  void dispose() {
    _timer?.cancel();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_watch);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    child: Semantics(
      button: true,
      label: 'やり直す',
      hint: '確認して今回の入力を取り消します',
      onTap: _accessible,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Listener(
              key: const ValueKey('input-redo'),
              behavior: HitTestBehavior.opaque,
              onPointerDown: _down,
              onPointerMove: (_) => _cancel(),
              onPointerCancel: (_) => _cancel(),
              onPointerUp: (_) => _cancel(),
              child: Text(
                'やり直す',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              _pointer == null ? '長押し' : 'そのまま',
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
