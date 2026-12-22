part of 'app.dart';

/// The viewport owns all movement. The hint lives in a fixed gutter and never
/// changes the text width, even when the final line enters the viewport.
class _DiaryBody extends StatefulWidget {
  const _DiaryBody({required this.text});
  final String text;

  @override
  State<_DiaryBody> createState() => _DiaryBodyState();
}

class _DiaryBodyState extends State<_DiaryBody> {
  final _scroll = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final body = Text(widget.text, key: const ValueKey('diary-body-text'));
    if (widget.text.isEmpty) return body;
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              key: const ValueKey('diary-body-scroll'),
              controller: _scroll,
              primary: false,
              physics: const ClampingScrollPhysics(),
              child: body,
            ),
          ),
          SizedBox(
            width: 14,
            child: Align(
              alignment: Alignment.bottomRight,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: CustomPaint(
                    key: const ValueKey('diary-body-hint'),
                    size: const Size(10, 7),
                    painter: _MoreBelow(
                      _scroll,
                      DiaryTheme.colours(context).muted.withValues(alpha: .55),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MoreBelow extends CustomPainter {
  _MoreBelow(this.controller, this.color) : super(repaint: controller);
  final ScrollController controller;
  final Color color;

  bool get visible =>
      controller.hasClients &&
      controller.position.hasContentDimensions &&
      controller.position.extentAfter > 0.01;

  @override
  void paint(Canvas canvas, Size size) {
    if (!visible) return;
    canvas.drawPath(
      Path()
        ..lineTo(size.width, 0)
        ..lineTo(size.width / 2, size.height)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_MoreBelow oldDelegate) => true;
}
