import '../domain/additional_cast.dart';
import '../domain/models.dart';
import '../domain/ui_theme.dart';
import 'character_access.dart';
import 'subscription.dart';

// Internal release builds must opt in explicitly; ordinary Store builds do not.
const premiumTestAvailable = simulationBuild || ownerStoreTest;
Map<String, dynamic> _testFields(DiarySettings settings) =>
    settings.fields['premiumTest'] is Map
    ? jsonMap(settings.fields['premiumTest'])
    : {};
bool testPremium(
  DiarySettings settings, {
  bool available = premiumTestAvailable,
}) => available && _testFields(settings)['enabled'] == true;

bool hasPremium(DiarySettings settings) =>
    testPremium(settings) || (!simulationBuild && subscription.active);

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
        : _testFields(settings)['previousUiTheme'],
  );
  return previous?.premium == true ? null : previous;
}

Map<String, dynamic> premiumTestUpdate(
  DiarySettings current,
  bool enabled, {
  DateTime? now,
}) {
  final previous = _testFields(current);
  if (!premiumTestAvailable || enabled == testPremium(current)) return {};
  if (!enabled &&
      ownerStoreTest &&
      (subscription.active || !subscription.canPersistFallback)) {
    return {
      'premiumTest': {...previous, 'enabled': false},
    };
  }
  if (enabled) {
    return {
      'premiumTest': {
        ...previous,
        'enabled': true,
        'previousCharacter': current.fields['selectedCharacterId'],
        'previousUiTheme': current.fields['uiTheme'],
      },
    };
  }
  final selected = current.fields['selectedCharacterId'];
  final previousId = previous['previousCharacter'] ?? current.selected;
  final priorSelection = DiarySettings({
    ...current.stored,
    'selectedCharacterId': previousId,
  });
  final safePrevious = selectedRewardExpired(priorSelection, now: now)
      ? regularSelected(priorSelection, now: now)
      : previousId;
  final restored =
      selected is String &&
          regularCharacterAvailable(current, selected, now: now)
      ? selected
      : additionalFallbacks.containsKey(selected) ||
            selectedRewardExpired(current, now: now)
      ? regularSelected(current, now: now)
      : safePrevious;
  return {
    'premiumTest': {...previous, 'enabled': false},
    'selectedCharacterId': restored,
    'uiTheme': previous['previousUiTheme'],
  };
}
