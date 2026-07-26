import AsyncStorage from '@react-native-async-storage/async-storage';
import { InterstitialAd, AdEventType } from 'react-native-google-mobile-ads';
import { INTERSTITIAL_AD_UNIT_ID } from '../constants/adUnits';
import { requestPersonalizedAdsPermission } from './trackingPermission';
import { AdLoadCycle } from './adLoadCycle';

const STORAGE_KEY = 'interstitial_last_date';

// Diagnostic only — logs if OPENED hasn't arrived this long after show() was
// called. show() has already been accepted natively at that point and
// cannot be cancelled from here, so a missing OPENED does NOT mean the ad
// will never display; it must never trigger finish()/cleanup/navigation.
const SHOW_START_WARN_MS = 8000;

// Once OPENED does arrive, this bounds how long we wait for a terminal
// CLOSED/ERROR before giving up on navigation ever being able to proceed —
// a safety net for the SDK simply never firing either. 10 minutes is a
// worst-case fallback, not a real expectation.
const WATCHDOG_MS = 10 * 60 * 1000;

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
    console.warn('[interstitialAds] failed to persist shown-today flag:', error);
  });
}

const cycle = new AdLoadCycle<InterstitialAd>({
  label: '[interstitialAds]',
  loadedEventType: AdEventType.LOADED,
  createAd: async () => {
    const personalized = await requestPersonalizedAdsPermission();
    return InterstitialAd.createForAdRequest(INTERSTITIAL_AD_UNIT_ID, {
      requestNonPersonalizedAdsOnly: !personalized,
    });
  },
});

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
  if (await hasShownToday()) return;
  cycle.preload();
}

/**
 * Shows the preloaded interstitial if one is ready. Never blocks the caller
 * waiting for a load: if the ad isn't loaded yet (still loading, failed, or
 * never started), resolves immediately so navigation can proceed.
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
  const ad = cycle.takeLoadedAd();
  if (ad === null) return;

  await new Promise<void>((resolve) => {
    let settled = false;
    let opened = false;
    let startWarnTimeoutId: ReturnType<typeof setTimeout> | null = null;
    let watchdogTimeoutId: ReturnType<typeof setTimeout> | null = null;

    let unsubOpened: () => void = () => {};
    let unsubClosed: () => void = () => {};
    let unsubError: () => void = () => {};

    const safeUnsub = (unsub: () => void) => {
      try {
        unsub();
      } catch (error) {
        console.warn('[interstitialAds] unsubscribe threw:', error);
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

    // Idempotent — every terminal path (CLOSED, ERROR, watchdog, sync throw,
    // async reject) funnels through here exactly once, and never leaves the
    // caller (ultimately, DiaryConfirmScreen's navigation-home flow) waiting
    // forever.
    const finish = () => {
      if (settled) return;
      settled = true;
      try { clearStartWarn(); } catch (error) { console.warn('[interstitialAds] clearStartWarn threw:', error); }
      try { clearWatchdog(); } catch (error) { console.warn('[interstitialAds] clearWatchdog threw:', error); }
      safeUnsub(unsubOpened);
      safeUnsub(unsubClosed);
      safeUnsub(unsubError);
      try {
        cycle.consumeShownAd();
      } catch (error) {
        console.warn('[interstitialAds] consumeShownAd threw:', error);
      }
      resolve();
    };

    try {
      unsubOpened = ad.addAdEventListener(AdEventType.OPENED, () => {
        clearStartWarn();
        if (!opened) {
          opened = true;
          markShownTodaySync();
        }
        // Real safety net now that the ad is genuinely on screen.
        clearWatchdog();
        watchdogTimeoutId = setTimeout(() => {
          console.warn('[interstitialAds] no CLOSED/ERROR received', WATCHDOG_MS, 'ms after OPENED — releasing via watchdog');
          finish();
        }, WATCHDOG_MS);
      });
      unsubClosed = ad.addAdEventListener(AdEventType.CLOSED, () => {
        finish();
      });
      unsubError = ad.addAdEventListener(AdEventType.ERROR, (error) => {
        console.warn('[interstitialAds] show failed:', error);
        finish();
      });

      startWarnTimeoutId = setTimeout(() => {
        console.warn('[interstitialAds] OPENED not received within', SHOW_START_WARN_MS, 'ms (diagnostic only — show() was already accepted natively, so this does not fail or cancel anything)');
      }, SHOW_START_WARN_MS);

      Promise.resolve(ad.show()).catch((error) => {
        console.warn('[interstitialAds] show() rejected:', error);
        finish();
      });
    } catch (error) {
      console.warn('[interstitialAds] show() threw synchronously:', error);
      finish();
    }
  });
}
