import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/diagnostic_digest.dart';
import '../services/diagnostics.dart';
import '../services/trial_snapshot.dart';
import 'fit_text.dart';
import 'settings_support.dart';

bool matchesDiagnosticKey(String text, String digest) {
  if (!RegExp(r'^[a-zA-Z0-9_-]{64}$').hasMatch(text) || digest.length != 64) {
    return false;
  }
  final candidate = sha256.convert(utf8.encode(text)).toString();
  var diff = 0;
  for (var i = 0; i < 64; i++) {
    diff |= digest.codeUnitAt(i) ^ candidate.codeUnitAt(i);
  }
  return diff == 0;
}

/// Only for a build made to investigate ads. The release checks accept an exact
/// set of flags, so a build with this one cannot pass as a store candidate.
const openDiagnostics = bool.fromEnvironment('OSHABERI_OPEN_DIAGNOSTICS');

class AboutDiary extends StatefulWidget {
  const AboutDiary({
    super.key,
    required this.report,
    this.skipPassword = openDiagnostics,
  });
  final bool skipPassword;
  final DiagnosticReport Function() report;
  @override
  State<AboutDiary> createState() => _AboutDiaryState();
}

class _AboutDiaryState extends State<AboutDiary> with WidgetsBindingObserver {
  final _pointers = <int>{};
  int _step = 0;
  Offset? _origin;
  Timer? _hold, _idle, _feedback;
  final _hideCloseLabel = ValueNotifier(false);
  bool _complete = false, _busy = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reset();
    _hideCloseLabel.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _reset();
  }

  void _stopFeedback() {
    _feedback?.cancel();
    _hideCloseLabel.value = false;
  }

  void _reset() {
    _stopFeedback();
    _hold?.cancel();
    _idle?.cancel();
    _origin = null;
    _step = 0;
    _complete = false;
  }

  int _corner(Offset p, Size size) {
    const edge = 56.0;
    if (!(Offset.zero & size).contains(p)) return -1;
    if (p.dx < edge) {
      if (p.dy < edge) return 0;
      if (p.dy >= size.height - edge) return 1;
    } else if (p.dx >= size.width - edge) {
      if (p.dy >= size.height - edge) return 2;
      if (p.dy < edge) return 3;
    }
    return -1;
  }

  void _down(PointerDownEvent e, Size size) {
    _pointers.add(e.pointer);
    if (_busy ||
        _pointers.length != 1 ||
        _corner(e.localPosition, size) != _step) {
      _reset();
      return;
    }
    _idle?.cancel();
    _origin = e.localPosition;
    _feedback = Timer(const Duration(milliseconds: 500), () {
      _hideCloseLabel.value = true;
    });
    _hold = Timer(const Duration(seconds: 3), () {
      _stopFeedback();
      _complete = true;
    });
  }

  // Only the initial contact has to be in the corner. Keep the same
  // pointer through small excursions outside it, including on release.
  void _move(PointerEvent e) {
    if (_origin != null && (e.localPosition - _origin!).distance > 20) {
      _reset();
    }
  }

  void _up(PointerUpEvent e) {
    _pointers.remove(e.pointer);
    _move(e);
    if (!_complete || _origin == null || _pointers.isNotEmpty) {
      _reset();
      return;
    }
    _hold?.cancel();
    _idle?.cancel();
    _origin = null;
    _complete = false;
    if (++_step == 4) {
      _reset();
      unawaited(_unlock());
    } else {
      _idle = Timer(const Duration(seconds: 10), _reset);
    }
  }

  Future<void> _unlock() async {
    if (_busy || ModalRoute.of(context)?.isCurrent != true) return;
    _busy = true;
    try {
      final ok =
          widget.skipPassword ||
          await showDialog<bool>(
                context: context,
                builder: (_) => const DiagnosticPrompt(),
              ) ==
              true;
      if (!ok || !mounted || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final report = widget.report();
      await showDialog<void>(
        context: context,
        builder: (_) => DiagnosticSummary(report: report),
      );
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    // The visual material is rounded. Its rectangular parent also receives
    // input in the small transparent wedges at the four corners.
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    shape: const RoundedRectangleBorder(),
    child: Builder(
      builder: (inner) {
        Size size() => (inner.findRenderObject()! as RenderBox).size;
        return Listener(
          key: const ValueKey('about-surface'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _down(e, size()),
          onPointerMove: _move,
          onPointerCancel: (e) {
            _pointers.remove(e.pointer);
            _reset();
          },
          onPointerUp: _up,
          child: Material(
            color:
                DialogTheme.of(inner).backgroundColor ??
                Theme.of(inner).colorScheme.surfaceContainerHigh,
            shape:
                DialogTheme.of(inner).shape ??
                const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(28)),
                ),
            child: SizedBox(width: 280, child: _AboutContent(_hideCloseLabel)),
          ),
        );
      },
    ),
  );
}

class _AboutContent extends StatelessWidget {
  const _AboutContent(this.hideCloseLabel);
  final ValueNotifier<bool> hideCloseLabel;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FitText('おしゃべり日記', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 16),
          const DiaryVersionLabel(),
          // The key is also the mark that store checks look for in the binary.
          if (openDiagnostics)
            const Text('確認用', key: ValueKey('investigation-build')),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              // Keep the tap target outside the 56-point bottom-right corner.
              padding: const EdgeInsets.only(right: 34),
              child: TextButton(
                onPressed: () => Navigator.pop(context),
                child: ValueListenableBuilder<bool>(
                  valueListenable: hideCloseLabel,
                  child: const Text('閉じる'),
                  builder: (_, hidden, label) => Opacity(
                    key: const ValueKey('about-close-label'),
                    opacity: hidden ? 0 : 1,
                    alwaysIncludeSemantics: true,
                    child: label,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

mixin _PrivateDialog<T extends StatefulWidget> on State<T>
    implements WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed &&
        mounted &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }
}

class DiagnosticPrompt extends StatefulWidget {
  const DiagnosticPrompt({super.key, this.digest = diagnosticDigest});
  final String digest;
  @override
  State<DiagnosticPrompt> createState() => _PromptState();
}

class _PromptState extends State<DiagnosticPrompt>
    with WidgetsBindingObserver, _PrivateDialog {
  final _text = TextEditingController();
  bool _done = false;
  void _finish(bool submit) {
    if (_done) return;
    _done = true;
    final ok = submit && matchesDiagnosticKey(_text.text, widget.digest);
    _text.clear();
    Navigator.pop(context, ok);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    content: TextField(
      controller: _text,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false,
      autofillHints: null,
      keyboardType: TextInputType.visiblePassword,
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      onSubmitted: (_) => _finish(true),
    ),
    actions: [
      TextButton(onPressed: () => _finish(false), child: const Text('キャンセル')),
      TextButton(onPressed: () => _finish(true), child: const Text('進む')),
    ],
  );
}

const _labels = {
  Area.subscription: '広告可否',
  Area.tracking: 'ATT',
  Area.sdk: '広告SDK',
  Area.banner: 'バナー',
  Area.interstitial: '全画面',
  Area.rewarded: '報酬',
};

class DiagnosticSummary extends StatefulWidget {
  const DiagnosticSummary({super.key, required this.report});
  final DiagnosticReport report;
  @override
  State<DiagnosticSummary> createState() => _SummaryState();
}

class _SummaryState extends State<DiagnosticSummary>
    with WidgetsBindingObserver, _PrivateDialog {
  late DiagnosticReport _report = widget.report;
  bool _checking = false;
  Future<void> _check() async {
    final read = _report.checkTrial;
    if (read == null || _checking || _copying) return;
    setState(() => _checking = true);
    TrialSnapshot result;
    try {
      result = await read();
    } catch (_) {
      result = const TrialSnapshot(PeriodState.failed);
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() {
      _report = _report.withTrial(result);
      _checking = false;
    });
  }

  bool _copying = false;
  Future<void> _copy() async {
    if (_copying) return;
    _copying = true;
    try {
      final text = await _report.export();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {
      // Clipboard failures are not ad events.
    } finally {
      _copying = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget row(String name, [Area? area]) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(flex: 2, child: Text(name)),
          for (final level in [Level.warning, Level.caution])
            Expanded(
              child: Text(
                '${widget.report.count(level, area)}',
                textAlign: TextAlign.end,
                style: TextStyle(
                  color: level == Level.warning
                      ? Colors.red.shade700
                      : Colors.amber.shade900,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
    );
    return AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('広告・無料体験診断')),
          IconButton(
            onPressed: _checking ? null : _copy,
            tooltip: 'コピー',
            icon: const Icon(Icons.copy),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text('ストアの無料体験期間　${_report.trial.state.label}'),
              ),
              if (_report.trial.duration != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _report.trial.duration!,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('本人の対象可否　${_report.trial.eligibility.label}'),
              ),
              if (_report.checkTrial != null)
                TextButton(
                  onPressed: _checking ? null : _check,
                  child: Text(_checking ? '確認中…' : '商品情報を確認'),
                ),
              const Divider(),
              const Row(
                children: [
                  Spacer(flex: 2),
                  Expanded(child: Text('🔴警告', textAlign: TextAlign.end)),
                  Expanded(child: Text('🟡注意', textAlign: TextAlign.end)),
                ],
              ),
              row('合計'),
              const Divider(),
              for (final area in Area.values) row(_labels[area]!, area),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('閉じる'),
        ),
      ],
    );
  }
}
