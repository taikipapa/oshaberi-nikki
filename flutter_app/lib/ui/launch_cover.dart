part of 'app.dart';

const launchIcon = ExactAssetImage('assets/launch.png');
Future<void> prepareLaunchIcon() async {
  // Keep the platform launch image until the identical Flutter image decodes.
  final binding = WidgetsBinding.instance;

  final stream = launchIcon.resolve(ImageConfiguration.empty);
  final ready = Completer<void>();
  final listener = ImageStreamListener(
    (image, _) {
      image.dispose();
      if (!ready.isCompleted) ready.complete();
    },
    onError: (_, _) {
      if (!ready.isCompleted) ready.complete();
    },
  );
  stream.addListener(listener);
  await ready.future.timeout(const Duration(seconds: 3), onTimeout: () {});
  binding.addPostFrameCallback((_) => stream.removeListener(listener));
}

/// The cover contains only the artwork. The diary prepares underneath it.
class _LaunchCover extends StatefulWidget {
  const _LaunchCover({
    required this.elapsed,
    required this.foreground,
    required this.homeReady,
    required this.onReady,
    required this.onPortraitDeadline,
  });
  final Duration Function() elapsed;
  final bool foreground, homeReady;
  final VoidCallback onReady, onPortraitDeadline;

  @override
  State<_LaunchCover> createState() => _LaunchCoverState();
}

class _LaunchCoverState extends State<_LaunchCover>
    with WidgetsBindingObserver {
  Timer? _timer, _portraitTimer;
  bool _elapsed = false, _interrupted = false;

  void _iconPainted() {
    if (_timer != null || _elapsed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.foreground || _timer != null || _elapsed) return;
      final credit = _interrupted ? Duration.zero : widget.elapsed();
      final remaining = const Duration(seconds: 2) - credit;
      if (remaining <= Duration.zero) {
        _finishHold();
      } else {
        _timer = Timer(remaining, _finishHold);
      }
    });
  }

  void _finishHold() {
    if (!mounted || !widget.foreground) return;
    setState(() => _elapsed = true);
    if (widget.homeReady) {
      widget.onReady();
    } else {
      // A stalled portrait must not block an already readable diary.
      // The store itself must finish opening before any diary is exposed.
      _portraitTimer = Timer(const Duration(seconds: 3), () {
        if (mounted && widget.foreground) widget.onPortraitDeadline();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  // A paused app may never paint the parent's foreground change.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _cancelHolds();
    } else {
      setState(() {});
    }
  }

  void _cancelHolds() {
    _interrupted = true;
    _portraitTimer?.cancel();
    _timer?.cancel();
    _timer = null;
    _elapsed = false;
  }

  @override
  void didUpdateWidget(_LaunchCover old) {
    super.didUpdateWidget(old);
    if (!widget.foreground) {
      _cancelHolds();
    } else if (widget.homeReady && _elapsed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.foreground && widget.homeReady) widget.onReady();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _portraitTimer?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Mirror LaunchScreen.storyboard independently of the home footer and ads.
    final safe = MediaQuery.viewPaddingOf(context);
    return Theme(
      data: DiaryTheme.light,
      child: Scaffold(
        backgroundColor: DiaryTheme.background,
        resizeToAvoidBottomInset: false,
        body: Padding(
          padding: safe,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final side = constraints.biggest.shortestSide;
              final free = constraints.maxHeight - side;
              final iconTop = (free - 317).clamp(0.0, free);
              return Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    top: iconTop,
                    left: (constraints.maxWidth - side) / 2,
                    child: Image(
                      key: const ValueKey('launch-icon'),
                      image: launchIcon,
                      fit: BoxFit.contain,
                      frameBuilder: (context, child, frame, _) {
                        if (frame != null) _iconPainted();
                        return child;
                      },
                      errorBuilder: (context, error, stack) {
                        _iconPainted();
                        return const SizedBox.shrink();
                      },
                      width: side,
                      height: side,
                      semanticLabel: 'おしゃべり日記帳',
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
