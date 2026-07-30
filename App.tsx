import React, { useEffect, useRef, useState, Suspense } from 'react';
import { Animated, StyleSheet, View } from 'react-native';
import { NavigationContainer } from '@react-navigation/native';
import { SafeAreaProvider } from 'react-native-safe-area-context';
import { StatusBar } from 'expo-status-bar';

import { ADS_ENABLED } from './src/config/featureFlags';
import {
  getTrackingPermissionResult,
  waitForTrackingUiGate,
} from './src/services/trackingPermission';
import {
  initializeMobileAds,
  waitForMobileAdsInitialization,
} from './src/services/mobileAdsInitialization';
import { getAppSettings } from './src/storage/settingsStorage';

// React.lazy: the import() factory only runs when <RootNavigator> is first
// rendered, which happens once the finite UI wait elapses (isReady=true) —
// this may be before or after ATT genuinely settles, so the UI is never
// stuck on a permanently-pending native ATT Promise. AdBanner itself (the
// only static importer of react-native-google-mobile-ads reachable from
// here) is separately lazy-loaded inside src/navigation and gated on real
// ATT settlement — see AdBannerSlot in src/navigation/index.tsx.
const RootNavigator = React.lazy(() => import('./src/navigation'));

class NavigatorErrorBoundary extends React.Component<
  { children: React.ReactNode },
  { hasError: boolean }
> {
  constructor(props: { children: React.ReactNode }) {
    super(props);
    this.state = { hasError: false };
  }
  static getDerivedStateFromError() {
    return { hasError: true };
  }
  componentDidCatch(error: Error) {
    console.error('[App] RootNavigator failed to load:', error);
  }
  render() {
    if (this.state.hasError) {
      // Fallback: plain background so the app is never stuck on a blank screen.
      return <View style={{ flex: 1, backgroundColor: '#FFFAF5' }} />;
    }
    return this.props.children;
  }
}

export default function App() {
  const [isReady, setIsReady] = useState(false);
  const contentOpacity = useRef(new Animated.Value(0)).current;

  useEffect(() => {
    let mounted = true;

    async function initializeAdsAndPreload() {
      const initialization = initializeMobileAds('app-startup');
      void waitForMobileAdsInitialization().then((readyWithinWait) => {
        if (!readyWithinWait) {
          console.log('[App] Ads initialization continues beyond the UI observation window');
        }
      });
      const initialized = await initialization;
      if (!initialized) {
        console.warn('[App] Ads SDK unavailable at startup; later ad requests can retry');
        return;
      }

      try {
        const [rewardedAdsModule, interstitialAdsModule] = await Promise.all([
          import('./src/services/rewardedAds'),
          import('./src/services/interstitialAds'),
        ]);
        void rewardedAdsModule.ensureRewardedAdPreloadedIfNeeded();
        void interstitialAdsModule.ensureDailyInterstitialPreloadedIfNeeded();
      } catch (error) {
        console.warn('[App] ad service preload failed', error);
      }
    }

    async function prepare() {
      // This release build ships with ads fully paused: ATT is never
      // prompted and the Ads SDK is never initialized. Show RootNavigator
      // immediately with no ad-related wait. Flip ADS_ENABLED (via
      // RELEASE_MODE in src/config/featureFlags.ts) to restore the ATT +
      // ads startup sequence below.
      if (!ADS_ENABLED) {
        if (!mounted) return;
        setIsReady(true);
        console.log('[App] isReady=true (ads disabled for this release)');
        return;
      }

      // Starts (or joins) the sole ATT resolution. This Promise is never
      // raced against a timeout — it keeps running in the background for as
      // long as it takes, even if the UI stops waiting on it below.
      const trackingResolution = getTrackingPermissionResult();

      // UI-only, finite wait. Whether or not ATT has settled by the time
      // this elapses, RootNavigator is shown next — ad-free until ATT
      // genuinely settles (see the .then() below, which is unaffected by
      // this timeout).
      try {
        const settledWithinUiWait = await waitForTrackingUiGate();
        if (!settledWithinUiWait) {
          console.log('[App] ATT still pending after UI wait; showing RootNavigator without ads');
        }
      } catch (error) {
        console.warn('[App] ATT UI gate failed unexpectedly', error);
      }

      if (!mounted) return;
      setIsReady(true);
      console.log('[App] isReady=true');

      // Ads SDK only starts once ATT genuinely settles (granted, denied,
      // error, or unavailable) — this may resolve well after RootNavigator
      // is already visible, or even after this component would have
      // unmounted; initializeAdsAndPreload() itself touches no React state.
      trackingResolution
        .then(() => {
          void initializeAdsAndPreload();
        })
        .catch((error) => {
          console.warn('[App] ATT resolution failed unexpectedly; ads remain disabled', error);
        });
    }
    void getAppSettings().catch((error) => {
      console.warn('[App] settings cache warm failed', error);
    });
    void prepare();
    return () => {
      mounted = false;
    };
  }, []);

  useEffect(() => {
    if (!isReady) return;
    Animated.timing(contentOpacity, {
      toValue: 1,
      duration: 280,
      useNativeDriver: true,
    }).start();
  }, [isReady, contentOpacity]);

  return (
    <View style={styles.root}>
      <StatusBar style="dark" />
      {isReady && (
        <Animated.View style={{ flex: 1, opacity: contentOpacity }}>
          <SafeAreaProvider>
            <NavigationContainer>
              <NavigatorErrorBoundary>
                <Suspense fallback={<View style={{ flex: 1, backgroundColor: '#FFFAF5' }} />}>
                  <RootNavigator />
                </Suspense>
              </NavigatorErrorBoundary>
            </NavigationContainer>
          </SafeAreaProvider>
        </Animated.View>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  root: {
    flex: 1,
    backgroundColor: '#FFFAF5',
  },
});
