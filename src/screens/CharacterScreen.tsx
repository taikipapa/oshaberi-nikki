import React, { useCallback, useEffect, useRef, useState, useSyncExternalStore } from 'react';
import {
  Alert,
  View,
  Text,
  TouchableOpacity,
  StyleSheet,
  ActivityIndicator,
  AppState,
} from 'react-native';
import { useFocusEffect } from '@react-navigation/native';

import ScreenLayout from '../components/ScreenLayout';
import CharacterAvatar from '../components/CharacterAvatar';
import { CHARACTERS } from '../constants/characters';
import { Character } from '../types';
import { getAppSettings, updateAppSettings } from '../storage/settingsStorage';
import {
  getRewardedAdState,
  subscribeRewardedAdState,
  preloadRewardedAd,
  ensureRewardedAdPreloadedIfNeeded,
  retryRewardedAdPreloadIfNeeded,
  isRewardedAdShowInProgress,
  showLoadedRewardedAd,
} from '../services/rewardedAds';
import {
  ADS_ENABLED,
  REWARDED_CHARACTER_UNLOCK_ENABLED,
  isCharacterReleaseAvailable,
} from '../config/featureFlags';

// Bust avatar dimensions at size=88 — must match CharacterAvatar's bust calculation.
const AVATAR_WIDTH = 88;
const AVATAR_HEIGHT = Math.round(88 * 1.3); // 114

export default function CharacterScreen() {
  const [selectedId, setSelectedId] = useState('leon');
  const [unlockedIds, setUnlockedIds] = useState<string[]>(['leon', 'miria', 'himari', 'chiyobaa']);
  // id of the character whose unlock flow is currently busy — covers both
  // the ad-showing phase and the subsequent save phase, so the card stays
  // disabled through the whole thing with a single flag.
  const [showingCharacterId, setShowingCharacterId] = useState<string | null>(null);
  // Prevents useFocusEffect async read from overwriting state while a write is in flight.
  const savingRef = useRef(false);
  // Gates only the very first paint — later refocuses refresh selection/unlocks
  // silently instead of hiding the whole grid again.
  const [loading, setLoading] = useState(true);

  const rewardedState = useSyncExternalStore(subscribeRewardedAdState, getRewardedAdState);

  const mountedRef = useRef(true);
  // Mirrors `unlockedIds` so runShowFlow always persists against the latest
  // known-unlocked set, not whatever was captured in its closure when the
  // ad started showing.
  const unlockedIdsRef = useRef(unlockedIds);
  // Synchronous reentry guard for runShowFlow — checked (and set) before any
  // await, so a double-tap can't enter it twice before React re-renders
  // with the busy state reflected in showingCharacterId.
  const showingRef = useRef(false);
  const rewardPersistenceRef = useRef(new Set<string>());

  useEffect(() => {
    mountedRef.current = true;
    return () => {
      mountedRef.current = false;
    };
  }, []);

  useFocusEffect(
    useCallback(() => {
      let active = true;
      getAppSettings().then((s) => {
        if (!active) return;
        if (!savingRef.current) {
          setSelectedId(s.selectedCharacterId);
          setUnlockedIds(s.unlockedCharacterIds);
        }
        setLoading(false);
      });
      return () => { active = false; };
    }, []),
  );

  useEffect(() => {
    if (!ADS_ENABLED || !REWARDED_CHARACTER_UNLOCK_ENABLED) return;
    const subscription = AppState.addEventListener('change', (state) => {
      if (state === 'active') {
        console.log('[RewardedAd] AppState active; checking preload');
        void retryRewardedAdPreloadIfNeeded('app-active');
      }
    });
    return () => subscription.remove();
  }, []);

  useEffect(() => {
    unlockedIdsRef.current = unlockedIds;
  }, [unlockedIds]);

  // Safety-net preload: the primary attempt happens at app startup (see
  // App.tsx), so this normally no-ops (already loading/loaded, or nothing
  // left to unlock). It only does real work if that startup attempt hasn't
  // finished, failed, or never got a chance to run.
  useFocusEffect(
    useCallback(() => {
      if (!ADS_ENABLED || !REWARDED_CHARACTER_UNLOCK_ENABLED) return;
      void ensureRewardedAdPreloadedIfNeeded();
    }, []),
  );

  async function handleSelect(id: string) {
    if (!isCharacterReleaseAvailable(id)) return;
    if (id === selectedId || savingRef.current) return;
    savingRef.current = true;
    setSelectedId(id);
    try {
      await updateAppSettings({ selectedCharacterId: id });
    } catch {
      const s = await getAppSettings();
      setSelectedId(s.selectedCharacterId);
    } finally {
      savingRef.current = false;
    }
  }

  async function persistEarnedReward(characterId: string): Promise<void> {
    if (rewardPersistenceRef.current.has(characterId)) return;
    rewardPersistenceRef.current.add(characterId);
    try {
      // The "already unlocked" check and the merge both happen inside the
      // updater, atomically within settingsStorage's serialized write queue
      // — so a concurrent selectedCharacterId save (or another reward from a
      // second attempt) can never be read-then-overwritten by this save, and
      // this save can never duplicate an id another queued update just added.
      let alreadyUnlocked = false;
      const updated = await updateAppSettings((current) => {
        if (current.unlockedCharacterIds.includes(characterId)) {
          alreadyUnlocked = true;
          return {};
        }
        return { unlockedCharacterIds: [...current.unlockedCharacterIds, characterId] };
      });
      if (alreadyUnlocked) return;
      if (!mountedRef.current) return;

      unlockedIdsRef.current = updated.unlockedCharacterIds;
      setUnlockedIds(updated.unlockedCharacterIds);
      const ch = CHARACTERS.find((c) => c.id === characterId);
      Alert.alert(
        `${ch?.name ?? characterId}が解放されました！`,
        'これから話し相手に選べます。',
        [
          { text: 'あとで選ぶ', style: 'cancel' },
          { text: 'このキャラにする', onPress: () => handleSelect(characterId) },
        ],
      );
    } catch (error) {
      console.warn('[RewardedAd] failed to persist earned reward:', error);
      if (mountedRef.current) {
        Alert.alert(
          '保存できませんでした',
          '広告の視聴は完了しましたが、キャラクター情報を保存できませんでした。もう一度お試しください。',
        );
      }
    } finally {
      rewardPersistenceRef.current.delete(characterId);
    }
  }

  // Shows the already-loaded ad and, only on a confirmed EARNED_REWARD,
  // unlocks the character. The whole flow — show, then (if earned) the
  // persistence step — is covered by a single busy flag, and always ends
  // by re-checking whether another rewarded ad is worth preloading next.
  async function runShowFlow(characterId: string) {
    if (showingRef.current) return; // defense in depth — service layer is the real gate
    showingRef.current = true;
    setShowingCharacterId(characterId);

    try {
      const earned = await showLoadedRewardedAd(
        () => persistEarnedReward(characterId),
      );
      if (!earned) return;
      await persistEarnedReward(characterId);
    } finally {
      showingRef.current = false;
      if (mountedRef.current) setShowingCharacterId(null);
      // Re-evaluate on every exit path — not earned, already unlocked,
      // unlock succeeded, or the save failed and the character stayed
      // locked: in every case, if any reward_ad character is still locked,
      // get the next ad ready in the background.
      void ensureRewardedAdPreloadedIfNeeded();
    }
  }

  async function handleUnlockPress(ch: Character) {
    if (!ADS_ENABLED || !REWARDED_CHARACTER_UNLOCK_ENABLED) return;
    if (savingRef.current || showingCharacterId !== null || showingRef.current) return;

    if (isRewardedAdShowInProgress()) {
      Alert.alert('広告を処理しています', '現在の広告処理が終わるまで少しお待ちください。');
      return;
    }

    if (rewardedState === 'loaded') {
      void runShowFlow(ch.id);
      return;
    }

    if (rewardedState === 'loading') {
      Alert.alert(
        '広告を準備しています',
        '広告を準備中です。少し待ってからもう一度お試しください。',
        [{ text: '閉じる' }],
      );
      return;
    }

    if (rewardedState === 'failed' || rewardedState === 'cooldown') {
      Alert.alert(
        '広告を読み込めませんでした',
        '通信状況を確認して、もう一度お試しください。',
        [
          { text: '閉じる', style: 'cancel' },
          { text: '再試行', onPress: () => preloadRewardedAd() },
        ],
      );
      return;
    }

    // idle: nothing preloaded yet (e.g. the startup preload hasn't caught up) —
    // kick one off and let the user know, without waiting for it here.
    preloadRewardedAd();
    Alert.alert(
      '広告を準備しています',
      '広告を準備中です。少し待ってからもう一度お試しください。',
      [{ text: '閉じる' }],
    );
  }

  const sortedCharacters = [...CHARACTERS].sort((a, b) => a.sortOrder - b.sortOrder);

  if (loading) {
    return (
      <ScreenLayout>
        <View style={styles.center}>
          <ActivityIndicator size="large" color="#F5A623" />
        </View>
      </ScreenLayout>
    );
  }

  return (
    <ScreenLayout scrollable>
      <View style={styles.header}>
        <Text style={styles.title}>キャラクター</Text>
        <Text style={styles.subtitle}>話し相手を選んでください</Text>
      </View>

      <View style={styles.grid}>
        {sortedCharacters.map((ch) => {
          const isReleaseAvailable = isCharacterReleaseAvailable(ch.id);
          const isUnlocked = unlockedIds.includes(ch.id);
          const isActive = isUnlocked && ch.id === selectedId;

          if (!isReleaseAvailable) {
            // This release ships with only a subset of characters available;
            // storage-level unlock state (isUnlocked) is intentionally not
            // consulted here so it stays intact for when RELEASE_MODE is
            // flipped back — see src/config/featureFlags.ts. No onPress at
            // all (plain View, not TouchableOpacity) so a tap truly does
            // nothing, and no ad-suggesting text is shown.
            return (
              <View
                key={ch.id}
                style={[styles.card, styles.cardLocked]}
                accessible
                accessibilityRole="text"
                accessibilityState={{ disabled: true }}
                accessibilityLabel={`${ch.name}、今後追加予定、現在は利用できません`}
              >
                <View style={styles.lockedAvatarWrap}>
                  <CharacterAvatar characterId={ch.id} size={AVATAR_WIDTH} bust />
                  <View style={styles.lockedOverlay}>
                    <Text style={styles.lockEmoji}>🔒</Text>
                  </View>
                </View>

                <Text style={[styles.charName, styles.charNameLocked]}>{ch.name}</Text>
                <Text style={[styles.charDesc, styles.charDescLocked]}>{ch.description}</Text>

                <View style={[styles.badge, styles.badgeLocked]}>
                  <Text style={[styles.badgeText, styles.badgeTextLocked]}>今後追加予定</Text>
                </View>
              </View>
            );
          }

          if (!isUnlocked) {
            const isThisBusy = showingCharacterId === ch.id;
            const anyBusy = showingCharacterId !== null;
            return (
              <TouchableOpacity
                key={ch.id}
                style={[styles.card, styles.cardLocked]}
                onPress={() => handleUnlockPress(ch)}
                disabled={anyBusy}
                activeOpacity={0.85}
              >
                <View style={styles.lockedAvatarWrap}>
                  <CharacterAvatar characterId={ch.id} size={AVATAR_WIDTH} bust />
                  <View style={styles.lockedOverlay}>
                    <Text style={styles.lockEmoji}>🔒</Text>
                  </View>
                </View>

                <Text style={[styles.charName, styles.charNameLocked]}>{ch.name}</Text>
                <Text style={[styles.charDesc, styles.charDescLocked]}>{ch.description}</Text>

                <Text style={styles.lockedLabel}>ロック中</Text>
                <Text style={styles.lockedHint}>広告を見ると解放できます</Text>
                <View style={[styles.badge, styles.badgeLocked]}>
                  <Text style={[styles.badgeText, styles.badgeTextLocked]}>
                    {isThisBusy ? '広告を準備中…' : '広告を見て解放'}
                  </Text>
                </View>
              </TouchableOpacity>
            );
          }

          return (
            <TouchableOpacity
              key={ch.id}
              style={[styles.card, isActive && styles.cardActive]}
              onPress={() => handleSelect(ch.id)}
              disabled={isActive}
              activeOpacity={0.85}
            >
              <CharacterAvatar characterId={ch.id} size={AVATAR_WIDTH} bust />
              <Text style={styles.charName}>{ch.name}</Text>
              <Text style={styles.charDesc}>{ch.description}</Text>

              {/* Badge: identical container dimensions in both states — only colors change. */}
              <View style={[styles.badge, isActive ? styles.badgeActive : styles.badgeInactive]}>
                <Text style={[styles.badgeText, isActive && styles.badgeTextActive]}>
                  {isActive ? '使用中' : '選ぶ'}
                </Text>
              </View>
            </TouchableOpacity>
          );
        })}
      </View>
    </ScreenLayout>
  );
}

const styles = StyleSheet.create({
  center: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
  },
  header: {
    paddingHorizontal: 24,
    paddingTop: 20,
    paddingBottom: 16,
    gap: 4,
  },
  title: {
    fontSize: 20,
    fontWeight: 'bold',
    color: '#5C4A2A',
    textAlign: 'center',
  },
  subtitle: {
    fontSize: 13,
    color: '#AAA',
    textAlign: 'center',
  },
  grid: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    paddingHorizontal: 12,
    paddingBottom: 24,
    gap: 12,
    justifyContent: 'center',
  },
  card: {
    width: 155,
    backgroundColor: '#FFFFFF',
    borderRadius: 18,
    padding: 16,
    alignItems: 'center',
    gap: 8,
    borderWidth: 2,
    borderColor: '#F0EDE8',
    shadowColor: '#000',
    shadowOpacity: 0.04,
    shadowRadius: 6,
    shadowOffset: { width: 0, height: 2 },
    elevation: 2,
  },
  cardActive: {
    borderColor: '#F5A623',
    backgroundColor: '#FFFAF5',
  },
  cardLocked: {
    borderColor: '#E0DDD8',
    backgroundColor: '#F8F7F5',
  },
  // Avatar overlay for locked cards.
  lockedAvatarWrap: {
    width: AVATAR_WIDTH,
    height: AVATAR_HEIGHT,
  },
  lockedOverlay: {
    position: 'absolute',
    top: 0,
    left: 0,
    width: AVATAR_WIDTH,
    height: AVATAR_HEIGHT,
    backgroundColor: 'rgba(0, 0, 0, 0.45)',
    borderRadius: 8,
    alignItems: 'center',
    justifyContent: 'center',
  },
  lockEmoji: {
    fontSize: 28,
  },
  charName: {
    fontSize: 16,
    fontWeight: 'bold',
    color: '#333',
  },
  charNameLocked: {
    color: '#BBB',
  },
  charDesc: {
    fontSize: 12,
    color: '#AAA',
    textAlign: 'center',
    lineHeight: 18,
  },
  charDescLocked: {
    color: '#CCC',
  },
  lockedLabel: {
    fontSize: 11,
    color: '#BBB',
    fontWeight: '600',
  },
  lockedHint: {
    fontSize: 10,
    color: '#CCC',
    textAlign: 'center',
  },
  // Shared badge container — layout dimensions stay identical across states.
  badge: {
    borderWidth: 1.5,
    borderRadius: 12,
    paddingHorizontal: 20,
    paddingVertical: 6,
    marginTop: 4,
    minWidth: 80,
    alignItems: 'center',
    justifyContent: 'center',
  },
  badgeActive: {
    backgroundColor: '#F5A623',
    borderColor: '#F5A623',
  },
  badgeInactive: {
    backgroundColor: 'transparent',
    borderColor: '#F5A623',
  },
  badgeLocked: {
    backgroundColor: '#999',
    borderColor: '#999',
    paddingHorizontal: 10,
    minWidth: 0,
  },
  badgeText: {
    fontSize: 13,
    fontWeight: '600',
    color: '#F5A623',
  },
  badgeTextActive: {
    color: '#FFFFFF',
  },
  badgeTextLocked: {
    color: '#FFFFFF',
    fontSize: 11,
  },
});
