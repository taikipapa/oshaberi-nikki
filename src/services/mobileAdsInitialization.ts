import { getTrackingPermissionResult } from './trackingPermission';

export type MobileAdsInitializationState = 'idle' | 'initializing' | 'initialized' | 'failed';

export const MOBILE_ADS_UI_WAIT_TIMEOUT_MS = 12000;
const AD_ID_SOURCE = __DEV__ ? 'test' : 'prod';

let state: MobileAdsInitializationState = 'idle';
let initializationPromise: Promise<boolean> | null = null;
let attempt = 0;
const listeners = new Set<() => void>();

function setState(next: MobileAdsInitializationState): void {
  if (state === next) return;
  console.log('[AdsInit] state:', state, '->', next);
  state = next;
  listeners.forEach((listener) => listener());
}

export function getMobileAdsInitializationState(): MobileAdsInitializationState {
  return state;
}

export function subscribeMobileAdsInitialization(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

function summarizeAdapters(statuses: unknown): string {
  if (!statuses || typeof statuses !== 'object') return 'unavailable';
  return `${Object.keys(statuses as object).length} adapter(s)`;
}

/**
 * Starts exactly one native initialization at a time. Once native initialize()
 * has started, its Promise remains authoritative until it really settles.
 *
 * Every attempt first awaits the single authoritative ATT resolution — this
 * is the one shared gate that guarantees the native Ads SDK never starts
 * while tracking permission is undetermined, regardless of which caller
 * (app startup, AdBanner mount, rewarded/interstitial preload) triggers it.
 */
export function initializeMobileAds(reason = 'unspecified'): Promise<boolean> {
  if (state === 'initialized') return Promise.resolve(true);
  if (initializationPromise !== null) {
    console.log('[AdsInit] sharing authoritative initialization; reason:', reason);
    return initializationPromise;
  }

  attempt++;
  const thisAttempt = attempt;
  setState('initializing');
  console.log(
    '[AdsInit] initialize requested; attempt:', thisAttempt,
    'reason:', reason,
    '- awaiting ATT settlement first',
  );

  initializationPromise = (async (): Promise<boolean> => {
    try {
      await getTrackingPermissionResult();
      if (thisAttempt !== attempt) return false;
      console.log(
        '[AdsInit] ATT settled; native initialize invoked; attempt:', thisAttempt,
        'ad IDs:', AD_ID_SOURCE,
      );
      const module = await import('react-native-google-mobile-ads');
      const statuses = await module.default().initialize();
      if (thisAttempt !== attempt) {
        console.warn('[AdsInit] stale success ignored; attempt:', thisAttempt);
        return false;
      }
      console.log(
        '[AdsInit] initialize success; attempt:', thisAttempt,
        'adapters:', summarizeAdapters(statuses),
      );
      setState('initialized');
      return true;
    } catch (error) {
      if (thisAttempt !== attempt) return false;
      console.warn('[AdsInit] initialize failed; attempt:', thisAttempt, error);
      // Clear the shared reference BEFORE the state notification below: a
      // subscriber reacting synchronously to 'failed' by retrying must see
      // initializationPromise already null, so it starts a genuinely new
      // attempt instead of being handed this already-settled Promise.
      initializationPromise = null;
      setState('failed');
      return false;
    }
  })();

  return initializationPromise;
}

/**
 * A finite observer wait only. Timeout never cancels or replaces the native
 * Promise; state remains initializing and late success is still published.
 */
export function waitForMobileAdsInitialization(
  timeoutMs = MOBILE_ADS_UI_WAIT_TIMEOUT_MS,
): Promise<boolean> {
  const authoritative = initializeMobileAds('waiter');
  return new Promise<boolean>((resolve) => {
    let settled = false;
    const finish = (initialized: boolean) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      resolve(initialized);
    };
    const timer = setTimeout(() => {
      console.warn('[AdsInit] observer wait timed out; native initialization continues');
      finish(false);
    }, timeoutMs);
    authoritative.then(finish);
  });
}
