import { AdEventType } from 'react-native-google-mobile-ads';

export type AdLoadState = 'idle' | 'loading' | 'loaded' | 'failed' | 'cooldown';

const LOAD_TIMEOUT_MS = 15000;
const RETRY_DELAYS_MS = [3000, 6000];
const MAX_ATTEMPTS = 1 + RETRY_DELAYS_MS.length;
const FAILURE_COOLDOWN_MS = 30000;
const FINAL_COOLDOWN_MS = 60000;

interface LoadableAd {
  addAdEventListener(eventType: string, listener: (payload?: unknown) => void): () => void;
  load(): void;
}

function adErrorDetails(error: unknown): { code: string; message: string } {
  if (error && typeof error === 'object') {
    const value = error as { code?: unknown; message?: unknown };
    return {
      code: typeof value.code === 'string' ? value.code : 'unknown',
      message: typeof value.message === 'string' ? value.message : String(error),
    };
  }
  return { code: 'unknown', message: String(error) };
}

interface AdLoadCycleConfig<T extends LoadableAd> {
  // Tag used in console.warn output, e.g. '[rewardedAds]'.
  label: string;
  // Async so callers can resolve ATT/personalization before constructing the ad.
  createAd: () => Promise<T>;
  // RewardedAd fires RewardedAdEventType.LOADED instead of AdEventType.LOADED.
  loadedEventType: string;
}

/**
 * Drives a single ad through idle -> loading -> loaded/failed, with a fixed
 * number of automatic retries (fixed backoff) and a per-attempt timeout.
 *
 * Every load attempt gets its own token, on top of the cycle-wide
 * generation. Retries within the SAME preload() call share a generation but
 * get a new attempt token each time — this is what lets a stale attempt 1
 * LOADED/ERROR that arrives after attempt 2 has already started be ignored,
 * which a generation-only check (bumped only per preload()) could not catch.
 * Every callback closes over both its generation and its attempt token, and
 * checks both — plus that `this.currentAd` still points at the exact ad
 * instance the callback was registered on — before touching state.
 *
 * Showing the ad is intentionally out of scope here: callers take the loaded
 * ad via takeLoadedAd()/consumeShownAd() and drive their own show()/CLOSED/
 * EARNED_REWARD listeners, since that part differs between ad types.
 */
export class AdLoadCycle<T extends LoadableAd> {
  private config: AdLoadCycleConfig<T>;
  private state: AdLoadState = 'idle';
  private generation = 0;
  private attemptToken = 0;
  private attemptCount = 0;
  private reserved = false;
  private cooldownRecoveryUsed = false;
  private retryTimer: ReturnType<typeof setTimeout> | null = null;

  // Fields describing the current attempt only. Always paired with
  // attemptToken: a callback is only allowed to touch these if the
  // generation+attemptToken it captured still match current values.
  private currentAd: T | null = null;
  private currentLoadTimer: ReturnType<typeof setTimeout> | null = null;
  private currentUnsubscribers: Array<() => void> = [];

  private listeners = new Set<() => void>();

  constructor(config: AdLoadCycleConfig<T>) {
    this.config = config;
  }

  getState(): AdLoadState {
    return this.state;
  }

  subscribe(listener: () => void): () => void {
    this.listeners.add(listener);
    return () => this.listeners.delete(listener);
  }

  /** Starts a fresh load cycle. No-op if already loading or already loaded. */
  preload(): void {
    if (this.state === 'loading' || this.state === 'loaded' || this.state === 'cooldown') {
      console.log(`${this.config.label} preload skipped; state:`, this.state);
      return;
    }
    this.cooldownRecoveryUsed = false;
    this.startCycle();
  }

  /** User/AppState recovery entry point; bypasses a failure cooldown safely. */
  retryNow(): void {
    if (this.state === 'loading' || this.state === 'loaded') return;
    if (this.retryTimer !== null) {
      clearTimeout(this.retryTimer);
      this.retryTimer = null;
    }
    this.teardownCurrentAttempt();
    this.cooldownRecoveryUsed = false;
    this.startCycle();
  }

  /** Waits briefly for an in-flight load without starting an unbounded UI wait. */
  waitUntilLoaded(timeoutMs: number): Promise<boolean> {
    if (this.state === 'loaded') return Promise.resolve(true);
    if (this.state !== 'loading') return Promise.resolve(false);
    return new Promise((resolve) => {
      let settled = false;
      const finish = (loaded: boolean) => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        unsubscribe();
        resolve(loaded);
      };
      const unsubscribe = this.subscribe(() => {
        if (this.state === 'loaded') finish(true);
        else if (this.state === 'failed' || this.state === 'cooldown' || this.state === 'idle') finish(false);
      });
      const timer = setTimeout(() => finish(this.state === 'loaded'), timeoutMs);
    });
  }

  // Does NOT touch cooldownRecoveryUsed — callers decide that. preload() and
  // retryNow() reset it (a fresh user/AppState-driven cycle deserves the
  // full retry+cooldown+one-recovery+final-cooldown sequence); the internal
  // auto-recovery call in scheduleRetryOrFail() deliberately leaves it
  // `true` so a second failure goes straight to the final cooldown instead
  // of resetting back to the short 30s cooldown forever.
  private startCycle(): void {
    this.generation++;
    this.attemptCount = 0;
    this.beginAttempt();
  }

  /**
   * Atomically hands out the loaded ad. Returns null if not loaded, or if
   * already reserved by an earlier takeLoadedAd() call that hasn't been
   * released via consumeShownAd() yet — the same ad instance can never be
   * taken twice.
   */
  takeLoadedAd(): T | null {
    if (this.state !== 'loaded' || this.reserved) return null;
    this.reserved = true;
    return this.currentAd;
  }

  /**
   * Marks the currently-reserved ad as spent (shown, or its show attempt
   * finished/failed) and returns the cycle to idle so a fresh preload can
   * start. The ad is never handed out again after this call. Swallows its
   * own errors (there is nothing left to tear down beyond simple field
   * resets) so a caller's cleanup sequence can safely wrap this in a
   * try/catch without it ever being the thing that throws.
   */
  consumeShownAd(): void {
    this.generation++;
    this.currentAd = null;
    this.reserved = false;
    this.attemptCount = 0;
    this.setState('idle');
  }

  /**
   * Full teardown — including an already-loaded, unused ad — back to a
   * clean idle cycle, reusable afterward exactly like a fresh cycle (this is
   * a reset, not a true dispose: nothing here prevents preload() from being
   * called again immediately after). Unlike pause() (which only cancels
   * in-flight loading and deliberately preserves a loaded ad for reuse),
   * reset() also drops a loaded-but-unshown ad. Not part of normal screen
   * navigation; intended for Fast Refresh remounting this module, or tests
   * wanting a clean slate before/after a run.
   */
  reset(): void {
    if (this.retryTimer !== null) {
      clearTimeout(this.retryTimer);
      this.retryTimer = null;
    }
    this.teardownCurrentAttempt();
    this.generation++;
    this.attemptToken++;
    this.attemptCount = 0;
    this.reserved = false;
    this.setState('idle');
  }

  private setState(next: AdLoadState): void {
    if (this.state === next) return;
    console.log(`${this.config.label} state:`, this.state, '->', next);
    this.state = next;
    this.listeners.forEach((listener) => listener());
  }

  private isCurrentAttempt(generation: number, attempt: number, ad: T): boolean {
    return (
      generation === this.generation &&
      attempt === this.attemptToken &&
      this.currentAd === ad
    );
  }

  // Unsubscribes every listener for the current attempt individually — one
  // throwing unsubscribe must not prevent the rest from running or leave
  // them stranded in the array.
  private stopListening(): void {
    const unsubscribers = this.currentUnsubscribers;
    this.currentUnsubscribers = [];
    unsubscribers.forEach((unsub) => {
      try {
        unsub();
      } catch (error) {
        console.warn(`${this.config.label} unsubscribe threw`, error);
      }
    });
  }

  private teardownCurrentAttempt(): void {
    if (this.currentLoadTimer !== null) {
      clearTimeout(this.currentLoadTimer);
      this.currentLoadTimer = null;
    }
    this.stopListening();
    this.currentAd = null;
  }

  private beginAttempt(): void {
    const myGeneration = this.generation;
    this.attemptToken++;
    const myAttempt = this.attemptToken;
    this.attemptCount++;
    console.log(
      `${this.config.label} load start; attempt:`,
      this.attemptCount,
      'of',
      MAX_ATTEMPTS,
    );
    this.setState('loading');

    this.config
      .createAd()
      .then((createdAd) => {
        // Superseded while awaiting createAd (paused/reset/new preload).
        if (myGeneration !== this.generation || myAttempt !== this.attemptToken) return;

        this.currentAd = createdAd;

        const unsubLoaded = createdAd.addAdEventListener(this.config.loadedEventType, () => {
          if (!this.isCurrentAttempt(myGeneration, myAttempt, createdAd)) return;
          if (this.currentLoadTimer !== null) {
            clearTimeout(this.currentLoadTimer);
            this.currentLoadTimer = null;
          }
          this.stopListening();
          console.log(`${this.config.label} load success; attempt:`, this.attemptCount);
          this.cooldownRecoveryUsed = false;
          this.setState('loaded');
        });
        const unsubError = createdAd.addAdEventListener(AdEventType.ERROR, (error) => {
          if (!this.isCurrentAttempt(myGeneration, myAttempt, createdAd)) return;
          const details = adErrorDetails(error);
          console.warn(
            `${this.config.label} load failed; attempt:`, this.attemptCount,
            'code:', details.code,
            'message:', details.message,
          );
          this.failAttempt(myGeneration, myAttempt);
        });
        this.currentUnsubscribers = [unsubLoaded, unsubError];

        this.currentLoadTimer = setTimeout(() => {
          if (!this.isCurrentAttempt(myGeneration, myAttempt, createdAd)) return;
          console.warn(`${this.config.label} load timed out`);
          this.failAttempt(myGeneration, myAttempt);
        }, LOAD_TIMEOUT_MS);

        try {
          createdAd.load();
        } catch (error) {
          console.warn(`${this.config.label} load() threw`, error);
          if (this.isCurrentAttempt(myGeneration, myAttempt, createdAd)) {
            this.failAttempt(myGeneration, myAttempt);
          }
        }
      })
      .catch((error) => {
        console.warn(`${this.config.label} createForAdRequest threw`, error);
        if (myGeneration === this.generation && myAttempt === this.attemptToken) {
          this.scheduleRetryOrFail(myGeneration, myAttempt);
        }
      });
  }

  // Common cleanup for a failed attempt whose ad was actually created
  // (ERROR event, load timeout, or load() throwing synchronously) — tears
  // down that attempt's listeners/timer/ad reference, then hands off to the
  // shared retry/fail decision.
  private failAttempt(myGeneration: number, myAttempt: number): void {
    this.teardownCurrentAttempt();
    this.scheduleRetryOrFail(myGeneration, myAttempt);
  }

  private scheduleRetryOrFail(myGeneration: number, myAttempt: number): void {
    if (this.attemptCount < MAX_ATTEMPTS) {
      const delay = RETRY_DELAYS_MS[this.attemptCount - 1];
      console.log(
        `${this.config.label} retry scheduled; attempt:`,
        this.attemptCount + 1,
        'in ms:',
        delay,
      );
      this.retryTimer = setTimeout(() => {
        this.retryTimer = null;
        if (myGeneration !== this.generation || myAttempt !== this.attemptToken) return;
        this.beginAttempt();
      }, delay);
    } else {
      // `failed` is intentionally observable as a transition marker before
      // entering the timed recovery state.
      this.setState('failed');
      const cooldownMs = this.cooldownRecoveryUsed
        ? FINAL_COOLDOWN_MS
        : FAILURE_COOLDOWN_MS;
      console.warn(`${this.config.label} entering cooldown; ms:`, cooldownMs);
      this.setState('cooldown');
      this.retryTimer = setTimeout(() => {
        this.retryTimer = null;
        if (myGeneration !== this.generation || myAttempt !== this.attemptToken) return;
        if (!this.cooldownRecoveryUsed) {
          this.cooldownRecoveryUsed = true;
          console.log(`${this.config.label} cooldown complete; starting one recovery cycle`);
          this.startCycle();
          return;
        }
        console.log(`${this.config.label} final cooldown complete; retry is available`);
        this.setState('idle');
      }, cooldownMs);
    }
  }
}
