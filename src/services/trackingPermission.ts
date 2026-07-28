import {
  requestTrackingPermissionsAsync,
  getTrackingPermissionsAsync,
  isAvailable,
  PermissionStatus,
} from 'expo-tracking-transparency';
import { AppState, AppStateStatus, Platform } from 'react-native';

const ACTIVE_WAIT_TIMEOUT_MS = 4000;
const ACTIVE_SETTLE_DELAY_MS = 350;
// Purely a marker for the 'status_pending' diagnostic state below — it does
// NOT time out or cancel the native call, and never triggers a retry.
const STATUS_PENDING_MARK_MS = 8000;
const APP_ACTIVE_POLL_DELAY_MS = 1500;
export const ATT_UI_WAIT_TIMEOUT_MS = 8000;

export type TrackingFlowState =
  | 'not_started'
  | 'checking_status'
  | 'status_pending'
  | 'waiting_for_app_active'
  | 'requesting'
  | 'settled'
  | 'unavailable'
  | 'error';

export type TrackingResolution =
  | 'granted'
  | 'denied_or_restricted'
  | 'unavailable'
  | 'error';

export interface TrackingPermissionResult {
  resolution: TrackingResolution;
  status: PermissionStatus | 'unavailable' | 'error';
  personalizedAdsAllowed: boolean;
  canAskAgain: boolean | null;
}

let flowState: TrackingFlowState = 'not_started';
let cachedResult: TrackingPermissionResult | null = null;
let resolutionInFlight: Promise<TrackingPermissionResult> | null = null;

// The single native getTrackingPermissionsAsync() call for this whole
// session. Once created it is authoritative: no timeout ever cancels it, and
// nothing ever issues a second concurrent or periodic native status call —
// a late resolve or reject is still delivered correctly to every awaiter.
let nativeStatusPromise: ReturnType<typeof getTrackingPermissionsAsync> | null = null;

const settlementListeners = new Set<() => void>();

function setFlowState(next: TrackingFlowState): void {
  if (flowState === next) return;
  console.log('[ATT] state:', flowState, '->', next);
  flowState = next;
}

export function getTrackingFlowState(): TrackingFlowState {
  return flowState;
}

/** True once ATT has genuinely settled this session (any outcome). */
export function isTrackingPermissionSettled(): boolean {
  return cachedResult !== null;
}

/** Notifies listeners exactly once, the moment ATT genuinely settles. */
export function subscribeTrackingPermissionSettlement(listener: () => void): () => void {
  settlementListeners.add(listener);
  return () => settlementListeners.delete(listener);
}

function delay(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function waitForActiveOnce(): Promise<boolean> {
  console.log('[ATT] AppState before wait:', AppState.currentState);
  if (AppState.currentState === 'active') return true;

  return new Promise<boolean>((resolve) => {
    let settled = false;
    let subscription: { remove(): void } | null = null;
    const finish = (active: boolean) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      subscription?.remove();
      resolve(active);
    };
    const timer = setTimeout(() => {
      console.warn('[ATT] AppState active wait timed out; will retry without enabling ads');
      finish(false);
    }, ACTIVE_WAIT_TIMEOUT_MS);
    subscription = AppState.addEventListener('change', (state: AppStateStatus) => {
      console.log('[ATT] AppState changed:', state);
      if (state === 'active') finish(true);
    });
    if (AppState.currentState === 'active') finish(true);
  });
}

async function waitUntilActive(): Promise<void> {
  setFlowState('waiting_for_app_active');
  while (!(await waitForActiveOnce())) {
    await delay(APP_ACTIVE_POLL_DELAY_MS);
  }
}

function resultFromResponse(
  response: Awaited<ReturnType<typeof getTrackingPermissionsAsync>>,
): TrackingPermissionResult {
  const personalizedAdsAllowed = response.status === PermissionStatus.GRANTED;
  return {
    resolution: personalizedAdsAllowed ? 'granted' : 'denied_or_restricted',
    status: response.status,
    personalizedAdsAllowed,
    canAskAgain: response.canAskAgain,
  };
}

// Starts (once) or reuses the single authoritative native status call. This
// is the fix for the Critical issue: a caller that gives up waiting must
// never cause a second native call to be issued — it just stops awaiting
// this same Promise, which keeps running in the background regardless.
function getAuthoritativeStatusPromise(): ReturnType<typeof getTrackingPermissionsAsync> {
  if (nativeStatusPromise === null) {
    console.log('[ATT] native status call start; sole call for this session');
    nativeStatusPromise = getTrackingPermissionsAsync();
  }
  return nativeStatusPromise;
}

async function getStatusSafely(): Promise<Awaited<ReturnType<typeof getTrackingPermissionsAsync>>> {
  setFlowState('checking_status');
  const authoritative = getAuthoritativeStatusPromise();
  // Diagnostic only: flips the observable flow state after a long wait, but
  // never rejects, cancels, or duplicates the native call above.
  const pendingMarker = setTimeout(() => {
    if (flowState === 'checking_status') {
      setFlowState('status_pending');
      console.warn(
        '[ATT] native status call exceeding', STATUS_PENDING_MARK_MS,
        'ms; still awaiting the single native Promise (no retry issued)',
      );
    }
  }, STATUS_PENDING_MARK_MS);
  try {
    return await authoritative;
  } finally {
    clearTimeout(pendingMarker);
  }
}

async function resolveTrackingPermission(): Promise<TrackingPermissionResult> {
  console.log('[ATT] start');
  try {
    if (Platform.OS !== 'ios') {
      console.log('[ATT] non-iOS platform; preserving existing personalized-ads behavior');
      setFlowState('unavailable');
      return {
        resolution: 'unavailable',
        status: 'unavailable',
        personalizedAdsAllowed: true,
        canAskAgain: null,
      };
    }

    const available = isAvailable();
    console.log('[ATT] API available:', available, 'platform:', Platform.OS);
    if (!available) {
      setFlowState('unavailable');
      return {
        resolution: 'unavailable',
        status: 'unavailable',
        personalizedAdsAllowed: false,
        canAskAgain: null,
      };
    }

    const current = await getStatusSafely();
    console.log(
      '[ATT] status before request:', current.status,
      'granted:', current.granted,
      'canAskAgain:', current.canAskAgain,
    );
    if (current.status !== PermissionStatus.UNDETERMINED) {
      setFlowState('settled');
      return resultFromResponse(current);
    }

    await waitUntilActive();
    await delay(ACTIVE_SETTLE_DELAY_MS);
    if (AppState.currentState !== 'active') {
      console.warn('[ATT] AppState left active during settle delay; waiting again');
      await waitUntilActive();
    }

    // Once this request starts it is the sole session request and has no
    // mechanical timeout. Ads stay blocked until the user answers or it rejects.
    setFlowState('requesting');
    console.log('[ATT] request executing; AppState:', AppState.currentState);
    const requested = await requestTrackingPermissionsAsync();
    console.log(
      '[ATT] request result:', requested.status,
      'granted:', requested.granted,
      'canAskAgain:', requested.canAskAgain,
    );
    setFlowState('settled');
    return resultFromResponse(requested);
  } catch (error) {
    setFlowState('error');
    console.warn('[ATT] error; continuing with non-personalized ads', error);
    return {
      resolution: 'error',
      status: 'error',
      personalizedAdsAllowed: false,
      canAskAgain: null,
    };
  }
}

/**
 * The sole full-session resolution. Ads callers must await this real
 * settlement — RootNavigator display does not, and must not, wait on this
 * (see waitForTrackingUiGate below).
 */
export function getTrackingPermissionResult(): Promise<TrackingPermissionResult> {
  if (cachedResult !== null) return Promise.resolve(cachedResult);
  if (resolutionInFlight !== null) return resolutionInFlight;

  resolutionInFlight = resolveTrackingPermission()
    .then((result) => {
      cachedResult = result;
      console.log(
        '[ATT] complete; resolution:', result.resolution,
        'personalized ads:', result.personalizedAdsAllowed,
      );
      settlementListeners.forEach((listener) => listener());
      return result;
    })
    .finally(() => {
      resolutionInFlight = null;
    });
  return resolutionInFlight;
}

/**
 * Finite UI-only gate. Timing out here never settles ATT and never permits Ads;
 * the sole resolution Promise continues in the background.
 */
export async function waitForTrackingUiGate(timeoutMs = ATT_UI_WAIT_TIMEOUT_MS): Promise<boolean> {
  const resolution = getTrackingPermissionResult();
  return new Promise<boolean>((resolve) => {
    let settled = false;
    const finish = (attSettled: boolean) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      resolve(attSettled);
    };
    const timer = setTimeout(() => {
      console.log('[ATT] UI wait elapsed; Ads remain blocked; state:', flowState);
      finish(false);
    }, timeoutMs);
    resolution.then(() => finish(true));
  });
}

export async function requestPersonalizedAdsPermission(): Promise<boolean> {
  return (await getTrackingPermissionResult()).personalizedAdsAllowed;
}

export async function getPersonalizedAdsAllowed(): Promise<boolean> {
  return requestPersonalizedAdsPermission();
}
