import React, { useEffect, useRef, useState, useSyncExternalStore } from 'react';
import { AppState, View, StyleSheet } from 'react-native';
import { BannerAd, BannerAdSize } from 'react-native-google-mobile-ads';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { BANNER_AD_UNIT_ID } from '../constants/adUnits';
import { requestPersonalizedAdsPermission } from '../services/trackingPermission';
import {
  getMobileAdsInitializationState,
  initializeMobileAds,
  subscribeMobileAdsInitialization,
} from '../services/mobileAdsInitialization';

interface Props {
  withBottomInset?: boolean;
}

const RETRY_DELAYS_MS = [5000, 15000, 30000];
// After the short retry burst, keep a slow foreground recovery path for
// network restoration without introducing a rapid infinite loop.
const LONG_RECOVERY_DELAY_MS = 2 * 60 * 1000;

export default function AdBanner({ withBottomInset = false }: Props) {
  const insets = useSafeAreaInsets();
  const [personalized, setPersonalized] = useState<boolean | null>(null);
  const [renderKey, setRenderKey] = useState(0);
  const [failed, setFailed] = useState(false);
  const retryIndexRef = useRef(0);
  // True once the single long-recovery attempt (after the short 5/15/30s
  // burst) has been scheduled. While true, a further failure stops automatic
  // timer retries entirely instead of restarting the short burst — only an
  // AppState resume (or a fresh mount) resets it.
  const longRecoveryUsedRef = useRef(false);
  const retryTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const mountedRef = useRef(true);
  const adsInitState = useSyncExternalStore(
    subscribeMobileAdsInitialization,
    getMobileAdsInitializationState,
  );

  const clearRetryTimer = () => {
    if (retryTimerRef.current !== null) {
      clearTimeout(retryTimerRef.current);
      retryTimerRef.current = null;
    }
  };

  const retry = (reason: string) => {
    if (!mountedRef.current) return;
    clearRetryTimer();
    setFailed(false);
    setRenderKey((value) => value + 1);
    console.log('[BannerAd] retry; reason:', reason);
  };

  useEffect(() => {
    mountedRef.current = true;
    requestPersonalizedAdsPermission().then((allowed) => {
      if (mountedRef.current) setPersonalized(allowed);
    });
    if (adsInitState !== 'initialized') {
      void initializeMobileAds('banner-mount');
    }
    return () => {
      mountedRef.current = false;
      clearRetryTimer();
    };
    // ATT is session-cached and Ads initialization is shared/idempotent.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    const subscription = AppState.addEventListener('change', (state) => {
      if (state !== 'active') return;
      if (getMobileAdsInitializationState() !== 'initialized') {
        console.log('[BannerAd] AppState active; retrying Ads SDK initialization');
        void initializeMobileAds('banner-app-active');
      } else if (failed) {
        retryIndexRef.current = 0;
        longRecoveryUsedRef.current = false;
        retry('app-active');
      }
    });
    return () => subscription.remove();
  }, [failed]);

  const handleFailed = (error: { code?: string; message?: string }) => {
    console.warn('[BannerAd] load failed; code:', error.code ?? 'unknown', 'message:', error.message ?? String(error));
    setFailed(true);
    clearRetryTimer();
    const index = retryIndexRef.current;
    if (index < RETRY_DELAYS_MS.length) {
      const delay = RETRY_DELAYS_MS[index];
      retryIndexRef.current++;
      console.log('[BannerAd] retry scheduled in ms:', delay);
      retryTimerRef.current = setTimeout(() => retry('backoff'), delay);
      return;
    }
    if (!longRecoveryUsedRef.current) {
      longRecoveryUsedRef.current = true;
      console.warn('[BannerAd] short retries exhausted; long recovery scheduled once in ms:', LONG_RECOVERY_DELAY_MS);
      retryTimerRef.current = setTimeout(() => {
        retry('long-cooldown');
      }, LONG_RECOVERY_DELAY_MS);
      return;
    }
    console.warn('[BannerAd] long recovery also failed; automatic timer retries stopped; waiting for AppState resume');
  };

  if (personalized === null || adsInitState !== 'initialized') return null;

  return (
    <View style={[styles.container, withBottomInset && { paddingBottom: insets.bottom }]}>
      <BannerAd
        key={renderKey}
        unitId={BANNER_AD_UNIT_ID}
        size={BannerAdSize.BANNER}
        requestOptions={{ requestNonPersonalizedAdsOnly: !personalized }}
        onAdLoaded={() => {
          console.log('[BannerAd] load success');
          retryIndexRef.current = 0;
          longRecoveryUsedRef.current = false;
          setFailed(false);
          clearRetryTimer();
        }}
        onAdFailedToLoad={handleFailed}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  container: {
    alignItems: 'center',
    backgroundColor: '#FFFAF5',
  },
});
