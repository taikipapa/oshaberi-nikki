import AsyncStorage from '@react-native-async-storage/async-storage';
import { isCharacterReleaseAvailable } from '../config/featureFlags';

export type InputMethod = 'voice' | 'manual';

export interface AppSettings {
  scoreInputMethod: InputMethod;
  contentInputMethod: InputMethod;
  selectedCharacterId: string;
  unlockedCharacterIds: string[];
}

const SETTINGS_KEY = 'app_settings';

// Characters that are always unlocked regardless of stored state.
const DEFAULT_UNLOCKED_IDS = ['leon', 'miria', 'himari', 'chiyobaa'];

const DEFAULT_SETTINGS: AppSettings = {
  scoreInputMethod: 'voice',
  contentInputMethod: 'voice',
  selectedCharacterId: 'leon',
  unlockedCharacterIds: [...DEFAULT_UNLOCKED_IDS],
};

export async function getAppSettings(): Promise<AppSettings> {
  try {
    const raw = await AsyncStorage.getItem(SETTINGS_KEY);
    if (!raw) return { ...DEFAULT_SETTINGS, unlockedCharacterIds: [...DEFAULT_UNLOCKED_IDS] };
    const parsed = JSON.parse(raw) as Partial<AppSettings>;

    // Merge stored unlocked IDs with defaults so the 4 base characters
    // are always available even if storage is from an older version.
    const stored = parsed.unlockedCharacterIds;
    const extra = Array.isArray(stored) ? stored : [];
    const unlockedCharacterIds = [...new Set([...DEFAULT_UNLOCKED_IDS, ...extra])];

    // selectedCharacterId must be in the unlocked list AND available in this
    // release build; otherwise fall back to leon (always unlocked and always
    // release-available). This never persists the fallback — it's recomputed
    // on every read, so a future RELEASE_MODE flip that widens availability
    // naturally lets a previously-saved selection resurface again.
    const storedId = parsed.selectedCharacterId;
    const selectedCharacterId =
      storedId &&
      unlockedCharacterIds.includes(storedId) &&
      isCharacterReleaseAvailable(storedId)
        ? storedId
        : 'leon';

    return { ...DEFAULT_SETTINGS, ...parsed, selectedCharacterId, unlockedCharacterIds };
  } catch {
    return { ...DEFAULT_SETTINGS, unlockedCharacterIds: [...DEFAULT_UNLOCKED_IDS] };
  }
}

export async function saveAppSettings(settings: AppSettings): Promise<void> {
  await AsyncStorage.setItem(SETTINGS_KEY, JSON.stringify(settings));
}

export type AppSettingsUpdater =
  | Partial<AppSettings>
  | ((current: AppSettings) => Partial<AppSettings>);

// Serializes every read-modify-write through a single module-level queue so
// concurrent updates (e.g. a delayed rewarded-ad save racing a character
// selection save) always read the result of whichever update was queued
// just before them, instead of a stale snapshot that would clobber it.
// A rejected update does not stall the queue — later updates still run.
let writeQueue: Promise<void> = Promise.resolve();

export function updateAppSettings(
  updater: AppSettingsUpdater,
): Promise<AppSettings> {
  const result = writeQueue.then(async () => {
    const current = await getAppSettings();
    const partial = typeof updater === 'function' ? updater(current) : updater;
    const updated = { ...current, ...partial };
    await saveAppSettings(updated);
    return updated;
  });
  writeQueue = result.then(
    () => undefined,
    () => undefined,
  );
  return result;
}
