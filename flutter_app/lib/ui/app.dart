import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../domain/models.dart';
import '../services/ads.dart';
import '../services/voice_input.dart';
import 'theme.dart';
import 'theme_settings.dart';
import '../domain/ui_theme.dart';

class DiaryApp extends StatefulWidget {
  const DiaryApp({
    super.key,
    required this.store,
    required this.catalog,
    required this.ads,
  });
  final DiaryStore store;
  final CharacterCatalog catalog;
  final AdsGateway ads;
  @override
  State<DiaryApp> createState() => _DiaryAppState();
}

class _DiaryAppState extends State<DiaryApp> {
  UiThemeKind? _theme;
  void _syncTheme() {
    if (!mounted) return;
    setState(
      () => _theme = DiaryTheme.effectiveKind(
        widget.store.state.settings.uiTheme,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'おしゃべり日記',
    debugShowCheckedModeBanner: false,
    theme: DiaryTheme.forKind(_theme),
    locale: const Locale('ja'),
    supportedLocales: const [Locale('ja')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: DiaryShell(
      store: widget.store,
      catalog: widget.catalog,
      ads: widget.ads,
      onSettingsChanged: _syncTheme,
    ),
  );
}

class DiaryShell extends StatefulWidget {
  const DiaryShell({
    super.key,
    required this.store,
    required this.catalog,
    required this.ads,
    this.onSettingsChanged,
  });
  final DiaryStore store;
  final CharacterCatalog catalog;
  final AdsGateway ads;
  final VoidCallback? onSettingsChanged;
  @override
  State<DiaryShell> createState() => _DiaryShellState();
}

class _DiaryShellState extends State<DiaryShell> with WidgetsBindingObserver {
  final Map<String, String> _greetings = {};
  int _tab = 0;
  bool _loaded = false;
  bool _opening = false;
  bool _editing = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _open();
  }

  Future<void> _open() async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      await widget.store.open();
      if (mounted) {
        widget.onSettingsChanged?.call();
        setState(() => _loaded = true);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = '日記データを確認できませんでした。\n元のデータは変更していません。\nもう一度お試しください。',
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  Future<void> _edit(
    String date, {
    DiaryEntry? entry,
    Map<String, dynamic>? draft,
  }) async {
    if (_editing) return;
    _editing = true;
    final resumedDraft = draft ?? widget.store.state.drafts[date];
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DiaryEditor(
          store: widget.store,
          catalog: widget.catalog,
          ads: widget.ads,
          date: date,
          entry: entry,
          restored: resumedDraft,
          onReturnHome: () {
            if (mounted) {
              setState(() => _tab = 0);
            }
          },
        ),
      ),
    );
    _editing = false;
    if (mounted) setState(() {});
  }

  Future<void> _detail(String date) async {
    final entry = widget.store.state.entries[date];
    if (DateTime.parse(date).isAfter(DateTime.now())) return;
    if (entry == null) {
      await _edit(date);
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DiaryDetail(
          store: widget.store,
          catalog: widget.catalog,
          entry: entry,
          onEdit: () => _edit(date, entry: widget.store.state.entries[date]),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return Scaffold(
        appBar: AppBar(title: const Text('おしゃべり日記')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _error == null
                ? const CircularProgressIndicator()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: _opening ? null : _open,
                        child: const Text('もう一度確認する'),
                      ),
                    ],
                  ),
          ),
        ),
      );
    }
    final state = widget.store.state;
    final pages = [
      _home(),
      DiaryCalendar(entries: state.entries, onDate: _detail),
      CharacterPicker(
        store: widget.store,
        catalog: widget.catalog,
        ads: widget.ads,
        onChange: () => setState(() {}),
      ),
      DiarySettingsPage(
        store: widget.store,
        onChange: () {
          widget.onSettingsChanged?.call();
          setState(() {});
        },
      ),
    ];
    final titleStyle = Theme.of(context).textTheme.titleLarge;
    final homeToolbarHeight =
        (MediaQuery.textScalerOf(context).scale(titleStyle?.fontSize ?? 22) *
                (titleStyle?.height ?? 1.3))
            .clamp(40.0, double.infinity)
            .toDouble();
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: _tab == 0 ? homeToolbarHeight : null,
        title: Text(
          ['おしゃべり日記', 'カレンダー', 'キャラクター', '設定'][_tab],
          key: _tab == 0 ? const ValueKey('home-title') : null,
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: IndexedStack(index: _tab, children: pages),
      ),
      bottomNavigationBar: DiaryFooter(
        banner: widget.ads is DiaryAds
            ? DiaryAdBanner(ads: widget.ads as DiaryAds)
            : null,
        navigation: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (index) => setState(() => _tab = index),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline_rounded),
              label: 'ホーム',
            ),
            NavigationDestination(
              icon: Icon(Icons.calendar_month_rounded),
              label: 'カレンダー',
            ),
            NavigationDestination(
              icon: Icon(Icons.face_rounded),
              label: 'キャラクター',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              label: '設定',
            ),
          ],
        ),
      ),
    );
  }

  Widget _home() {
    final now = DateTime.now();
    final state = widget.store.state;
    final id = state.settings.selected;
    final date = targetDate(now);
    final exists = state.entries.containsKey(date);
    final kind = exists
        ? 'alreadyWrittenComments'
        : now.hour >= 5 && now.hour <= 10
        ? 'morningGreetings'
        : now.hour >= 11 && now.hour <= 16
        ? 'afternoonComments'
        : 'nightGreetings';
    final drafts = state.drafts.values.toList()
      ..sort(
        (a, b) =>
            (b['targetDate'] as String).compareTo(a['targetDate'] as String),
      );
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxHeight < 500 ||
            MediaQuery.textScalerOf(context).scale(17) > 22;
        final gap = compact ? 5.0 : 10.0;
        final buttonGap = compact ? 8.0 : 12.0;
        final calendar = OutlinedButton(
          key: const ValueKey('home-calendar'),
          onPressed: () => setState(() => _tab = 1),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          ),
          child: const Text('カレンダーを見る', textAlign: TextAlign.center),
        );
        return Padding(
          key: const ValueKey('diary-home'),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 16 : 24,
            vertical: compact ? 4 : 8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, portraitConstraints) => CharacterPortrait(
                    key: const ValueKey('home-portrait'),
                    catalog: widget.catalog,
                    id: id,
                    assetPath: widget.catalog.displayId(id) == 'miria'
                        ? 'assets/characters/miria-approved/miria_normal.png'
                        : null,
                    height: portraitConstraints.maxHeight,
                  ),
                ),
              ),
              SizedBox(height: gap),
              SpeechBubble(
                compact: compact,
                name: widget.catalog.name(id),
                text: _greetings.putIfAbsent(
                  '$id|$date|$kind',
                  () => widget.catalog.phrase(id, kind),
                ),
              ),
              SizedBox(height: gap),
              FilledButton(
                key: const ValueKey('home-write'),
                onPressed: exists ? () => _detail(date) : () => _edit(date),
                child: Text(exists ? '書いた日記を見る' : '日記を書く'),
              ),
              SizedBox(height: buttonGap),
              if (drafts.isEmpty)
                calendar
              else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: calendar),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextButton(
                        key: const ValueKey('home-drafts'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.all(8),
                        ),
                        onPressed: () => _resumeDraft(drafts),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '書きかけ${drafts.length}件',
                              style: const TextStyle(fontSize: 12),
                              textAlign: TextAlign.center,
                            ),
                            const Text('続きを書く', textAlign: TextAlign.center),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _resumeDraft(List<Map<String, dynamic>> drafts) async {
    final String? date;
    if (drafts.length == 1) {
      date = drafts.single['targetDate'] as String;
    } else {
      date = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('書きかけの日記'),
          children: [
            for (final draft in drafts)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, draft['targetDate']),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(draft['targetDate'] as String),
                ),
              ),
          ],
        ),
      );
    }
    if (date == null || !mounted) return;
    await _edit(
      date,
      entry: widget.store.state.entries[date],
      draft: widget.store.state.drafts[date],
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.ads.dispose();
    super.dispose();
  }
}

class CharacterPortrait extends StatelessWidget {
  const CharacterPortrait({
    super.key,
    required this.catalog,
    required this.id,
    this.expression = 'normal',
    this.assetPath,
    this.height = 170,
  });
  final CharacterCatalog catalog;
  final String id;
  final String expression;
  final String? assetPath;
  final double height;
  @override
  Widget build(BuildContext context) => Semantics(
    label: catalog.name(id),
    image: true,
    child: Image.asset(
      assetPath ?? 'assets/characters/${catalog.displayId(id)}_$expression.png',
      height: height,
      fit: BoxFit.contain,
      cacheHeight: (height * MediaQuery.devicePixelRatioOf(context)).round(),
      errorBuilder: (_, _, _) => SizedBox(
        height: height,
        child: const Icon(Icons.face_rounded, size: 72),
      ),
    ),
  );
}

class SpeechBubble extends StatelessWidget {
  const SpeechBubble({
    super.key,
    required this.name,
    required this.text,
    this.compact = false,
  });
  final String name;
  final String text;
  final bool compact;
  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(compact ? 10 : 20),
    decoration: BoxDecoration(
      color: DiaryTheme.colours(context).card,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: DiaryTheme.colours(context).border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: TextStyle(
            color: DiaryTheme.colours(context).muted,
            fontWeight: FontWeight.bold,
            height: compact ? 1.3 : null,
          ),
        ),
        SizedBox(height: compact ? 4 : 8),
        Text(
          text,
          style: TextStyle(
            fontSize: compact ? 14 : 17,
            height: compact ? 1.3 : 1.7,
          ),
        ),
      ],
    ),
  );
}

class DiaryCalendar extends StatefulWidget {
  const DiaryCalendar({super.key, required this.entries, required this.onDate});
  final Map<String, DiaryEntry> entries;
  final Future<void> Function(String) onDate;
  @override
  State<DiaryCalendar> createState() => _DiaryCalendarState();
}

class _DiaryCalendarState extends State<DiaryCalendar> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month, 1).weekday % 7;
    final count = DateTime(month.year, month.month + 1, 0).day;
    final monthEntries =
        widget.entries.values
            .where((e) => e.date.startsWith(dateKey(month).substring(0, 7)))
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            IconButton(
              tooltip: '前の月',
              onPressed: () =>
                  setState(() => month = DateTime(month.year, month.month - 1)),
              icon: const Icon(Icons.chevron_left),
            ),
            Text(
              '${month.year}年${month.month}月',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            IconButton(
              tooltip: '次の月',
              onPressed: () =>
                  setState(() => month = DateTime(month.year, month.month + 1)),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            for (final day in ['日', '月', '火', '水', '木', '金', '土'])
              Expanded(child: Center(child: Text(day))),
          ],
        ),
        const SizedBox(height: 10),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: ((first + count + 6) ~/ 7) * 7,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisExtent: 64,
          ),
          itemBuilder: (context, index) {
            final day = index - first + 1;
            if (day < 1 || day > count) return const SizedBox.shrink();
            final date = dateKey(DateTime(month.year, month.month, day));
            final entry = widget.entries[date];
            final future = DateTime.parse(date).isAfter(DateTime.now());
            return Semantics(
              label: '$date${entry == null ? ' 未記入' : ' ${entry.score}点'}',
              button: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: future ? null : () => widget.onDate(date),
                child: Container(
                  margin: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: entry == null
                        ? null
                        : DiaryTheme.colours(context).selected,
                    borderRadius: BorderRadius.circular(12),
                    border: date == dateKey(DateTime.now())
                        ? Border.all(
                            color: DiaryTheme.colours(context).accent,
                            width: 2,
                          )
                        : null,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        '$day',
                        style: TextStyle(
                          color: future
                              ? DiaryTheme.colours(context).muted
                              : null,
                        ),
                      ),
                      if (entry != null)
                        Text(
                          '${entry.score}点',
                          style: TextStyle(
                            fontSize: 11,
                            color: DiaryTheme.scoreInk(context, entry.score),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 24),
        if (monthEntries.isEmpty)
          const Text('日付を選んで、日記を残しましょう。', textAlign: TextAlign.center),
        for (final entry in monthEntries)
          Card(
            color: DiaryTheme.colours(context).card,
            child: ListTile(
              title: Text('${DateTime.parse(entry.date).day}日・${entry.score}点'),
              subtitle: Text(
                entry.content,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => widget.onDate(entry.date),
            ),
          ),
      ],
    );
  }
}

class DiaryDetail extends StatefulWidget {
  const DiaryDetail({
    super.key,
    required this.store,
    required this.catalog,
    required this.entry,
    required this.onEdit,
  });
  final DiaryStore store;
  final CharacterCatalog catalog;
  final DiaryEntry entry;
  final Future<void> Function() onEdit;
  @override
  State<DiaryDetail> createState() => _DiaryDetailState();
}

class _DiaryDetailState extends State<DiaryDetail> {
  final Map<String, String> _comments = {};
  String _detailComment(String id, int score) => _comments.putIfAbsent(
    '$id|$score',
    () => widget.catalog.phrase(
      id,
      score >= 80
          ? 'highScoreReactions'
          : score > 40
          ? 'saveCompleteMessages'
          : 'lowScoreReactions',
    ),
  );
  bool _busy = false;
  Future<void> _delete(DiaryEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('日記を削除しますか？'),
        content: const Text('この操作は元に戻せません。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('削除する'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.store.delete(entry.date, entry.updatedAt);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) showError(context, '削除できませんでした。日記を読み直してお試しください。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.store.state.entries[widget.entry.date];
    if (entry == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('日記が見つかりません。')),
      );
    }
    final id = widget.store.state.settings.selected;
    return Scaffold(
      appBar: AppBar(title: Text(entry.date)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            CharacterPortrait(
              catalog: widget.catalog,
              id: id,
              expression: entry.score <= 40 ? 'worry' : 'normal',
              height: 160,
            ),
            SpeechBubble(
              name: widget.catalog.name(id),
              text: _detailComment(id, entry.score),
            ),
            const SizedBox(height: 24),
            Text(
              '${entry.score}点',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),
            SelectableText(
              entry.content,
              style: const TextStyle(fontSize: 17, height: 1.8),
            ),
            const SizedBox(height: 24),
            Text(
              '作成 ${entry.createdAt}\n更新 ${entry.updatedAt}',
              style: TextStyle(
                fontSize: 12,
                color: DiaryTheme.colours(context).muted,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      await widget.onEdit();
                      if (mounted) setState(() {});
                    },
              child: const Text('日記を編集する'),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _busy ? null : () => _delete(entry),
              child: const Text('日記を削除する'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Navigation remains above a reserved, separated advertising area.
/// The outer SafeArea removes bottom padding for both children, so the OS
/// gesture inset is applied once, below the banner instead of between rows.
class DiaryFooter extends StatelessWidget {
  const DiaryFooter({super.key, required this.navigation, this.banner});
  final Widget navigation;
  final Widget? banner;
  static const separatorHeight = 25.0;
  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        navigation,
        if (banner != null) ...[
          const IgnorePointer(
            child: SizedBox(
              height: separatorHeight,
              child: Center(child: Divider(height: 1, thickness: 1)),
            ),
          ),
          banner!,
        ],
      ],
    ),
  );
}

class CharacterPicker extends StatefulWidget {
  const CharacterPicker({
    super.key,
    required this.store,
    required this.catalog,
    required this.ads,
    required this.onChange,
  });
  final DiaryStore store;
  final CharacterCatalog catalog;
  final AdsGateway ads;
  final VoidCallback onChange;
  @override
  State<CharacterPicker> createState() => _CharacterPickerState();
}

class _CharacterPickerState extends State<CharacterPicker> {
  String? _busy;
  Future<void> _choose(Map<String, dynamic> character) async {
    if (_busy != null) return;
    final id = character['id'] as String;
    final unlocked = widget.store.state.settings.unlocked.contains(id);
    if (!unlocked) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${character['name']}を解放'),
          content: const Text('広告を見て、このキャラクターを解放しますか？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('広告を見る'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
    }
    setState(() => _busy = id);
    try {
      if (!unlocked && !await widget.ads.reward()) {
        if (mounted) {
          showError(context, '広告を再生できなかったか、最後まで視聴されませんでした。時間をおいてお試しください。');
        }
        return;
      }
      await widget.store.updateSettings(
        (current) => {
          'selectedCharacterId': id,
          'unlockedCharacterIds': {...current.unlocked, id}.toList(),
        },
      );
      if (mounted) widget.onChange();
    } catch (_) {
      if (mounted) showError(context, 'キャラクターを保存できませんでした。もう一度お試しください。');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.store.state.settings;
    return LayoutBuilder(
      builder: (context, constraints) => GridView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: widget.catalog.characters.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: constraints.maxWidth > 650 ? 4 : 2,
          mainAxisExtent: 278,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemBuilder: (context, index) {
          final character = widget.catalog.characters[index];
          final id = character['id'] as String;
          final unlocked = settings.unlocked.contains(id);
          final selected = settings.selected == id;
          return Card(
            color: selected
                ? DiaryTheme.colours(context).selected
                : DiaryTheme.colours(context).card,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: _busy != null ? null : () => _choose(character),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    CharacterPortrait(
                      catalog: widget.catalog,
                      id: id,
                      height: 138,
                    ),
                    Text(
                      character['name'] as String,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      character['description'] as String,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12),
                    ),
                    const Spacer(),
                    if (_busy == id)
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            selected
                                ? Icons.check_circle
                                : unlocked
                                ? Icons.radio_button_unchecked
                                : Icons.lock_outline,
                            size: 18,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              selected
                                  ? '選択中'
                                  : unlocked
                                  ? '選ぶ'
                                  : '広告で解放',
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class DiarySettingsPage extends StatefulWidget {
  const DiarySettingsPage({
    super.key,
    required this.store,
    required this.onChange,
  });
  final DiaryStore store;
  final VoidCallback onChange;
  @override
  State<DiarySettingsPage> createState() => _DiarySettingsPageState();
}

class _DiarySettingsPageState extends State<DiarySettingsPage> {
  bool _busy = false;
  Future<void> _set(String key, String value) async {
    setState(() => _busy = true);
    try {
      await widget.store.updateSettings((_) => {key: value});
      if (mounted) widget.onChange();
    } catch (_) {
      if (mounted) showError(context, '設定を保存できませんでした。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.store.state.settings;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        ListTile(
          leading: const PremiumMark(),
          title: const Text('プレミアムプラン'),
          subtitle: const Text('料金・購入の提供は準備中です'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const PremiumPlanPage()),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.color_lens_outlined),
          title: const Text('カラーテーマ'),
          subtitle: Text(
            DiaryTheme.effectiveKind(settings.uiTheme)?.label ?? 'これまでの配色',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: _busy
              ? null
              : () async {
                  final saved = await Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(
                      builder: (_) => ThemeSelectionPage(store: widget.store),
                    ),
                  );
                  if (saved == true && mounted) widget.onChange();
                },
        ),
        const SizedBox(height: 24),
        for (final item in [
          ('点数の入力方法', 'scoreInputMethod', settings.scoreInput),
          ('日記内容の入力方法', 'contentInputMethod', settings.contentInput),
        ]) ...[
          Text(item.$1, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                value: 'voice',
                label: Text('音声'),
                icon: Icon(Icons.mic_none),
              ),
              ButtonSegment(
                value: 'manual',
                label: Text('文字・数字'),
                icon: Icon(Icons.edit_outlined),
              ),
            ],
            selected: {item.$3},
            onSelectionChanged: _busy
                ? null
                : (values) => _set(item.$2, values.single),
          ),
          const SizedBox(height: 28),
        ],
        const Text(
          'おしゃべり日記',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text('Flutter移植・開発版\n広告はテスト構成です。'),
        const SizedBox(height: 28),
        const Text('データについて', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('日記と設定はこの端末に保存されます。アプリを削除するとデータも消えます。'),
        const SizedBox(height: 24),
        ListTile(
          title: const Text('ライセンス'),
          subtitle: const Text('Material Icons: Google / Flutter Authors・無改変'),
          onTap: () =>
              showLicensePage(context: context, applicationName: 'おしゃべり日記'),
        ),
      ],
    );
  }
}

void showError(BuildContext context, String text) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(seconds: 5)),
  );
}

// The editor lives on one route, so confirm -> revise cannot lose its draft.
class DiaryEditor extends StatefulWidget {
  const DiaryEditor({
    super.key,
    required this.store,
    required this.catalog,
    required this.ads,
    required this.date,
    this.entry,
    this.restored,
    this.onReturnHome,
  });
  final DiaryStore store;
  final CharacterCatalog catalog;
  final AdsGateway ads;
  final String date;
  final DiaryEntry? entry;
  final Map<String, dynamic>? restored;
  final VoidCallback? onReturnHome;
  @override
  State<DiaryEditor> createState() => _DiaryEditorState();
}

class _DiaryEditorState extends State<DiaryEditor> with WidgetsBindingObserver {
  final _score = TextEditingController();
  final _content = TextEditingController();
  final _focus = FocusNode();
  late final VoiceInput _voice;
  late final String _character;
  String _phase = 'score';
  String? _voiceField;
  String? _comment;
  int? _reactionScore;
  int _draftEpoch = 0;
  DiaryEntry? _saveCandidate;
  final Map<String, String> _promptCache = {};
  String _prompt(String kind) => _promptCache.putIfAbsent(
    kind,
    () => widget.catalog.phrase(_character, kind),
  );
  bool _manual = false;
  bool _busy = false;
  bool _leaving = false;
  bool _allowPop = false;
  Timer? _draftTimer;
  Future<void> _draftWrites = Future<void>.value();
  String? _draftError;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _character =
        widget.restored?['characterId'] as String? ??
        widget.store.state.settings.selected;
    _score.text =
        widget.restored?['score']?.toString() ??
        widget.entry?.score.toString() ??
        '';
    _content.text =
        widget.restored?['content'] as String? ?? widget.entry?.content ?? '';
    _comment = widget.restored?['characterComment'] as String?;
    final restoredPhase = widget.restored?['phase'];
    final restoredScore = parseJapaneseScore(_score.text);
    if ((restoredPhase == 'content' || restoredPhase == 'confirm') &&
        restoredScore != null) {
      _phase = restoredPhase as String;
    }
    _reactionScore =
        widget.restored?['reactionScore'] as int? ??
        (_phase == 'score' ? null : restoredScore);
    _manual =
        (_phase == 'score'
            ? widget.store.state.settings.scoreInput
            : widget.store.state.settings.contentInput) ==
        'manual';
    _voice = VoiceInput()..addListener(_onVoice);
    _score.addListener(_scheduleDraft);
    _content.addListener(_scheduleDraft);
  }

  void _onVoice() {
    if (!mounted) return;
    final field = _voiceField;
    if (field != null) {
      final controller = field == 'score' ? _score : _content;
      final value = _voice.text;
      if (controller.text != value) {
        controller.value = TextEditingValue(
          text: value,
          selection: TextSelection.collapsed(offset: value.length),
        );
      }
    }
    setState(() {});
  }

  void _scheduleDraft() {
    if (_phase == 'complete' || _busy) return;
    _saveCandidate = null;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 700), _persistDraft);
  }

  Future<void> _persistDraft() {
    if (_phase == 'complete' || _busy) return _draftWrites;
    final epoch = _draftEpoch;
    final draft = {
      'targetDate': widget.date,
      'score': _score.text,
      'content': _content.text,
      'characterId': _character,
      'baseUpdatedAt': widget.restored != null
          ? widget.restored!['baseUpdatedAt']
          : widget.entry?.updatedAt,
      'phase': _phase,
      'characterComment': _comment,
      'reactionScore': _reactionScore,
    };
    _draftWrites = _draftWrites.then((_) async {
      if (epoch != _draftEpoch || _phase == 'complete') return;
      try {
        await widget.store.saveDraft(draft);
        if (mounted && _draftError != null) setState(() => _draftError = null);
      } catch (_) {
        if (mounted) {
          setState(() => _draftError = '書きかけを保存できませんでした。この画面を閉じずに再試行してください。');
        }
      }
    });
    return _draftWrites;
  }

  Future<void> _stop() async {
    await _voice.stop();
    _onVoice();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive && _voice.preparing) {
      // The app's own permission prompt temporarily makes iOS inactive.
      // A real background transition is still handled below and natively.
      unawaited(_persistDraft());
      return;
    }
    if (state != AppLifecycleState.resumed) {
      unawaited(() async {
        await _stop();
        await _persistDraft();
      }());
    }
  }

  Future<void> _toggleVoice(String field) async {
    if (_voice.busy || _busy) return;
    if (_voice.active) {
      await _stop();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _voiceField = field;
    final controller = field == 'score' ? _score : _content;
    final selection = controller.selection;
    await _voice.start(
      controller.text,
      selectionStart: field == 'score'
          ? 0
          : selection.isValid
          ? selection.start
          : controller.text.length,
      selectionEnd: field == 'score'
          ? controller.text.length
          : selection.isValid
          ? selection.end
          : controller.text.length,
    );
    if (mounted) setState(() {});
  }

  Future<void> _switchInput() async {
    if (_busy || _voice.busy) return;
    setState(() => _busy = true);
    try {
      await _stop();
      if (!mounted) return;
      setState(() {
        _manual = !_manual;
        _voiceField = null;
      });
      if (_manual) {
        _focus.requestFocus();
      } else {
        _focus.unfocus();
      }
      final key = _phase == 'score' ? 'scoreInputMethod' : 'contentInputMethod';
      final method = _manual ? 'manual' : 'voice';
      await widget.store.updateSettings((_) => {key: method});
    } catch (_) {
      if (mounted) showError(context, '入力方式の設定を保存できませんでした。本文は残っています。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _next() async {
    if (_busy || _voice.busy) return;
    await _stop();
    if (!mounted) return;
    final score = parseJapaneseScore(_score.text);
    if (score == null) {
      showError(context, '0〜100の点数を入力してください。');
      return;
    }
    if (_phase == 'score') {
      setState(() {
        _score.text = '$score';
        if (_comment == null || _reactionScore != score) {
          _comment = widget.catalog.reaction(_character, score);
        }
        _reactionScore = score;
        _phase = 'content';
        _manual = widget.store.state.settings.contentInput == 'manual';
        _voiceField = null;
      });
      _focus.unfocus();
    } else {
      setState(() => _phase = 'confirm');
      FocusManager.instance.primaryFocus?.unfocus();
    }
    await _persistDraft();
  }

  Future<void> _save() async {
    if (_busy || _phase != 'confirm') return;
    setState(() => _busy = true);
    _draftEpoch++;
    _draftTimer?.cancel();
    await _draftWrites;
    final now = DateTime.now().toUtc().toIso8601String();
    final old = widget.entry;
    final entry = _saveCandidate ??= DiaryEntry({
      ...?old?.fields,
      'id': old?.id ?? 'flutter-${DateTime.now().microsecondsSinceEpoch}',
      'targetDate': widget.date,
      'score': parseJapaneseScore(_score.text),
      'content': _content.text.trim(),
      'characterId': _character,
      'characterComment':
          _comment ??
          widget.catalog.reaction(_character, parseJapaneseScore(_score.text)!),
      'createdAt': old?.createdAt ?? now,
      'updatedAt': now,
    });
    try {
      // A restored draft must still match the entry it was based on.
      final expected = widget.restored == null
          ? old?.updatedAt
          : widget.restored!['baseUpdatedAt'] as String?;
      await widget.store.save(entry, expectedUpdatedAt: expected);
      if (mounted) setState(() => _phase = 'complete');
      unawaited(widget.ads.preloadInterstitial());
    } catch (_) {
      if (mounted) {
        showError(context, '保存できませんでした。入力内容は残っています。日記が更新されている場合は読み直してください。');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _back() async {
    if (_busy || _leaving) return;
    if (_phase == 'confirm') {
      setState(() => _phase = 'content');
      return;
    }
    if (_phase == 'content') {
      await _stop();
      if (mounted) {
        setState(() {
          _phase = 'score';
          _manual = widget.store.state.settings.scoreInput == 'manual';
          _voiceField = null;
        });
      }
      return;
    }
    _leaving = true;
    await _stop();
    _draftTimer?.cancel();
    if (_phase != 'complete' &&
        (_content.text.isNotEmpty || _score.text.isNotEmpty)) {
      await _persistDraft();
    }
    if (_draftError != null && mounted) {
      _leaving = false;
      showError(context, _draftError!);
      return;
    }
    if (mounted) {
      setState(() => _allowPop = true);
      Navigator.pop(context);
    }
  }

  Future<void> _home() async {
    if (_leaving || _busy) return;
    _leaving = true;
    setState(() => _busy = true);
    await widget.ads.returnHome();
    if (mounted) {
      setState(() => _allowPop = true);
      widget.onReturnHome?.call();
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    final score = parseJapaneseScore(_score.text);
    final title = switch (_phase) {
      'score' => '今日の点数',
      'content' => '今日のできごと',
      'confirm' => '日記の確認',
      _ => '保存できました',
    };
    final message = switch (_phase) {
      'score' => _prompt(
        widget.date == dateKey(DateTime.now())
            ? 'askTodayScore'
            : 'askYesterdayScore',
      ),
      'content' || 'confirm' => _comment ?? _prompt('askContent'),
      _ => _prompt('saveCompleteMessages'),
    };
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_phase == 'complete' ? _home() : _back());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          leading: IconButton(
            tooltip: '戻る',
            onPressed: _busy
                ? null
                : _phase == 'complete'
                ? _home
                : _back,
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                widget.date,
                textAlign: TextAlign.center,
                style: TextStyle(color: DiaryTheme.colours(context).muted),
              ),
              const SizedBox(height: 12),
              CharacterPortrait(
                catalog: widget.catalog,
                id: _character,
                height: 160,
                expression: _phase == 'complete'
                    ? 'happy'
                    : score != null && score <= 40
                    ? 'worry'
                    : 'normal',
              ),
              const SizedBox(height: 12),
              SpeechBubble(
                name: widget.catalog.name(_character),
                text: message,
              ),
              const SizedBox(height: 24),
              if (_phase == 'score' || _phase == 'content') ...[
                TextField(
                  key: ValueKey(_phase),
                  controller: _phase == 'score' ? _score : _content,
                  focusNode: _focus,
                  readOnly: !_manual || _voice.active || _voice.busy,
                  enableInteractiveSelection: _manual && !_voice.active,
                  keyboardType: _phase == 'score'
                      ? TextInputType.number
                      : TextInputType.multiline,
                  minLines: _phase == 'score' ? 1 : 5,
                  maxLines: _phase == 'score' ? 1 : 12,
                  decoration: InputDecoration(
                    labelText: _phase == 'score' ? '点数（0〜100）' : '日記の内容',
                    hintText: _manual ? 'ここに入力' : 'マイクを押して話してください',
                    suffixText: _phase == 'score' ? '点' : null,
                  ),
                ),
                const SizedBox(height: 12),
                if (!_manual)
                  FilledButton.tonalIcon(
                    onPressed: _voice.busy || _busy
                        ? null
                        : () => _toggleVoice(
                            _phase == 'score' ? 'score' : 'content',
                          ),
                    icon: Icon(
                      _voice.active
                          ? Icons.stop_circle_outlined
                          : Icons.mic_none,
                    ),
                    label: Text(_voice.active ? '音声入力を停止' : '話して入力'),
                  ),
                if (_voice.active)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      _voice.preparing
                          ? '音声入力を準備しています…'
                          : _voice.busy
                          ? '音声入力を停止しています…'
                          : '聞いています…',
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (_voice.message != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(_voice.message!),
                  ),
                TextButton(
                  onPressed: _voice.busy || _busy ? null : _switchInput,
                  child: Text(_manual ? '音声入力へ切り替える' : '文字で入力する'),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _busy || _voice.busy ? null : _next,
                  child: Text(_phase == 'score' ? 'この点数で次へ' : '日記を確認する'),
                ),
                if (_phase == 'content')
                  TextButton(onPressed: _back, child: const Text('点数を修正する')),
              ],
              if (_phase == 'confirm' || _phase == 'complete') ...[
                Text(
                  '${score ?? ''}点',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                SelectableText(
                  _content.text,
                  style: const TextStyle(fontSize: 17, height: 1.8),
                ),
                const SizedBox(height: 28),
                if (_phase == 'confirm') ...[
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: Text(_busy ? '保存しています…' : 'この内容で保存する'),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _back,
                    child: const Text('戻って修正する'),
                  ),
                ] else
                  FilledButton(
                    onPressed: _busy ? null : _home,
                    child: Text(_busy ? 'ホームへ戻ります…' : 'ホームへ戻る'),
                  ),
              ],
              if (_draftError != null) ...[
                const SizedBox(height: 16),
                Text(_draftError!),
                TextButton(
                  onPressed: _persistDraft,
                  child: const Text('書きかけを再保存する'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftTimer?.cancel();
    _voice.removeListener(_onVoice);
    _voice.dispose();
    _score.dispose();
    _content.dispose();
    _focus.dispose();
    super.dispose();
  }
}
