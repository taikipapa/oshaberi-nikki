import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../domain/models.dart';

double diaryHomeToolbarHeight(BuildContext context) {
  final style = Theme.of(context).textTheme.titleLarge;
  return (MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 22) *
          (style?.height ?? 1.3))
      .clamp(40.0, double.infinity)
      .toDouble();
}

TextStyle sceneNameStyle(BuildContext context, bool compact) =>
    (Theme.of(context).textTheme.bodyMedium ?? const TextStyle(fontSize: 14))
        .copyWith(fontWeight: FontWeight.bold, height: compact ? 1.3 : null);

TextStyle sceneMessageStyle(BuildContext context, bool compact) =>
    (Theme.of(context).textTheme.bodyMedium ?? const TextStyle(fontSize: 14))
        .copyWith(fontSize: compact ? 14 : 17, height: compact ? 1.3 : 1.7);

TextStyle homeDraftStyle(BuildContext context, {bool compact = false}) =>
    (Theme.of(context).textTheme.labelLarge ?? const TextStyle(fontSize: 14))
        .copyWith(fontSize: compact ? 12 : 14, height: 1.3);

TextStyle homeStartStyle(BuildContext context, {bool compact = false}) =>
    (Theme.of(context).textTheme.labelLarge ?? const TextStyle(fontSize: 20))
        .copyWith(
          fontSize: compact ? 18 : 20,
          height: compact ? 1.2 : 1.3,
          fontWeight: FontWeight.bold,
        );

double _textHeight(
  BuildContext context,
  String text,
  TextStyle style,
  double width,
) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.localeOf(context),
  )..layout(maxWidth: math.max(1, width));
  final height = painter.height;
  painter.dispose();
  return height;
}

/// A viewport-specific scene, captured at the Home action and reused on the
/// score/content route. Keyboard visibility never changes its intrinsic sizes.
class DiarySceneLayout {
  const DiarySceneLayout({
    required this.bodySize,
    required this.toolbarHeight,
    required this.horizontalPadding,
    required this.verticalPadding,
    required this.gap,
    required this.portraitHeight,
    required this.bubbleHeight,
    required this.actionHeight,
    required this.compact,
    this.bodyOrigin = Offset.zero,
  });
  final Size bodySize;
  final double toolbarHeight, horizontalPadding, verticalPadding, gap;
  final double portraitHeight, bubbleHeight, actionHeight;
  final bool compact;
  final Offset bodyOrigin;
  double get width => bodySize.width - horizontalPadding * 2;
  Rect get relativePortrait =>
      Rect.fromLTWH(horizontalPadding, verticalPadding, width, portraitHeight);
  Rect get relativeBubble => Rect.fromLTWH(
    horizontalPadding,
    verticalPadding + portraitHeight + gap,
    width,
    bubbleHeight,
  );
  double get controlsTop => relativeBubble.bottom + gap;
  Rect get portraitRect => relativePortrait.shift(bodyOrigin);
  Rect get bubbleRect => relativeBubble.shift(bodyOrigin);
  DiarySceneLayout atOrigin(Offset origin) => DiarySceneLayout(
    bodySize: bodySize,
    toolbarHeight: toolbarHeight,
    horizontalPadding: horizontalPadding,
    verticalPadding: verticalPadding,
    gap: gap,
    portraitHeight: portraitHeight,
    bubbleHeight: bubbleHeight,
    actionHeight: actionHeight,
    compact: compact,
    bodyOrigin: origin,
  );

  factory DiarySceneLayout.home(
    BuildContext context,
    Size bodySize,
    CharacterCatalog catalog,
    String id,
    String action,
  ) {
    final compact =
        bodySize.height < 500 ||
        MediaQuery.textScalerOf(context).scale(17) > 22;
    final horizontal = compact ? (bodySize.width < 320 ? 12.0 : 16.0) : 24.0;
    final vertical = compact ? 4.0 : 8.0;
    final gap = compact ? 5.0 : 10.0;
    final width = bodySize.width - horizontal * 2;
    final padding = compact ? 10.0 : 20.0;
    final speech = jsonMap(catalog.speech[id] ?? catalog.speech['leon']);
    // Reserve enough for the existing Home, score and content phrases. Shorter
    // prompts do not shrink the bubble when entering the diary.
    const kinds = [
      'morningGreetings',
      'afternoonComments',
      'nightGreetings',
      'alreadyWrittenComments',
      'askTodayScore',
      'askYesterdayScore',
      'askContent',
      'highScoreReactions',
      'normalScoreReactions',
      'lowScoreReactions',
    ];
    var messageHeight = 0.0;
    for (final kind in kinds) {
      for (final text in speech[kind] as List) {
        messageHeight = math.max(
          messageHeight,
          _textHeight(
            context,
            text as String,
            sceneMessageStyle(context, compact),
            width - padding * 2 - 2,
          ),
        );
      }
    }
    final bubble = math
        .max(
          compact ? 0.0 : 130.0,
          padding * 2 +
              2 +
              (compact ? 4 : 8) +
              messageHeight +
              _textHeight(
                context,
                catalog.name(id),
                sceneNameStyle(context, compact),
                width - padding * 2 - 2,
              ),
        )
        .ceilToDouble();
    final start = math.max(
      56.0,
      _textHeight(
            context,
            action,
            homeStartStyle(context, compact: compact),
            width - 32,
          ) +
          (compact ? 16 : 24),
    );
    final drafts = math.max(
      48.0,
      _textHeight(
            context,
            '書きかけ9999件・続きを書く',
            homeDraftStyle(context, compact: compact),
            width - 16,
          ) +
          16,
    );
    final actions = math.max(112.0, start + 8 + drafts).ceilToDouble();
    return DiarySceneLayout(
      bodySize: bodySize,
      toolbarHeight: diaryHomeToolbarHeight(context),
      horizontalPadding: horizontal,
      verticalPadding: vertical,
      gap: gap,
      bubbleHeight: bubble,
      actionHeight: actions,
      portraitHeight: math.max(
        0,
        bodySize.height - vertical * 2 - gap * 2 - bubble - actions,
      ),
      compact: compact,
    );
  }
}
