import AsyncStorage from '@react-native-async-storage/async-storage';
import { InterstitialAd, AdEventType } from 'react-native-google-mobile-ads';
import { INTERSTITIAL_AD_UNIT_ID } from '../constants/adUnits';
import { requestPersonalizedAdsPermission } from './trackingPermission';
import { AdLoadCycle } from './adLoadCycle';
import {
  getMobileAdsInitializationState,
  initializeMobileAds,
} from './mobileAdsInitialization';

const STORAGE_KEY = 'interstitial_last_date';

// Bounds only navigation delay. Native event listeners remain active so a
// delayed OPENED can still consume the daily slot correctly.
const SHOW_START_TIMEOUT_MS = 8000;
const LOAD_WAIT_BEFORE_NAVIGATION_MS = 1500;

// Continue observing delayed OPENED/terminal callbacks for two minutes. The
// navigation wait is released independently after SHOW_START_TIMEOUT_MS.
const NATIVE_EVENT_MONITOR_MS = 2 * 60 * 1000;

function todayString(): string {
  const d = new Date();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

// In-memory mirror of "shown today", authoritative the instant OPENED fires
// — checked before falling back to AsyncStorage so a preload/show decision
// made microseconds after OPENED (before the async persist write below has
// resolved) can't race past a stale on-disk value. Holds the date string the
// flag applies to so a day rollover naturally invalidates it.
let inMemoryShownDate: string | null = null;

async function hasShownToday(): Promise<boolean> {
  const today = todayString();
  if (inMemoryShownDate === today) return true;
  try {
    const stored = await AsyncStorage.getItem(STORAGE_KEY);
    return stored === today;
  } catch {
    return false;
  }
}

// Synchronous: flips the in-memory flag immediately, then persists in the
// background. Safe to call more than once (e.g. multiple OPENED events) —
// only the first call for a given day does anything. If persistence fails,
// the in-memory flag still holds for the rest of this app session (so we
// never show a second interstitial today just because the disk write
// failed); only after a restart could the failed write allow a re-show,
// which is an acceptable, logged trade-off rather than blocking navigation
// to retry the write.
function markShownTodaySync(): void {
  const today = todayString();
  if (inMemoryShownDate === today) return;
  inMemoryShownDate = today;
  AsyncStorage.setItem(STORAGE_KEY, today).catch((error) => {
    console.warn('[InterstitialAd] failed to persist shown-today flag:', error);
  });
}

const cycle = new AdLoadCycle<InterstitialAd>({
  label: '[InterstitialAd]',
  loadedEventType: AdEventType.LOADED,
  createAd: async () => {
    const personalized = await requestPersonalizedAdsPermission();
    return InterstitialAd.createForAdRequest(INTERSTITIAL_AD_UNIT_ID, {
      requestNonPersonalizedAdsOnly: !personalized,
    });
  },
});

let showInProgress = false;

/**
 * The single entry point for preloading the daily interstitial — call this
 * from app startup and from DiaryConfirmScreen's save-complete effect
 * (a fallback in case the startup attempt hasn't finished/failed/never
 * started). No-op if today's interstitial was already shown. Delegates the
 * "already loading/loaded" guard to preload() itself, so every caller
 * shares the same internal guard and calling this from multiple places
 * never stacks duplicate loads.
 */
export async function ensureDailyInterstitialPreloadedIfNeeded(): Promise<void> {
  await startDailyInterstitialLoad(false, 'ambient');
}

export async function retryDailyInterstitialPreloadIfNeeded(reason = 'explicit'): Promise<void> {
  await startDailyInterstitialLoad(true, reason);
}

async function startDailyInterstitialLoad(force: boolean, reason: string): Promise<void> {
  if (await hasShownToday()) {
    console.log('[InterstitialAd] preload skipped; already shown today');
    return;
  }
  const initialized = await initializeMobileAds(`interstitial-${reason}`);
  if (!initialized) {
    console.warn('[InterstitialAd] preload skipped; Ads SDK initialization unavailable');
    return;
  }
  if (force) cycle.retryNow();
  else cycle.preload();
}

/**
 * Shows the preloaded interstitial if one is ready. An in-flight load is
 * allowed at most 1.5 seconds to finish; otherwise navigation proceeds.
 *
 * Today's "shown" flag is recorded (in memory immediately, on disk shortly
 * after) once the ad actually opens (AdEventType.OPENED) rather than waiting
 * for CLOSED — an OPENED ad has done its job even if it's then torn down
 * early by an error, and this avoids a second interstitial firing later the
 * same day. Resolution itself (which is what gates navigation) still waits
 * for CLOSED/ERROR/the post-OPENED watchdog so the caller doesn't navigate
 * home while the interstitial is still covering the screen. A show that
 * never loaded, or whose show() throws/rejects before ever opening, does
 * not consume the daily slot.
 */
export async function showPreloadedInterstitialIfReady(): Promise<void> {
  if (showInProgress) {
    console.log('[InterstitialAd] show skipped; already in progress');
    return;
  }
  if (getMobileAdsInitializationState() !== 'initialized') {
    console.log('[InterstitialAd] show skipped; retrying Ads SDK initialization');
    void initializeMobileAds('interstitial-show');
    return;
  }

  if (cycle.getState() === 'loading') {
    console.log('[InterstitialAd] waiting briefly for in-flight load; ms:', LOAD_WAIT_BEFORE_NAVIGATION_MS);
    await cycle.waitUntilLoaded(LOAD_WAIT_BEFORE_NAVIGATION_MS);
  }

  const ad = cycle.takeLoadedAd();
  if (ad === null) {
    console.log('[InterstitialAd] show skipped; no loaded ad; state:', cycle.getState());
    return;
  }
  showInProgress = true;
  console.log('[InterstitialAd] show start');

  await new Promise<void>((resolve) => {
    let uiSettled = false;
    let nativeSettled = false;
    let opened = false;
    let openWaitTimeoutId: ReturnType<typeof setTimeout> | null = null;
    let nativeMonitorTimeoutId: ReturnType<typeof setTimeout> | null = null;

    let unsubOpened: () => void = () => {};
    let unsubClosed: () => void = () => {};
    let unsubError: () => void = () => {};

    const safeUnsub = (unsub: () => void) => {
      try {
        unsub();
      } catch (error) {
        console.warn('[InterstitialAd] unsubscribe threw:', error);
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

    const resolveUi = () => {
      if (uiSettled) return;
      uiSettled = true;
      resolve();
    };

    // Native cleanup is idempotent and independent from navigation release.
    const finishNative = () => {
      if (nativeSettled) return;
      nativeSettled = true;
      try { clearOpenWait(); } catch (error) { console.warn('[InterstitialAd] clear OPENED wait timer threw:', error); }
      try { clearNativeMonitor(); } catch (error) { console.warn('[InterstitialAd] clear native monitor threw:', error); }
      safeUnsub(unsubOpened);
      safeUnsub(unsubClosed);
      safeUnsub(unsubError);
      try {
        cycle.consumeShownAd();
      } catch (error) {
        console.warn('[InterstitialAd] consumeShownAd threw:', error);
      }
      showInProgress = false;
      console.log('[InterstitialAd] show finished; opened:', opened);
      resolveUi();
    };

    try {
      unsubOpened = ad.addAdEventListener(AdEventType.OPENED, () => {
        if (nativeSettled) return;
        console.log('[InterstitialAd] OPENED');
        clearOpenWait();
        clearNativeMonitor();
        nativeMonitorTimeoutId = setTimeout(() => {
          console.warn('[InterstitialAd] no CLOSED/ERROR after OPENED within', NATIVE_EVENT_MONITOR_MS, 'ms');
          finishNative();
        }, NATIVE_EVENT_MONITOR_MS);
        if (!opened) {
          opened = true;
          markShownTodaySync();
        }
      });
      unsubClosed = ad.addAdEventListener(AdEventType.CLOSED, () => {
        if (nativeSettled) return;
        console.log('[InterstitialAd] CLOSED');
        finishNative();
      });
      unsubError = ad.addAdEventListener(AdEventType.ERROR, (error) => {
        if (nativeSettled) return;
        console.warn('[InterstitialAd] ERROR:', error);
        finishNative();
      });

      openWaitTimeoutId = setTimeout(() => {
        console.warn('[InterstitialAd] show timeout; OPENED not received within', SHOW_START_TIMEOUT_MS, 'ms');
        openWaitTimeoutId = null;
        resolveUi();
      }, SHOW_START_TIMEOUT_MS);

      nativeMonitorTimeoutId = setTimeout(() => {
        console.warn('[InterstitialAd] native event monitor expired after', NATIVE_EVENT_MONITOR_MS, 'ms');
        finishNative();
      }, NATIVE_EVENT_MONITOR_MS);

      Promise.resolve(ad.show()).catch((error) => {
        console.warn('[InterstitialAd] show() rejected:', error);
        finishNative();
      });
    } catch (error) {
      console.warn('[InterstitialAd] show() threw synchronously:', error);
      finishNative();
    }
  });
}
