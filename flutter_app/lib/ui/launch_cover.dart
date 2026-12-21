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

/// Both scenes are laid out at full size. The opaque layers are removed only
/// after the image underneath has painted a frame, never on a network timer.
class _LaunchCover extends StatefulWidget {
  const _LaunchCover({
    required this.id,
    required this.catalog,
    required this.withBanner,
    required this.foreground,
    required this.homeReady,
    required this.onReady,
    required this.onWrite,
    required this.hasEntry,
  });
  final String id;
  final CharacterCatalog catalog;
  final bool withBanner, foreground, homeReady, hasEntry;
  final VoidCallback onReady;
  final VoidCallback? onWrite;

  @override
  State<_LaunchCover> createState() => _LaunchCoverState();
}

class _LaunchCoverState extends State<_LaunchCover>
    with WidgetsBindingObserver {
  bool _visible = false, _elapsed = false, _slow = false;
  static const _hold = Duration(seconds: 2);
  Timer? _iconTimer, _minimum, _escape;
  bool _portraitReady = false, _iconElapsed = false;

  // Wait for a painted frame, not process start or the asset request.
  void _iconPainted() {
    if (_iconTimer != null || _iconElapsed || _visible) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !widget.foreground ||
          _visible ||
          _iconTimer != null ||
          _iconElapsed) {
        return;
      }
      _iconTimer = Timer(_hold, () {
        _iconElapsed = true;
        _reveal();
      });
    });
  }

  void _decoded() {
    if (_portraitReady) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _portraitReady = true;
      _reveal();
    });
  }

  void _reveal() {
    if (_visible || !_iconElapsed || !_portraitReady || !widget.foreground) {
      return;
    }
    setState(() => _visible = true);
    _afterPaint();
  }

  void _afterPaint() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.foreground || !_visible || _minimum != null) {
        return;
      }
      _minimum = Timer(_hold, () {
        _elapsed = true;
        if (widget.homeReady) widget.onReady();
      });
      // The journal remains accessible even when the store is unreachable.
      _escape = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _slow = true);
      });
    });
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
      if (_visible) _afterPaint();
    }
  }

  void _cancelHolds() {
    _iconTimer?.cancel();
    _iconTimer = null;
    _iconElapsed = false;
    _minimum?.cancel();
    _minimum = null;
    _escape?.cancel();
    _elapsed = false;
  }

  @override
  void didUpdateWidget(_LaunchCover old) {
    super.didUpdateWidget(old);
    if (!widget.foreground) {
      _cancelHolds();
    } else if (!old.foreground && _visible) {
      _afterPaint();
    } else if (widget.homeReady && _elapsed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.foreground && widget.homeReady) widget.onReady();
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _minimum?.cancel();
    _escape?.cancel();
    _iconTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.id;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final size = MediaQuery.sizeOf(context);
    final insets = MediaQuery.viewPaddingOf(context);
    // Symmetric bounds keep the artwork centered even with a cutout.
    final width =
        size.width -
        2 * (insets.left > insets.right ? insets.left : insets.right);
    final height =
        size.height -
        2 * (insets.top > insets.bottom ? insets.top : insets.bottom);
    final side = ((width < height ? width : height) - 24).clamp(
      0.0,
      double.infinity,
    );
    return Theme(
      data: DiaryTheme.light,
      child: Scaffold(
        backgroundColor: DiaryTheme.background,
        resizeToAvoidBottomInset: false,
        extendBody: true,
        bottomNavigationBar: Visibility(
          visible: false,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: DiaryFooter(
            navigation: DiaryNavigation(selectedIndex: 0, onSelected: (_) {}),
            banner: widget.withBanner
                ? const SizedBox(height: DiaryAdBanner.reservedHeight)
                : null,
          ),
        ),
        body: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scene = DiarySceneLayout.home(
                context,
                // The extended body reports the hidden footer as bottom padding.
                Size(
                  constraints.maxWidth,
                  constraints.maxHeight - MediaQuery.paddingOf(context).bottom,
                ),
                widget.catalog,
                id,
                '日記を書く',
              );
              final bubbleBottom =
                  scene.verticalPadding +
                  scene.portraitHeight +
                  scene.gap +
                  scene.bubbleHeight;
              // Keep the approved size on short screens even if alignment must yield.
              final iconTop = (bubbleBottom - side).clamp(
                0.0,
                (constraints.maxHeight - safeBottom - side).clamp(
                  0.0,
                  double.infinity,
                ),
              );
              return Stack(
                fit: StackFit.expand,
                children: [
                  ExcludeSemantics(
                    excluding: !_visible,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        scene.horizontalPadding,
                        scene.verticalPadding,
                        scene.horizontalPadding,
                        safeBottom,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: scene.portraitHeight,
                            child: CharacterPortrait(
                              key: const ValueKey('launch-portrait'),
                              catalog: widget.catalog,
                              id: id,
                              height: scene.portraitHeight,
                              onDecoded: _decoded,
                            ),
                          ),
                          SizedBox(height: scene.gap),
                          SizedBox(
                            height: scene.bubbleHeight,
                            child: SpeechBubble(
                              key: const ValueKey('launch-comment'),
                              compact: scene.compact,
                              name: widget.catalog.name(id),
                              text: launchLines[id]!,
                            ),
                          ),
                          Expanded(
                            child: Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_visible)
                                    const Flexible(
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: SizedBox.square(
                                          dimension: 56,
                                          child: CircularProgressIndicator(
                                            key: ValueKey('launch-spinner'),
                                            strokeWidth: 5,
                                            color: DiaryTheme.accent,
                                            semanticsLabel: '読み込み中',
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (_slow && widget.onWrite != null) ...[
                                    const SizedBox(height: 12),
                                    FilledButton(
                                      key: const ValueKey('launch-write'),
                                      onPressed: widget.onWrite,
                                      child: Text(
                                        widget.hasEntry ? '書いた日記を見る' : '日記を書く',
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!_visible)
                    ColoredBox(
                      color: DiaryTheme.background,
                      child: Stack(
                        children: [
                          Positioned(
                            top: iconTop,
                            left: (size.width - side) / 2 - insets.left,
                            child: Image(
                              key: const ValueKey('launch-icon'),
                              image: launchIcon,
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
