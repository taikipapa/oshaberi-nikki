part of 'app.dart';

class _AnalysisPage extends StatefulWidget {
  const _AnalysisPage({
    required this.scores,
    required this.catalog,
    required this.id,
    required this.store,
    required this.showSlot,
  });
  final MonthlyScores scores;
  final CharacterCatalog catalog;
  final String id;
  final DiaryStore store;
  final bool showSlot;
  @override
  State<_AnalysisPage> createState() => _AnalysisPageState();
}

class _AnalysisPageState extends State<_AnalysisPage> {
  int page = 1;
  bool closing = false;
  int get last => widget.scores.byDay.isEmpty ? 1 : 7;
  @override
  void initState() {
    super.initState();
    subscription.addListener(_check);
  }

  @override
  void dispose() {
    subscription.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (!hasPremium(widget.store.state.settings)) _close();
  }

  void _close() {
    if (closing || !mounted) return;
    closing = true;
    final route = ModalRoute.of(context);
    if (route?.isCurrent == true) {
      Navigator.pop(context);
    } else if (route?.isActive == true) {
      Navigator.of(context).removeRoute(route!);
    }
  }

  void _advance() {
    if (closing || ModalRoute.of(context)?.isCurrent != true) return;
    if (page == last || !hasPremium(widget.store.state.settings)) {
      _close();
      return;
    }
    setState(() => page++);
  }

  @override
  Widget build(BuildContext context) {
    final chart = page.isEven;
    final scheme = Theme.of(context).colorScheme;
    final colours = DiaryTheme.colours(context);
    final classic = colours == DiaryTheme.classicColours;
    final tone = chart ? Colors.white : colours.muted;
    final hint = page == last ? 'タップでカレンダーに戻る' : '画面をタップして次へ';
    // One gesture surface, including the fixed navigation and reserved ad slot.
    return GestureDetector(
      key: ValueKey('analysis-page-$page'),
      behavior: HitTestBehavior.opaque,
      onTap: _advance,
      child: AbsorbPointer(
        child: Scaffold(
          body: ColoredBox(
            color: chart
                ? (classic
                      ? const Color(0xff796b5d)
                      : Color.lerp(scheme.surface, Colors.black, .6)!)
                : Theme.of(context).scaffoldBackgroundColor,
            child: SafeArea(
              bottom: false,
              child: LayoutBuilder(
                builder: (context, box) {
                  final scene = DiarySceneLayout.home(
                    context,
                    box.biggest,
                    widget.catalog,
                    widget.id,
                    '日記を書く',
                  );
                  final small = box.maxHeight < 500;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      if (!chart) ...[
                        Positioned.fromRect(
                          rect: scene.relativePortrait,
                          child: CharacterPortrait(
                            catalog: widget.catalog,
                            id: widget.id,
                            height: scene.portraitHeight,
                            expression: switch (page) {
                              1 => 'normal',
                              5 => 'content',
                              _ => 'joy',
                            },
                          ),
                        ),
                        Positioned.fromRect(
                          rect: scene.relativeBubble,
                          child: _message(context, scene),
                        ),
                      ] else
                        Positioned(
                          left: small ? 10 : 16,
                          right: small ? 10 : 16,
                          top: small ? 6 : 45,
                          bottom: small ? 61 : 102,
                          child: _ChartCard(scores: widget.scores, page: page),
                        ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: small ? 10 : 29,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (last > 1)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  for (int i = 1; i <= last; i++)
                                    Container(
                                      width: i == page ? 17 : 6,
                                      height: 6,
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: i == page
                                            ? (chart
                                                  ? const Color(0xffffcf72)
                                                  : colours.accent)
                                            : chart
                                            ? Colors.white54
                                            : colours.border,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                ],
                              ),
                            SizedBox(height: small ? 6 : 12),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.touch_app_outlined,
                                    size: 17,
                                    color: tone,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    hint,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: tone,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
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
          bottomNavigationBar: ExcludeSemantics(
            child: DiaryFooter(
              navigation: DiaryNavigation(selectedIndex: 1, onSelected: (_) {}),
              banner: widget.showSlot ? const SizedBox(height: 50) : null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _message(BuildContext context, DiarySceneLayout scene) {
    final colours = DiaryTheme.colours(context);
    final compact = scene.compact;
    return Container(
      key: const ValueKey('analysis-comment'),
      padding: EdgeInsets.all(compact ? 10 : 20),
      decoration: BoxDecoration(
        color: colours.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colours.border),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.catalog.name(widget.id),
              style: sceneNameStyle(context, compact),
            ),
            const SizedBox(height: 4),
            Text(
              widget.scores.speech(page, widget.id),
              style: sceneMessageStyle(context, compact),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.scores, required this.page});
  final MonthlyScores scores;
  final int page;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colours = DiaryTheme.colours(context);
    final classic = colours == DiaryTheme.classicColours;
    final ink = theme.colorScheme.onSurface;
    final accent = classic
        ? const Color(0xffa15a06)
        : theme.brightness == Brightness.dark
        ? ink
        : theme.colorScheme.primary;
    final off = scores.comparisonTitle;
    final diff = scores.difference;
    final best = scores.bestDays;
    final (title, prefix, metric, suffix, note) = switch (page) {
      2 => ('日ごとの点数', '平均', scores.average, '点', scores.daySummary),
      4 => (
        '曜日ごとの平均点',
        best.length == 1 ? '${MonthlyScores.names[best.first]}曜日' : '最高平均',
        pointLabel(scores.means[best.first]!),
        '点',
        scores.weekSummary,
      ),
      _ => (
        '平日と$offの平均点',
        diff == null
            ? ''
            : diff.abs() < .05
            ? ''
            : '$offが',
        diff == null
            ? '比較する記録が不足'
            : diff.abs() < .05
            ? '平均は同じ'
            : pointLabel(diff.abs()),
        diff == null || diff.abs() < .05
            ? ''
            : diff > 0
            ? '点高め'
            : '点低め',
        scores.comparisonSummary,
      ),
    };
    Widget label(
      String value,
      double size, {
      Color? color,
      bool bold = false,
    }) => Text(
      value,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: size,
        color: color ?? ink,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        height: 1.35,
        letterSpacing: 0,
      ),
    );
    final spoken = page == 2
        ? scores.byDay.entries.map((e) => '${e.key}日 ${e.value}点').join('　')
        : [
            for (final item
                in (page == 4 ? scores.means : scores.comparison).indexed)
              '${page == 4
                  ? MonthlyScores.names[item.$1]
                  : item.$1 == 0
                  ? "平日"
                  : off} ${item.$2 == null ? "記録なし" : "${pointLabel(item.$2!)}点"}',
          ].join('　');
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colours.card,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [
          BoxShadow(
            color: Color(0x29533712),
            blurRadius: 22,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Column(
          children: [
            Expanded(
              flex: 18,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    label(scores.span, 13, color: colours.muted),
                    const SizedBox(height: 6),
                    label(title, 21, bold: true),
                  ],
                ),
              ),
            ),
            Expanded(
              flex: 15,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    label('$prefix  ', 16),
                    label(
                      metric,
                      diff == null && page == 6 ? 21 : 34,
                      bold: true,
                      color: accent,
                    ),
                    label(' $suffix', 16),
                  ],
                ),
              ),
            ),
            Expanded(
              flex: 54,
              child: Semantics(
                label: spoken,
                image: true,
                child: CustomPaint(
                  key: ValueKey('analysis-chart-$page'),
                  size: Size.infinite,
                  painter: _ScorePainter(
                    scores,
                    page,
                    ink,
                    colours.card,
                    classic ? DiaryTheme.accent : accent,
                    theme.brightness == Brightness.dark
                        ? const Color(0xff78cbbd)
                        : const Color(0xff39857a),
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 13,
              child: Center(
                child: Container(
                  width: double.infinity,
                  height: 45,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Color.lerp(colours.card, colours.accent, .12),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: label(note, 13, bold: true),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScorePainter extends CustomPainter {
  const _ScorePainter(
    this.scores,
    this.page,
    this.ink,
    this.paper,
    this.accent,
    this.teal,
  );
  final MonthlyScores scores;
  final int page;
  final Color ink, paper, accent, teal;
  @override
  void paint(Canvas canvas, Size size) {
    const left = 28.0;
    final right = size.width - 13, bottom = size.height - 26;
    double y(num v) => bottom - (bottom - 25) * v / 100;
    void text(
      String s,
      double x,
      double cy, {
      Color? color,
      double font = 12,
      bool bold = false,
      double? maxWidth,
    }) {
      final p = TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            fontFamily: 'Roboto',
            color: color ?? ink,
            fontSize: font,
            fontWeight: bold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.translate(x, cy);
      if (maxWidth != null && p.width > maxWidth) {
        canvas.scale(maxWidth / p.width);
      }
      if (bold) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: p.width + 3,
              height: p.height,
            ),
            const Radius.circular(4),
          ),
          Paint()..color = paper,
        );
      }
      p.paint(canvas, Offset(-p.width / 2, -p.height / 2));
      canvas.restore();
      p.dispose();
    }

    final grid = Paint()
      ..color = ink.withValues(alpha: .15)
      ..strokeWidth = 1;
    for (int i = 0; i <= 100; i += 20) {
      canvas.drawLine(Offset(left, y(i)), Offset(right, y(i)), grid);
      text('$i', 11, y(i), font: 11);
    }
    if (page == 2) {
      final values = scores.byDay;
      final first = values.keys.first, last = values.keys.last;
      double x(int day) => first == last
          ? (left + right) / 2
          : left + (right - left) * (day - first) / (last - first);
      final gap = ((last - first) / 5).ceil().clamp(1, 31);
      for (int day = first; day <= last; day += gap) {
        if (day == last || x(last) - x(day) > 30) {
          text('$day', x(day), bottom + 15);
        }
      }
      if ((last - first) % gap != 0) text('$last', x(last), bottom + 15);
      final path = Path(), shade = Path();
      for (final e in values.entries) {
        final dx = x(e.key), dy = y(e.value);
        if (!values.containsKey(e.key - 1)) {
          path.moveTo(dx, dy);
          shade.moveTo(dx, bottom);
        } else {
          path.lineTo(dx, dy);
        }
        shade.lineTo(dx, dy);
        if (!values.containsKey(e.key + 1)) {
          shade.lineTo(dx, bottom);
          shade.close();
        }
      }
      canvas.drawPath(
        shade,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              accent.withValues(alpha: .32),
              accent.withValues(alpha: .025),
            ],
          ).createShader(Offset.zero & size),
      );
      final stroke = Color.lerp(accent, ink, .2)!;
      canvas.drawPath(
        path,
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeJoin = StrokeJoin.round,
      );
      for (final e in values.entries) {
        final pos = Offset(x(e.key), y(e.value));
        canvas.drawCircle(pos, 3.5, Paint()..color = stroke);
        canvas.drawCircle(pos, 1.6, Paint()..color = paper);
      }
      final hi = scores.high, lo = scores.low;
      text('$hi', x(scores.dayOf(hi)), y(hi) - 14, bold: true);
      if (lo != hi && y(lo) + 14 < bottom + 1) {
        text('$lo', x(scores.dayOf(lo)), y(lo) + 14, bold: true);
      }
      return;
    }
    final vals = page == 4 ? scores.means : scores.comparison;
    final step = (right - left) / vals.length;
    final highest = vals.whereType<double>().reduce((a, b) => a > b ? a : b);
    for (int i = 0; i < vals.length; i++) {
      final x = left + step * (i + .5), value = vals[i], width = step * .55;
      if (value != null) {
        final rect = Rect.fromLTRB(
          x - width / 2,
          y(value),
          x + width / 2,
          bottom,
        );
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            rect,
            topLeft: const Radius.circular(7),
            topRight: const Radius.circular(7),
          ),
          Paint()..color = value == highest ? accent : teal,
        );
        text(
          pointLabel(value),
          x,
          y(value) - 13,
          bold: true,
          font: 14,
          maxWidth: step - 3,
        );
      } else {
        text(page == 4 ? '—' : '記録なし', x, bottom - 13, font: 12);
      }
      text(
        page == 4
            ? MonthlyScores.names[i]
            : i == 0
            ? '平日'
            : scores.comparisonTitle,
        x,
        bottom + 15,
        color: page == 4 ? calendarInk(i == 0 ? 7 : i, paper) : ink,
        font: 13,
        bold: true,
      );
    }
  }

  @override
  bool shouldRepaint(_ScorePainter old) =>
      old.page != page ||
      old.scores != scores ||
      old.ink != ink ||
      old.paper != paper ||
      old.accent != accent ||
      old.teal != teal;
}
