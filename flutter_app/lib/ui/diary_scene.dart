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

TextStyle homeStartStyle(BuildContext context, {bool compact = false}) =>
    (Theme.of(context).textTheme.labelLarge ?? const TextStyle(fontSize: 20))
        .copyWith(
          fontSize: compact ? 18 : 20,
          height: compact ? 1.2 : 1.3,
          fontWeight: FontWeight.bold,
        );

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
    verticalPadding + portraitHeight,
    width,
    bubbleHeight,
  );
  // Keep the action row anchored. Results give half of the space below the
  // bubble to the body, leaving the score and body bottom aligned across routes.
  double controlsGap({bool result = false}) => result ? gap : gap * 2;
  double controlsHeight({bool result = false}) =>
      actionHeight + (result ? gap : 0);

  /// Spacing between the input choices and the button below them.
  static const choiceGap = 8.0;

  /// Moves the input choices up so the space above and below them is equal,
  /// without resizing them or moving the button below.
  double get choiceLift => math.max(0, (controlsGap() - choiceGap) / 2);
  double get controlsTop => relativeBubble.bottom + controlsGap();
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
  ) => DiarySceneLayout.homeGeometry(context, bodySize);

  factory DiarySceneLayout.homeGeometry(BuildContext context, Size bodySize) {
    final compact =
        bodySize.height < 500 ||
        MediaQuery.textScalerOf(context).scale(17) > 22;
    final horizontal = compact ? (bodySize.width < 320 ? 12.0 : 16.0) : 24.0;
    final vertical = compact ? 4.0 : 8.0;
    final gap = compact ? 5.0 : 10.0;
    // Reserve the largest lower control panel once for every diary phase.
    // Long comments use explicit pages inside the common 130 logical pixels.
    const bubble = 130.0;
    final actions = math
        .max(
          152.0,
          math.max(48, MediaQuery.textScalerOf(context).scale(32) * 1.2) + 104,
        )
        .ceilToDouble();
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
