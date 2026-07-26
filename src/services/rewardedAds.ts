import { RewardedAd, RewardedAdEventType, AdEventType } from 'react-native-google-mobile-ads';
import { REWARDED_AD_UNIT_ID } from '../constants/adUnits';
import { requestPersonalizedAdsPermission } from './trackingPermission';
import { getAppSettings } from '../storage/settingsStorage';
import { CHARACTERS } from '../constants/characters';
import { AdLoadCycle, AdLoadState } from './adLoadCycle';

export type { AdLoadState };

// Diagnostic only — logs if OPENED hasn't arrived this long after show() was
// called. show() has already been accepted natively at that point and
// cannot be cancelled from here, so a missing OPENED does NOT mean the ad
// will never display; it must never trigger finish()/cleanup/navigation.
const SHOW_START_WARN_MS = 8000;

// Once OPENED does arrive, this bounds how long we wait for a terminal
// CLOSED/ERROR before giving up — a safety net for the SDK simply never
// firing either, not a real expectation. 10 minutes comfortably exceeds any
// real rewarded-video length so it never cuts a normal viewing short.
const WATCHDOG_MS = 10 * 60 * 1000;

const cycle = new AdLoadCycle<RewardedAd>({
  label: '[rewardedAds]',
  loadedEventType: RewardedAdEventType.LOADED,
  createAd: async () => {
    const personalized = await requestPersonalizedAdsPermission();
    return RewardedAd.createForAdRequest(REWARDED_AD_UNIT_ID, {
      requestNonPersonalizedAdsOnly: !personalized,
    });
  },
});

// Synchronous, module-level guard: makes "is a show already running" an
// atomic check independent of React state/effect timing. Set true at the
// very top of showLoadedRewardedAd() (before any await) and only cleared
// once that show's outcome is fully settled.
let showInProgress = false;

export function getRewardedAdState(): AdLoadState {
  return cycle.getState();
}

export function subscribeRewardedAdState(listener: () => void): () => void {
  return cycle.subscribe(listener);
}

/**
 * Starts a background load unconditionally. No-op if already loading or
 * already loaded (idempotent). Use this when the caller already knows an ad
 * is wanted right now (the user just tapped an unlock button, or explicitly
 * pressed "retry") — for the "is one even needed" check, use
 * ensureRewardedAdPreloadedIfNeeded() instead.
 */
export function preloadRewardedAd(): void {
  cycle.preload();
}

async function hasUnlockableCharacters(): Promise<boolean> {
  const settings = await getAppSettings();
  return CHARACTERS.some(
    (c) => c.unlockType === 'reward_ad' && !settings.unlockedCharacterIds.includes(c.id),
  );
}

/**
 * The single entry point for "ambient" preloading — call this from app
 * startup, after a character unlock completes (success or failure), on
 * CharacterScreen focus, or anywhere else that just wants to make sure a
 * rewarded ad is preloaded if one is actually useful right now. Reads the
 * latest persisted settings each time, so it always reflects the current
 * unlock state rather than a value some caller happened to have on hand.
 *
 * No-ops (loads nothing) if every reward_ad-unlockable character is already
 * unlocked. Delegates the "already loading/loaded" guard to preload()
 * itself, so calling this repeatedly is always safe and never stacks
 * duplicate loads. From a 'failed' state this DOES start a fresh attempt
 * (matching preload()'s own behavior) — callers are responsible for only
 * invoking this at meaningful, finite trigger points (not on a recurring
 * timer), so a failed load doesn't retry forever on its own.
 */
export async function ensureRewardedAdPreloadedIfNeeded(): Promise<void> {
  if (!(await hasUnlockableCharacters())) return;
  cycle.preload();
}

/**
 * Shows the currently preloaded rewarded ad. Resolves false immediately —
 * without touching the loaded ad at all — if a show is already in progress
 * or nothing is loaded, so a double-tap or a race between the auto-show
 * effect and a manual tap can never call ad.show() twice.
 *
 * Resolves true iff EARNED_REWARD fired at any point during this show,
 * regardless of what happens afterwards (a later ERROR does not flip a
 * confirmed reward back to false). The reserved ad is discarded once the
 * show settles, either way — it is never shown a second time.
 */
export function showLoadedRewardedAd(): Promise<boolean> {
  if (showInProgress) return Promise.resolve(false);

  const ad = cycle.takeLoadedAd();
  if (ad === null) return Promise.resolve(false);

  showInProgress = true;

  return new Promise((resolve) => {
    let earned = false;
    let settled = false;
    let startWarnTimeoutId: ReturnType<typeof setTimeout> | null = null;
    let watchdogTimeoutId: ReturnType<typeof setTimeout> | null = null;

    // Initialized as safe no-ops so that if registration throws partway
    // through (see the outer try/catch below), finish() can unconditionally
    // call all four — the ones never actually registered are harmless no-ops,
    // the ones that succeeded still get torn down.
    let unsubReward: () => void = () => {};
    let unsubOpened: () => void = () => {};
    let unsubError: () => void = () => {};
    let unsubClosed: () => void = () => {};

    const safeUnsub = (unsub: () => void) => {
      try {
        unsub();
      } catch (error) {
        console.warn('[rewardedAds] unsubscribe threw:', error);
      }
    };
    const clearStartWarn = () => {
      if (startWarnTimeoutId !== null) {
        clearTimeout(startWarnTimeoutId);
        startWarnTimeoutId = null;
      }
    };
    const clearWatchdog = () => {
      if (watchdogTimeoutId !== null) {
        clearTimeout(watchdogTimeoutId);
        watchdogTimeoutId = null;
      }
    };

    // Idempotent — every terminal path (event, watchdog, sync throw, async
    // reject) funnels through here exactly once. Individual cleanup steps
    // are isolated so one throwing step never skips the rest, and resolve()
    // always runs last.
    const finish = (result: boolean) => {
      if (settled) return;
      settled = true;
      try { clearStartWarn(); } catch (error) { console.warn('[rewardedAds] clearStartWarn threw:', error); }
      try { clearWatchdog(); } catch (error) { console.warn('[rewardedAds] clearWatchdog threw:', error); }
      safeUnsub(unsubReward);
      safeUnsub(unsubOpened);
      safeUnsub(unsubError);
      safeUnsub(unsubClosed);
      try {
        cycle.consumeShownAd();
      } catch (error) {
        console.warn('[rewardedAds] consumeShownAd threw:', error);
      }
      showInProgress = false;
      resolve(result);
    };

    try {
      unsubReward = ad.addAdEventListener(RewardedAdEventType.EARNED_REWARD, () => {
        // May fire more than once in theory; `earned` only needs to flip
        // once and finish() itself is guarded by `settled`.
        earned = true;
      });
      unsubOpened = ad.addAdEventListener(AdEventType.OPENED, () => {
        // Ad actually started presenting — the diagnostic "did show() even
        // work" timer is no longer meaningful. Arm the real safety net
        // instead: a bound on how long we wait for CLOSED/ERROR now that
        // the ad is genuinely on screen.
        clearStartWarn();
        clearWatchdog();
        watchdogTimeoutId = setTimeout(() => {
          console.warn('[rewardedAds] no CLOSED/ERROR received', WATCHDOG_MS, 'ms after OPENED — releasing via watchdog');
          finish(earned);
        }, WATCHDOG_MS);
      });
      unsubError = ad.addAdEventListener(AdEventType.ERROR, (error) => {
        console.warn('[rewardedAds] show failed:', error);
        // A reward already confirmed by EARNED_REWARD stands even if the SDK
        // then reports an error tearing the ad down.
        finish(earned);
      });
      unsubClosed = ad.addAdEventListener(AdEventType.CLOSED, () => {
        finish(earned);
      });

      startWarnTimeoutId = setTimeout(() => {
        console.warn('[rewardedAds] OPENED not received within', SHOW_START_WARN_MS, 'ms (diagnostic only — show() was already accepted natively, so this does not fail or cancel anything)');
      }, SHOW_START_WARN_MS);

      Promise.resolve(ad.show()).catch((error) => {
        console.warn('[rewardedAds] show() rejected:', error);
        finish(earned);
      });
    } catch (error) {
      console.warn('[rewardedAds] show() threw synchronously:', error);
      finish(earned);
    }
  });
}
