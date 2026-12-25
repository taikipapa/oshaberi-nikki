import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Keep NavigationBar's fixed footer geometry and tab semantics, while the
/// selected surface encloses both the icon and the entire label.
class DiaryNavigation extends StatelessWidget {
  const DiaryNavigation({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
  });
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  static const labels = ['ホーム', 'カレンダー', 'キャラクター', '設定'];
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final navigation = NavigationBarTheme.of(context);
    // The longest name decides one size for all four, so none of them wraps.
    final longest = labels.map((l) => l.length).reduce(math.max);
    final room =
        (MediaQuery.sizeOf(context).width / labels.length - 6) / longest;
    return NavigationBar(
      selectedIndex: selectedIndex,
      onDestinationSelected: onSelected,
      destinations: [
        for (var index = 0; index < labels.length; index++)
          Builder(
            builder: (context) {
              final selected = selectedIndex == index;
              final states = <WidgetState>{if (selected) WidgetState.selected};
              final ink =
                  navigation.iconTheme?.resolve(states)?.color ??
                  (selected
                      ? theme.colorScheme.onPrimaryContainer
                      : theme.colorScheme.onSurfaceVariant);
              final labelStyle =
                  (navigation.labelTextStyle?.resolve(states) ??
                          theme.textTheme.labelMedium ??
                          const TextStyle(fontSize: 12))
                      .copyWith(
                        color: ink,
                        height: 1,
                        letterSpacing: 0,
                        wordSpacing: 0,
                      );
              final radius = BorderRadius.circular(16);
              return Padding(
                padding: const EdgeInsets.all(2),
                child: Semantics(
                  key: ValueKey('nav-semantics-$index'),
                  label: labels[index],
                  selected: selected,
                  button: true,
                  onTap: () => onSelected(index),
                  child: ExcludeSemantics(
                    child: Tooltip(
                      message: labels[index],
                      child: Ink(
                        key: ValueKey('nav-surface-$index'),
                        decoration: BoxDecoration(
                          borderRadius: radius,
                          color: selected
                              ? navigation.indicatorColor ??
                                    DiaryTheme.colours(context).selected
                              : Colors.transparent,
                        ),
                        child: InkWell(
                          key: ValueKey('nav-action-$index'),
                          borderRadius: radius,
                          onTap: () => onSelected(index),
                          child: Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (index == 2)
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.face_rounded,
                                        size: 24,
                                        color: ink,
                                        key: const ValueKey('nav-boy'),
                                      ),
                                      const SizedBox(width: 4),
                                      Icon(
                                        Icons.face_3_rounded,
                                        size: 24,
                                        color: ink,
                                        key: const ValueKey('nav-girl'),
                                      ),
                                    ],
                                  )
                                else
                                  Icon(
                                    [
                                      Icons.home_rounded,
                                      Icons.calendar_month_rounded,
                                      Icons.face_rounded,
                                      Icons.settings_outlined,
                                    ][index],
                                    size: 24,
                                    color: ink,
                                  ),
                                const SizedBox(height: 2),
                                Text(
                                  labels[index],
                                  maxLines: 1,
                                  softWrap: false,
                                  textScaler: TextScaler.linear(
                                    math.min(
                                          MediaQuery.textScalerOf(context)
                                              .scale(labelStyle.fontSize!),
                                          room,
                                        ) /
                                        labelStyle.fontSize!,
                                  ),
                                  key: ValueKey('nav-label-$index'),
                                  textAlign: TextAlign.center,
                                  style: labelStyle,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
      ],
    );
  }
}
