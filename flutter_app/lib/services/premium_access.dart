import '../domain/models.dart';
import '../domain/ui_theme.dart';
import 'character_access.dart';
import 'subscription.dart';

// Legacy settings are never proof of a purchase.
bool hasPremium(DiarySettings settings) => subscription.active;

String effectiveSelected(DiarySettings settings, {DateTime? now}) =>
    hasPremium(settings)
    ? settings.fields['selectedCharacterId'] as String? ?? settings.selected
    : regularSelected(settings, now: now);

UiThemeKind? effectiveTheme(DiarySettings settings) {
  final selected = settings.uiTheme;
  if (selected?.premium != true || hasPremium(settings)) return selected;
  final previous = readUiTheme(
    settings.fields.containsKey('freeThemeBeforeSubscription')
        ? settings.fields['freeThemeBeforeSubscription']
        : settings.fields['premiumTest'] is Map
        ? jsonMap(settings.fields['premiumTest'])['previousUiTheme']
        : null,
  );
  return previous?.premium == true ? null : previous;
}
