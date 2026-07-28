import { RewardedAd, RewardedAdEventType, AdEventType } from 'react-native-google-mobile-ads';
import { REWARDED_AD_UNIT_ID } from '../constants/adUnits';
import { requestPersonalizedAdsPermission } from './trackingPermission';
import { getAppSettings } from '../storage/settingsStorage';
import { CHARACTERS } from '../constants/characters';
import { AdLoadCycle, AdLoadState } from './adLoadCycle';
import { initializeMobileAds } from './mobileAdsInitialization';

export type { AdLoadState };

// Bounds only the caller's UI wait. Native event listeners remain active so
// a delayed OPENED or EARNED_REWARD can still be handled.
const SHOW_START_TIMEOUT_MS = 15000;

// Keep observing a timed-out native show long enough for a normal video and
// delayed terminal callbacks, without retaining the old ten-minute lock.
const NATIVE_EVENT_MONITOR_MS = 2 * 60 * 1000;

// Grace window kept alive for EARNED_REWARD only, after CLOSED or ERROR
// arrives before any reward has been observed. On both platforms the SDK
// normally fires EARNED_REWARD and CLOSED within the same tick or two; the
// only realistic delay is JS-thread backlog (e.g. mid-navigation) pushing
// delivery by up to roughly a second on slower devices. 4 seconds gives a
// comfortable margin over that while staying clearly bounded, so cleanup
// and the next preload are never held up noticeably.
const REWARD_GRACE_MS = 4000;

const cycle = new AdLoadCycle<RewardedAd>({
  label: '[RewardedAd]',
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

export function isRewardedAdShowInProgress(): boolean {
  return showInProgress;
}

/**
 * Starts a background load unconditionally. No-op if already loading or
 * already loaded (idempotent). Use this when the caller already knows an ad
 * is wanted right now (the user just tapped an unlock button, or explicitly
 * pressed "retry") — for the "is one even needed" check, use
 * ensureRewardedAdPreloadedIfNeeded() instead.
 */
export function preloadRewardedAd(): void {
  void startRewardedLoad(true, 'user-request');
}

export async function retryRewardedAdPreloadIfNeeded(reason = 'explicit'): Promise<void> {
  if (!(await hasUnlockableCharacters())) {
    console.log('[RewardedAd] retry skipped; no unlockable characters remain');
    return;
  }
  await startRewardedLoad(true, reason);
}

async function startRewardedLoad(force: boolean, reason: string): Promise<void> {
  const initialized = await initializeMobileAds(`rewarded-${reason}`);
  if (!initialized) {
    console.warn('[RewardedAd] preload skipped; Ads SDK initialization unavailable');
    return;
  }
  if (force) cycle.retryNow();
  else cycle.preload();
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
  if (!(await hasUnlockableCharacters())) {
    console.log('[RewardedAd] preload skipped; no unlockable characters remain');
    return;
  }
  await startRewardedLoad(false, 'ambient');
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
export function showLoadedRewardedAd(
  onLateReward?: () => void | Promise<void>,
): Promise<boolean> {
  if (showInProgress) {
    console.log('[RewardedAd] show skipped; already in progress');
    return Promise.resolve(false);
  }

  const ad = cycle.takeLoadedAd();
  if (ad === null) {
    console.log('[RewardedAd] show skipped; no loaded ad; state:', cycle.getState());
    return Promise.resolve(false);
  }

  showInProgress = true;
  console.log('[RewardedAd] show start');

  return new Promise((resolve) => {
    let earned = false;
    let uiSettled = false;
    let nativeSettled = false;
    let lateRewardDelivered = false;
    let openWaitTimeoutId: ReturnType<typeof setTimeout> | null = null;
    let nativeMonitorTimeoutId: ReturnType<typeof setTimeout> | null = null;
    let rewardGraceTimeoutId: ReturnType<typeof setTimeout> | null = null;
    // Separate from uiSettled: uiSettled can already be true from the
    // OPENED-timeout path (delayed OPENED still to come) while the terminal
    // CLOSED/ERROR shutdown below has not run yet. Guards re-entry if CLOSED
    // and ERROR both fire.
    let terminalHandled = false;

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
        console.warn('[RewardedAd] unsubscribe threw:', error);
      }
    };
    const clearOpenWait = () => {
      if (openWaitTimeoutId !== null) {
        clearTimeout(openWaitTimeoutId);
        openWaitTimeoutId = null;
      }
    };
    const clearNativeMonitor = () => {
      if (nativeMonitorTimeoutId !== null) {
        clearTimeout(nativeMonitorTimeoutId);
        nativeMonitorTimeoutId = null;
      }
    };
    const clearRewardGrace = () => {
      if (rewardGraceTimeoutId !== null) {
        clearTimeout(rewardGraceTimeoutId);
        rewardGraceTimeoutId = null;
      }
    };

    // Resolving the UI does not end native observation.
    const resolveUi = (result: boolean) => {
      if (uiSettled) return;
      uiSettled = true;
      resolve(result);
    };

    const deliverLateReward = () => {
      if (!uiSettled || lateRewardDelivered || !onLateReward) return;
      lateRewardDelivered = true;
      Promise.resolve(onLateReward()).catch((error) => {
        console.warn('[RewardedAd] late reward callback failed:', error);
      });
    };

    // True end of this attempt: everything (including the reward listener)
    // is torn down, the reserved ad is released, and — since the cycle is
    // now idle again — the next rewarded ad can be preloaded. Reached either
    // immediately (reward already known, or the 2-minute backstop) or after
    // the short reward-grace window below expires.
    const finishNative = () => {
      if (nativeSettled) return;
      nativeSettled = true;
      try { clearOpenWait(); } catch (error) { console.warn('[RewardedAd] clear OPENED wait timer threw:', error); }
      try { clearNativeMonitor(); } catch (error) { console.warn('[RewardedAd] clear native monitor threw:', error); }
      try { clearRewardGrace(); } catch (error) { console.warn('[RewardedAd] clear reward grace timer threw:', error); }
      safeUnsub(unsubReward);
      safeUnsub(unsubOpened);
      safeUnsub(unsubError);
      safeUnsub(unsubClosed);
      try {
        cycle.consumeShownAd();
      } catch (error) {
        console.warn('[RewardedAd] consumeShownAd threw:', error);
      }
      showInProgress = false;
      deliverLateReward();
      resolveUi(earned);
      console.log('[RewardedAd] native show observation finished; earned:', earned);
      // Service-side auto-preload: the OPENED-timeout path's screen-side
      // finally() runs while this ad is still reserved and no-ops, so this
      // is the one place that reliably fires once the cycle is idle again.
      void ensureRewardedAdPreloadedIfNeeded();
    };

    // CLOSED/ERROR release the UI and the ordinary listeners right away. If
    // a reward already arrived (or this is a repeat call after settlement)
    // there is nothing left to wait for. Otherwise EARNED_REWARD may simply
    // not have been delivered yet — keep only the reward listener alive for
    // a short, bounded grace window instead of dropping it immediately.
    const finishUiKeepRewardGrace = () => {
      if (terminalHandled || nativeSettled) return;
      terminalHandled = true;
      clearOpenWait();
      clearNativeMonitor();
      safeUnsub(unsubOpened);
      safeUnsub(unsubError);
      safeUnsub(unsubClosed);
      resolveUi(earned); // no-op if the OPENED-timeout already resolved the UI
      if (earned) {
        finishNative();
        return;
      }
      console.log('[RewardedAd] terminal UI event before reward; grace window ms:', REWARD_GRACE_MS);
      rewardGraceTimeoutId = setTimeout(() => {
        rewardGraceTimeoutId = null;
        console.log('[RewardedAd] reward grace window elapsed with no EARNED_REWARD');
        finishNative();
      }, REWARD_GRACE_MS);
    };

    try {
      unsubReward = ad.addAdEventListener(RewardedAdEventType.EARNED_REWARD, () => {
        // Multiple reward events are collapsed to one persistence callback.
        if (nativeSettled || earned) return;
        earned = true;
        console.log('[RewardedAd] EARNED_REWARD');
        deliverLateReward();
        if (rewardGraceTimeoutId !== null) {
          // The reward we were waiting out the grace window for just arrived.
          finishNative();
        }
      });
      unsubOpened = ad.addAdEventListener(AdEventType.OPENED, () => {
        if (nativeSettled) return;
        console.log('[RewardedAd] OPENED');
        clearOpenWait();
        clearNativeMonitor();
        nativeMonitorTimeoutId = setTimeout(() => {
          console.warn('[RewardedAd] no CLOSED/ERROR after OPENED within', NATIVE_EVENT_MONITOR_MS, 'ms');
          finishNative();
        }, NATIVE_EVENT_MONITOR_MS);
      });
      unsubError = ad.addAdEventListener(AdEventType.ERROR, (error) => {
        if (nativeSettled) return;
        console.warn('[RewardedAd] ERROR:', error);
        // A reward already confirmed by EARNED_REWARD stands even if the SDK
        // then reports an error tearing the ad down; if not, ERROR gets the
        // same short reward-grace treatment as CLOSED (safe if both fire).
        finishUiKeepRewardGrace();
      });
      unsubClosed = ad.addAdEventListener(AdEventType.CLOSED, () => {
        if (nativeSettled) return;
        console.log('[RewardedAd] CLOSED');
        finishUiKeepRewardGrace();
      });

      openWaitTimeoutId = setTimeout(() => {
        console.warn('[RewardedAd] show timeout; OPENED not received within', SHOW_START_TIMEOUT_MS, 'ms');
        openWaitTimeoutId = null;
        resolveUi(false);
      }, SHOW_START_TIMEOUT_MS);

      nativeMonitorTimeoutId = setTimeout(() => {
        console.warn('[RewardedAd] native event monitor expired after', NATIVE_EVENT_MONITOR_MS, 'ms');
        finishNative();
      }, NATIVE_EVENT_MONITOR_MS);

      Promise.resolve(ad.show()).catch((error) => {
        console.warn('[RewardedAd] show() rejected:', error);
        finishNative();
      });
    } catch (error) {
      console.warn('[RewardedAd] show() threw synchronously:', error);
      finishNative();
    }
  });
}
