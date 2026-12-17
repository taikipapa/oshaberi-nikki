/// Portable UI preference only. Never grants a subscription or changes pixels.
enum UiThemeKind {
  mint('ミント（標準）', false),
  blue('ブルー', false),
  pink('ピンク', false),
  dark('ダーク', false, isDark: true),
  purple('パープル', true),
  orange('オレンジ', true),
  beige('ベージュ', true),
  monochrome('モノクロ', true),
  retroGreen('レトログリーン', true),
  lemon('レモン', true),
  coral('コーラル', true),
  sky('スカイ', true),
  matcha('抹茶', true),
  wineRed('ワインレッド', true),
  navy('ネイビー', true, isDark: true),
  chocolate('チョコレート', true, isDark: true),
  blackGold('ブラックゴールド', true, isDark: true),
  aqua('アクア', true),
  mochaPink('モカピンク', true),
  lime('ライム', true),
  midnightPurple('ミッドナイトパープル', true, isDark: true),
  khaki('カーキ', true, isDark: true),
  darkTeal('ダークティール', true, isDark: true),
  bordeaux('ボルドー', true, isDark: true),
  darkForest('ダークフォレスト', true, isDark: true),
  slate('スレート', true, isDark: true),
  darkTerracotta('ダークテラコッタ', true, isDark: true),
  dustyMauve('ダスティモーヴ', true, isDark: true),
  oliveBrown('オリーブブラウン', true, isDark: true);

  const UiThemeKind(this.label, this.premium, {this.isDark = false});
  final String label;
  final bool premium, isDark;
}

// Unsupported values remain in DiarySettings.fields and only affect display.
UiThemeKind? readUiTheme(dynamic value) {
  if (value is! Map ||
      (value['version'] is! int || value['version'] != 1) ||
      value['kind'] is! String) {
    return null;
  }
  for (final kind in UiThemeKind.values) {
    if (kind.name == value['kind']) return kind;
  }
  return null;
}

bool supportedUiTheme(dynamic value) =>
    value == null ||
    (value is Map &&
        value['version'] is int &&
        value['version'] == 1 &&
        (value['kind'] == 'classic' || readUiTheme(value) != null));

Map<String, dynamic> uiThemeUpdate(dynamic previous, UiThemeKind? kind) => {
  if (previous is Map) ...Map<String, dynamic>.from(previous),
  'version': 1,
  'kind': kind?.name ?? 'classic',
};
