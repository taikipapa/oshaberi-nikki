import 'settings_divider.dart';

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show LicenseRegistry;
import 'package:material_ui/material_ui.dart';

/// Splits only at grapheme boundaries; concatenating the pages recovers the
/// exact source, including whitespace, combining marks and emoji sequences.
List<String> textPages(
  String source,
  TextStyle style,
  double width,
  double height,
  TextScaler scaler,
  TextDirection direction,
  Locale locale,
) {
  if (source.isEmpty) return [''];
  final chars = source.characters.toList();
  final pages = <String>[];
  var start = 0;
  final painter = TextPainter(
    textDirection: direction,
    textScaler: scaler,
    locale: locale,
  );
  bool fits(int end) {
    painter.text = TextSpan(
      text: chars.sublist(start, end).join(),
      style: style,
    );
    painter.layout(maxWidth: math.max(1, width));
    return painter.height <= height + .01;
  }

  while (start < chars.length) {
    var end = start + 1;
    var hi = end;
    var step = 1;
    // Bracket the page locally; never repeatedly shape the entire remaining
    // license or diary for each short page.
    while (hi < chars.length && fits(hi)) {
      end = hi;
      step *= 2;
      hi = math.min(chars.length, start + step);
    }
    var lo = end;
    while (lo <= hi) {
      final mid = (lo + hi) ~/ 2;
      if (fits(mid)) {
        end = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    pages.add(chars.sublist(start, end).join());
    start = end;
  }
  painter.dispose();
  return pages;
}

class PageButtons extends StatelessWidget {
  const PageButtons({
    super.key,
    required this.page,
    required this.count,
    required this.onPage,
  });
  final int page, count;
  final ValueChanged<int> onPage;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: '前のページ',
          onPressed: page > 0 ? () => onPage(page - 1) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(
            '${page + 1} / $count',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13),
          ),
        ),
        IconButton(
          tooltip: '次のページ',
          onPressed: page + 1 < count ? () => onPage(page + 1) : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    ),
  );
}

class FixedTextPages extends StatefulWidget {
  const FixedTextPages({
    super.key,
    required this.text,
    this.style,
    this.followEnd = false,
    this.onInteraction,
  });
  final String text;
  final TextStyle? style;
  final bool followEnd;
  final VoidCallback? onInteraction;
  @override
  State<FixedTextPages> createState() => _FixedTextPagesState();
}

class _FixedTextPagesState extends State<FixedTextPages> {
  int _page = 0;
  bool _changed = false;
  Object? _layoutKey;
  List<String> _pages = [];
  @override
  void didUpdateWidget(FixedTextPages old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      _page = 0;
      _changed = true;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      final style = DefaultTextStyle.of(context).style.merge(widget.style);
      List<String> split(double height) => textPages(
        widget.text,
        style,
        size.maxWidth,
        height,
        MediaQuery.textScalerOf(context),
        Directionality.of(context),
        Localizations.localeOf(context),
      );
      final key = (
        widget.text,
        style,
        size.biggest,
        MediaQuery.textScalerOf(context),
        Directionality.of(context),
        Localizations.localeOf(context),
      );
      if (key != _layoutKey) {
        _layoutKey = key;
        _pages = split(size.maxHeight);
        if (_pages.length > 1) _pages = split(math.max(1, size.maxHeight - 48));
      }
      final pages = _pages;
      if (_changed && widget.followEnd) _page = pages.length - 1;
      _changed = false;
      _page = _page.clamp(0, pages.length - 1);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: Text(pages[_page], style: style)),
          if (pages.length > 1)
            PageButtons(
              page: _page,
              count: pages.length,
              onPage: (value) {
                widget.onInteraction?.call();
                setState(() => _page = value);
              },
            ),
        ],
      );
    },
  );
}

/// Item navigation is explicit; no Scrollable or swipe gesture is involved.
class FixedItemPages extends StatefulWidget {
  const FixedItemPages({
    super.key,
    required this.count,
    required this.itemBuilder,
    this.itemHeight = 88,
    this.topAligned = false,
    this.single = false,
  });
  final int count;
  final Widget Function(BuildContext, int) itemBuilder;
  final double itemHeight;
  final bool topAligned;
  final bool single;
  @override
  State<FixedItemPages> createState() => _FixedItemPagesState();
}

class _FixedItemPagesState extends State<FixedItemPages> {
  int _page = 0;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) {
      if (widget.count == 0) return const SizedBox.shrink();
      final perPage = widget.single
          ? 1
          : math.max(
              1,
              ((size.maxHeight - 48) /
                      (widget.itemHeight *
                          MediaQuery.textScalerOf(context).scale(1)))
                  .floor(),
            );
      final count = (widget.count / perPage).ceil();
      _page = _page.clamp(0, count - 1);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Column(
              children: [
                for (
                  var i = _page * perPage;
                  i < math.min(widget.count, (_page + 1) * perPage);
                  i++
                )
                  Expanded(child: widget.itemBuilder(context, i)),
                if (widget.topAligned &&
                    count > 1 &&
                    _page == count - 1 &&
                    widget.count % perPage != 0)
                  Spacer(flex: perPage - widget.count % perPage),
              ],
            ),
          ),
          if (count > 1)
            PageButtons(
              page: _page,
              count: count,
              onPage: (p) => setState(() => _page = p),
            ),
        ],
      );
    },
  );
}

class FixedLicensePage extends StatefulWidget {
  const FixedLicensePage({super.key});
  @override
  State<FixedLicensePage> createState() => _FixedLicensePageState();
}

class _FixedLicensePageState extends State<FixedLicensePage> {
  final List<String> _licenses = [];
  @override
  void initState() {
    super.initState();
    LicenseRegistry.licenses.listen((entry) {
      if (mounted) {
        setState(
          () => _licenses.add(
            '${entry.packages.join(', ')}\n\n${entry.paragraphs.map((p) => p.text).join('\n\n')}',
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(bottom: const SettingsDivider(), title: const Text('ライセンス')),
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: _licenses.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : FixedItemPages(
              count: _licenses.length,
              single: true,
              itemBuilder: (_, i) =>
                  FixedTextPages(key: ValueKey(i), text: _licenses[i]),
            ),
    ),
  );
}
