// Release-phase configuration.
//
// The initial App Store submission ships with ads fully paused and only a
// subset of characters selectable. To restore ads + the full character
// roster in a later update, flip RELEASE_MODE below to 'ads_enabled' — every
// ad entry point and the character availability check already read from the
// derived flags here, so no other file needs to change.

export type ReleaseMode = 'initial_no_ads' | 'ads_enabled';

// Returning through a function (rather than a bare literal const) keeps
// RELEASE_MODE's type as the full ReleaseMode union instead of narrowing to
// the single literal below — otherwise TypeScript would flag every
// RELEASE_MODE === 'ads_enabled' comparison as always-false.
function resolveReleaseMode(): ReleaseMode {
  return 'initial_no_ads';
}

export const RELEASE_MODE: ReleaseMode = resolveReleaseMode();

// Master switch for anything ad-related: ATT prompting, Google Mobile Ads
// SDK initialization, banner mounting, rewarded ad load/show, interstitial
// ad load/show.
export const ADS_ENABLED: boolean = RELEASE_MODE === 'ads_enabled';

// Specifically gates the "watch an ad to unlock a character" flow in
// CharacterScreen. Kept separate from ADS_ENABLED in case a future release
// wants banner/interstitial ads back before reward-based unlocks.
export const REWARDED_CHARACTER_UNLOCK_ENABLED: boolean = ADS_ENABLED;

// Characters selectable in this release build, independent of any saved
// unlock state in AsyncStorage. An empty array means "no restriction" —
// every character the user has unlocked (or that is unlocked by default)
// remains selectable, which is the normal ads-enabled behavior.
export const RELEASE_AVAILABLE_CHARACTER_IDS: readonly string[] =
  RELEASE_MODE === 'initial_no_ads' ? ['leon', 'miria'] : [];

export function isCharacterReleaseAvailable(characterId: string): boolean {
  if (RELEASE_AVAILABLE_CHARACTER_IDS.length === 0) return true;
  return RELEASE_AVAILABLE_CHARACTER_IDS.includes(characterId);
}
