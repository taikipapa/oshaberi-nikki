import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../domain/models.dart';
import '../services/ads.dart';
import '../services/voice_input.dart';
import 'theme.dart';
import 'fixed_pages.dart';
import 'diary_scene.dart';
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
  final _revision = ValueNotifier<int>(0);
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _revision.value++;
  }

  Widget _tabs(BuildContext context) {
    final state = widget.store.state;
    Widget page(String title, Widget child) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(bottom: false, child: child),
    );
    return IndexedStack(
      index: _tab,
      children: [
        Scaffold(body: SafeArea(bottom: false, child: _editor ?? _home())),
        page('カレンダー', DiaryCalendar(entries: state.entries, onDate: _detail)),
        page(
          'キャラクター',
          CharacterPicker(
            store: widget.store,
            catalog: widget.catalog,
            ads: widget.ads,
            onChange: () => setState(() {}),
          ),
        ),
        page(
          '設定',
          DiarySettingsPage(
            store: widget.store,
            onChange: () {
              widget.onSettingsChanged?.call();
              setState(() {});
            },
          ),
        ),
      ],
    );
  }

  final _homeFrameKey = GlobalKey();
  DiarySceneLayout? _homeScene;
  bool _loaded = false;
  bool _opening = false;
  DiaryEditor? _editor;
  var _editorKey = GlobalKey<_DiaryEditorState>();
  final _navigatorKey = GlobalKey<NavigatorState>();
  bool _switching = false;
  Future<void> _selectTab(int tab) async {
    if (_switching) return;
    _switching = true;
    try {
      if (_editor != null &&
          !await (_editorKey.currentState?.pause() ?? Future.value(true))) {
        return;
      }
      _navigatorKey.currentState?.popUntil((r) => r.isFirst);
      if (mounted) {
        setState(() => _tab = tab);
        _editorKey.currentState?.setVisible(tab == 0);
      }
    } finally {
      _switching = false;
    }
  }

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
    DiarySceneLayout? scene,
  }) async {
    if (_switching) return;
    if (_editor != null &&
        !await (_editorKey.currentState?.pause() ?? Future.value(true))) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _tab = 0;
      _editorKey = GlobalKey<_DiaryEditorState>();
      _editor = DiaryEditor(
        key: _editorKey,
        store: widget.store,
        catalog: widget.catalog,
        ads: widget.ads,
        date: date,
        entry: entry,
        restored: draft ?? widget.store.state.drafts[date],
        inline: true,
        onReturnHome: () {
          if (mounted) {
            setState(() {
              _editor = null;
              _tab = 0;
            });
          }
        },
      );
    });
  }

  Future<void> _detail(String date) async {
    final entry = widget.store.state.entries[date];
    if (DateTime.parse(date).isAfter(DateTime.now())) return;
    if (entry == null) {
      await _edit(date);
      return;
    }
    await _navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => DiaryDetail(
          store: widget.store,
          catalog: widget.catalog,
          entry: entry,
          onEdit: () async {
            _navigatorKey.currentState?.pop();
            await _edit(date, entry: widget.store.state.entries[date]);
          },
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
    return Scaffold(
      body: Navigator(
        key: _navigatorKey,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => ValueListenableBuilder<int>(
            valueListenable: _revision,
            builder: (context, _, _) => _tabs(context),
          ),
        ),
      ),
      bottomNavigationBar: DiaryFooter(
        banner: widget.ads is DiaryAds
            ? DiaryAdBanner(ads: widget.ads as DiaryAds)
            : null,
        navigation: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: _selectTab,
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
    final action = exists ? '書いた日記を見る' : '日記を書く';
    return LayoutBuilder(
      builder: (context, constraints) {
        final scene = DiarySceneLayout.home(
          context,
          constraints.biggest,
          widget.catalog,
          id,
          action,
        );
        _homeScene = scene;
        return KeyedSubtree(
          key: _homeFrameKey,
          child: Padding(
            key: const ValueKey('diary-home'),
            padding: EdgeInsets.symmetric(
              horizontal: scene.horizontalPadding,
              vertical: scene.verticalPadding,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: scene.portraitHeight,
                  child: CharacterPortrait(
                    key: const ValueKey('home-portrait'),
                    catalog: widget.catalog,
                    id: id,
                    assetPath: widget.catalog.displayId(id) == 'miria'
                        ? 'assets/characters/miria-approved/miria_normal.png'
                        : null,
                    height: scene.portraitHeight,
                  ),
                ),
                SizedBox(height: scene.gap),
                SizedBox(
                  height: scene.bubbleHeight,
                  child: SpeechBubble(
                    key: const ValueKey('home-comment'),
                    compact: scene.compact,
                    name: widget.catalog.name(id),
                    text: _greetings.putIfAbsent(
                      '$id|$date|$kind',
                      () => widget.catalog.phrase(id, kind),
                    ),
                  ),
                ),
                SizedBox(height: scene.gap),
                SizedBox(
                  height: scene.actionHeight,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('home-write'),
                          style: FilledButton.styleFrom(
                            textStyle: homeStartStyle(
                              context,
                              compact: scene.compact,
                            ),
                          ),
                          onPressed: exists
                              ? () => _detail(date)
                              : () => _edit(date, scene: _captureHomeScene()),
                          child: Text(action, textAlign: TextAlign.center),
                        ),
                      ),
                      if (drafts.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        TextButton(
                          key: const ValueKey('home-drafts'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                            padding: const EdgeInsets.all(8),
                          ),
                          onPressed: () => _resumeDraft(drafts),
                          child: Text(
                            '書きかけ${drafts.length}件・続きを書く',
                            style: homeDraftStyle(
                              context,
                              compact: scene.compact,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  DiarySceneLayout? _captureHomeScene() {
    final box = _homeFrameKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize
        ? _homeScene?.atOrigin(box.localToGlobal(Offset.zero))
        : null;
  }

  Future<void> _resumeDraft(List<Map<String, dynamic>> drafts) async {
    final String? date;
    if (drafts.length == 1) {
      date = drafts.single['targetDate'] as String;
    } else {
      date = await showDialog<String>(
        context: context,
        builder: (context) => Dialog(
          child: SizedBox(
            width: 360,
            height: MediaQuery.sizeOf(context).height * .6,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Text('書きかけの日記'),
                  Expanded(
                    child: FixedItemPages(
                      count: drafts.length,
                      itemHeight: 56,
                      itemBuilder: (_, i) => TextButton(
                        onPressed: () =>
                            Navigator.pop(context, drafts[i]['targetDate']),
                        child: Text(drafts[i]['targetDate'] as String),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('閉じる'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (date == null || !mounted) return;
    await _edit(
      date,
      entry: widget.store.state.entries[date],
      draft: widget.store.state.drafts[date],
      scene: _captureHomeScene(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.ads.dispose();
    _revision.dispose();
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
      cacheHeight: (height * MediaQuery.devicePixelRatioOf(context))
          .round()
          .clamp(1, 8192),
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
    this.scrollable = false,
  });
  final String name;
  final String text;
  final bool compact;
  final bool scrollable;
  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(compact ? 10 : 20),
    decoration: BoxDecoration(
      color: DiaryTheme.colours(context).card,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: DiaryTheme.colours(context).border),
    ),
    child: _contents(context),
  );

  Widget _contents(BuildContext context) => FixedTextPages(
    text: '$name\n$text',
    style: sceneMessageStyle(context, compact),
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
  int _weekPage = 0;
  bool _list = false;
  void _month(int delta) => setState(() {
    month = DateTime(month.year, month.month + delta);
    _weekPage = 0;
  });
  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month, 1).weekday % 7;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final weeks = ((first + days + 6) ~/ 7);
    final entries =
        widget.entries.values
            .where((e) => e.date.startsWith(dateKey(month).substring(0, 7)))
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '前の月',
                onPressed: () => _month(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  '${month.year}年${month.month}月',
                  textAlign: TextAlign.center,
                ),
              ),
              IconButton(
                tooltip: '次の月',
                onPressed: () => _month(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          Expanded(
            child: _list
                ? (entries.isEmpty
                      ? const Center(child: Text('この月の日記はありません。'))
                      : FixedItemPages(
                          count: entries.length,
                          itemHeight: 64,
                          itemBuilder: (_, i) => TextButton(
                            onPressed: () => widget.onDate(entries[i].date),
                            child: Text(
                              '${entries[i].date}・${entries[i].score}点',
                            ),
                          ),
                        ))
                : LayoutBuilder(
                    builder: (context, size) {
                      final cellHeight =
                          (MediaQuery.textScalerOf(context).scale(28) + 20)
                              .clamp(56.0, double.infinity);
                      final rows = ((size.maxHeight - 24 - 48) / cellHeight)
                          .floor()
                          .clamp(1, weeks);
                      final pageCount = (weeks / rows).ceil();
                      _weekPage = _weekPage.clamp(0, pageCount - 1);
                      return Column(
                        children: [
                          Row(
                            children: [
                              for (final day in [
                                '日',
                                '月',
                                '火',
                                '水',
                                '木',
                                '金',
                                '土',
                              ])
                                Expanded(
                                  child: Text(day, textAlign: TextAlign.center),
                                ),
                            ],
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                for (
                                  var week = _weekPage * rows;
                                  week <
                                      ((_weekPage + 1) * rows).clamp(0, weeks);
                                  week++
                                )
                                  Expanded(
                                    child: Row(
                                      children: [
                                        for (
                                          var weekday = 0;
                                          weekday < 7;
                                          weekday++
                                        )
                                          Expanded(
                                            child: Builder(
                                              builder: (_) {
                                                final day =
                                                    week * 7 +
                                                    weekday -
                                                    first +
                                                    1;
                                                if (day < 1 || day > days) {
                                                  return const SizedBox.shrink();
                                                }
                                                final date = dateKey(
                                                  DateTime(
                                                    month.year,
                                                    month.month,
                                                    day,
                                                  ),
                                                );
                                                final entry =
                                                    widget.entries[date];
                                                final future = DateTime.parse(
                                                  date,
                                                ).isAfter(DateTime.now());
                                                return Semantics(
                                                  label:
                                                      '$date${entry == null ? ' 未記入' : ' ${entry.score}点'}',
                                                  child: InkWell(
                                                    onTap: future
                                                        ? null
                                                        : () => widget.onDate(
                                                            date,
                                                          ),
                                                    child: Container(
                                                      decoration: BoxDecoration(
                                                        color: entry == null
                                                            ? null
                                                            : DiaryTheme.colours(
                                                                context,
                                                              ).selected,
                                                        border:
                                                            date ==
                                                                dateKey(
                                                                  DateTime.now(),
                                                                )
                                                            ? Border.all(
                                                                color:
                                                                    DiaryTheme.colours(
                                                                      context,
                                                                    ).accent,
                                                              )
                                                            : null,
                                                      ),
                                                      child: Center(
                                                        child: Text(
                                                          '$day${entry == null ? '' : '\n${entry.score}'}',
                                                          textAlign:
                                                              TextAlign.center,
                                                          style: TextStyle(
                                                            fontSize: 13,
                                                            color: future
                                                                ? DiaryTheme.colours(
                                                                    context,
                                                                  ).muted
                                                                : null,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                );
                                              },
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (pageCount > 1)
                            PageButtons(
                              page: _weekPage,
                              count: pageCount,
                              onPage: (p) => setState(() => _weekPage = p),
                            ),
                        ],
                      );
                    },
                  ),
          ),
          TextButton(
            onPressed: () => setState(() => _list = !_list),
            child: Text(_list ? 'カレンダーへ' : 'この月の日記一覧'),
          ),
        ],
      ),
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
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (_, size) => CharacterPortrait(
                  catalog: widget.catalog,
                  id: id,
                  expression: entry.score <= 40 ? 'worry' : 'normal',
                  height: size.maxHeight,
                ),
              ),
            ),
            Expanded(
              flex: 3,
              child: FixedTextPages(
                text:
                    '${widget.catalog.name(id)}\n${_detailComment(id, entry.score)}\n\n${entry.score}点\n${entry.content}\n\n作成 ${entry.createdAt}\n更新 ${entry.updatedAt}',
                style: const TextStyle(fontSize: 17, height: 1.5),
              ),
            ),
            FilledButton(
              onPressed: _busy ? null : widget.onEdit,
              child: const Text('日記を編集する'),
            ),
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
    return Padding(
      padding: const EdgeInsets.all(12),
      child: FixedItemPages(
        count: widget.catalog.characters.length,
        single: true,
        itemBuilder: (context, index) {
          final character = widget.catalog.characters[index];
          final id = character['id'] as String;
          final selected = settings.selected == id;
          final unlocked = settings.unlocked.contains(id);
          return Card(
            color: selected
                ? DiaryTheme.colours(context).selected
                : DiaryTheme.colours(context).card,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (_, size) => CharacterPortrait(
                        catalog: widget.catalog,
                        id: id,
                        height: size.maxHeight,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 112,
                    child: FixedTextPages(
                      key: ValueKey(id),
                      text: '${character['name']}\n${character['description']}',
                    ),
                  ),
                  FilledButton(
                    onPressed: _busy != null ? null : () => _choose(character),
                    child: Text(
                      _busy == id
                          ? '確認しています…'
                          : selected
                          ? '選択中'
                          : unlocked
                          ? '選ぶ'
                          : '広告で解放',
                    ),
                  ),
                ],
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
    final items = <Widget>[
      ListTile(
        leading: const PremiumMark(),
        title: const Text('プレミアムプラン'),
        subtitle: const Text('料金・購入の提供は準備中です'),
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
      const FixedTextPages(text: '点数の入力方法\n横スライダーで0〜100点を選びます。−／＋で1点ずつ調整できます。'),
      Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('日記内容の入力方法'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'voice', label: Text('音声')),
              ButtonSegment(value: 'manual', label: Text('文字')),
            ],
            selected: {settings.contentInput},
            onSelectionChanged: _busy
                ? null
                : (v) => _set('contentInputMethod', v.single),
          ),
        ],
      ),
      const FixedTextPages(
        text: 'データについて\n日記と設定はこの端末に保存されます。アプリを削除するとデータも消えます。',
      ),
      ListTile(
        title: const Text('ライセンス'),
        subtitle: const Text('Material Icons: Google / Flutter Authors・無改変'),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const FixedLicensePage()),
        ),
      ),
    ];
    return Padding(
      padding: const EdgeInsets.all(16),
      child: FixedItemPages(
        count: items.length,
        single: true,
        itemBuilder: (_, i) => items[i],
      ),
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
    this.scene,
    this.inline = false,
  });
  final DiaryStore store;
  final CharacterCatalog catalog;
  final AdsGateway ads;
  final String date;
  final DiaryEntry? entry;
  final Map<String, dynamic>? restored;
  final VoidCallback? onReturnHome;
  final DiarySceneLayout? scene;
  final bool inline;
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
  bool _busy = false;
  bool _leaving = false;
  bool _allowPop = false;
  Timer? _draftTimer;
  Timer? _idleTimer;
  int _idleEpoch = 0;
  bool _visible = true;
  bool _foreground = true;
  bool _pendingHome = false;
  Future<void> _draftWrites = Future<void>.value();
  String? _draftError;
  String? _saveError;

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
    if (restoredScore != null) {
      _phase = switch (restoredPhase) {
        'choice' => 'choice',
        'content' => 'content',
        'confirm' || 'saving' || 'error' => 'choice',
        _ => 'score',
      };
    }
    _reactionScore =
        widget.restored?['reactionScore'] as int? ??
        (_phase == 'score' ? null : restoredScore);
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

  void _cancelIdle() {
    _idleEpoch++;
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  void _armIdle() {
    _cancelIdle();
    if (!mounted ||
        _phase != 'complete' ||
        _busy ||
        _leaving ||
        !_visible ||
        !_foreground) {
      return;
    }
    final epoch = _idleEpoch;
    _idleTimer = Timer(const Duration(seconds: 3), () {
      if (mounted &&
          epoch == _idleEpoch &&
          _visible &&
          _foreground &&
          _phase == 'complete') {
        unawaited(_home());
      }
    });
  }

  void setVisible(bool visible) {
    _visible = visible;
    if (visible) {
      _armIdle();
    } else {
      _cancelIdle();
    }
  }

  void _finishHome() {
    if (!mounted) return;
    if (!_foreground || !_visible) {
      _pendingHome = true;
      return;
    }
    _pendingHome = false;
    setState(() => _allowPop = true);
    widget.onReturnHome?.call();
    if (!widget.inline) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _cancelIdle();
    if (_foreground) {
      if (_pendingHome) {
        _finishHome();
      } else {
        _armIdle();
      }
      return;
    }
    if (state == AppLifecycleState.inactive && _voice.preparing) {
      unawaited(_persistDraft());
      return;
    }
    unawaited(() async {
      await _stop();
      await _persistDraft();
    }());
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

  Future<void> _next() async {
    if (_busy || _voice.busy || _phase != 'score') return;
    final score = parseJapaneseScore(_score.text) ?? 50;
    setState(() {
      _score.text = '$score';
      _phase = 'choice';
      _voiceField = null;
    });
    _focus.unfocus();
    await _persistDraft();
  }

  Future<void> _chooseVoice() async {
    if (_busy || _voice.busy || _phase != 'choice') return;
    setState(() => _phase = 'content');
    await _persistDraft();
    if (mounted) await _toggleVoice('content');
  }

  Future<void> _skipContent() async {
    if (_busy) return;
    if (_content.text.isEmpty) {
      final restored = widget.restored?['content'] as String? ?? '';
      final existing = widget.entry?.content ?? '';
      if (restored.isNotEmpty || existing.isNotEmpty) {
        _content.text = restored.isNotEmpty ? restored : existing;
      }
    }
    await _save();
  }

  Future<void> _save() async {
    if (_busy || _leaving || !{'choice', 'content', 'error'}.contains(_phase)) {
      return;
    }
    _cancelIdle();
    setState(() {
      _busy = true;
      _saveError = null;
      _phase = 'saving';
    });
    await _stop();
    _voiceField = null;
    _focus.unfocus();
    _draftEpoch++;
    _draftTimer?.cancel();
    await _draftWrites;
    final now = DateTime.now().toUtc().toIso8601String();
    final score = parseJapaneseScore(_score.text)!;
    if (_comment == null || _reactionScore != score) {
      _comment = widget.catalog.reaction(_character, score);
      _reactionScore = score;
    }
    final old = widget.entry;
    final entry = _saveCandidate ??= DiaryEntry({
      ...?old?.fields,
      'id': old?.id ?? 'flutter-${DateTime.now().microsecondsSinceEpoch}',
      'targetDate': widget.date,
      'score': parseJapaneseScore(_score.text),
      'content': _content.text,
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
      if (mounted) {
        setState(() => _phase = 'complete');
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _armIdle();
        });
      }
      unawaited(widget.ads.preloadInterstitial());
    } catch (_) {
      if (mounted) {
        setState(() {
          _phase = 'error';
          _saveError = '保存できませんでした。入力内容は残っています。日記が更新されている場合は読み直してください。';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _back() async {
    if (_busy || _leaving || _phase == 'complete') return;
    await _stop();
    _voiceField = null;
    if (!mounted) return;
    if (_phase == 'content' || _phase == 'error') {
      setState(() {
        _phase = 'choice';
        _saveError = null;
      });
      await _persistDraft();
      return;
    }
    if (_phase == 'choice') {
      setState(() => _phase = 'score');
      await _persistDraft();
      return;
    }
    if (!await pause() || !mounted) return;
    setState(() => _allowPop = true);
    if (widget.inline) {
      widget.onReturnHome?.call();
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _home() async {
    if (_leaving ||
        _busy ||
        _phase != 'complete' ||
        !_visible ||
        !_foreground) {
      return;
    }
    _cancelIdle();
    _leaving = true;
    setState(() => _busy = true);
    try {
      await widget.ads.returnHome(
        canPresent: () =>
            mounted &&
            _foreground &&
            _visible &&
            _phase == 'complete' &&
            _leaving,
      );
    } catch (_) {
      /* Diary is already saved. */
    }
    if (mounted) _finishHome();
  }

  Future<bool> pause() async {
    _cancelIdle();
    if (_busy || _leaving) return false;
    _leaving = true;
    try {
      await _stop();
      _voiceField = null;
      _focus.unfocus();
      _draftTimer?.cancel();
      if (_phase != 'complete' &&
          (_score.text.isNotEmpty ||
              _content.text.isNotEmpty ||
              _draftError != null)) {
        await _persistDraft();
      }
      if (_draftError != null) return false;
      _visible = false;
      return true;
    } finally {
      _leaving = false;
    }
  }

  void _selectScore(int value) {
    if (_busy) return;
    setState(() => _score.text = '${value.clamp(0, 100)}');
  }

  Widget _controls() {
    final score = parseJapaneseScore(_score.text) ?? 50;
    if (_phase == 'score') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: (MediaQuery.textScalerOf(context).scale(32) * 1.2).clamp(
              48.0,
              double.infinity,
            ),
            child: Row(
              children: [
                IconButton(
                  key: const ValueKey('score-minus'),
                  tooltip: '1点下げる',
                  onPressed: _busy || score == 0
                      ? null
                      : () => _selectScore(score - 1),
                  icon: const Icon(Icons.remove),
                ),
                Expanded(
                  child: Text(
                    '$score点',
                    key: const ValueKey('score-value'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize:
                          MediaQuery.sizeOf(context).width < 350 ||
                              MediaQuery.textScalerOf(context).scale(1) > 1.3
                          ? 20
                          : 32,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('score-plus'),
                  tooltip: '1点上げる',
                  onPressed: _busy || score == 100
                      ? null
                      : () => _selectScore(score + 1),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          ),
          Expanded(
            child: Slider(
              key: const ValueKey('score-slider'),
              min: 0,
              max: 100,
              divisions: 100,
              label: '$score点',
              value: score.toDouble(),
              onChanged: _busy ? null : (v) => _selectScore(v.round()),
            ),
          ),
          SizedBox(
            height: 56,
            child: FilledButton(
              onPressed: _busy ? null : _next,
              child: const Text('この点数で次へ'),
            ),
          ),
        ],
      );
    }
    if (_phase == 'choice') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('choose-voice'),
                    onPressed: _busy ? null : _chooseVoice,
                    icon: const Icon(Icons.mic_none),
                    label: const Text('音声入力'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('choose-manual'),
                    onPressed: _busy ? null : _manualContent,
                    icon: const Icon(Icons.keyboard_outlined),
                    label: const Text('手入力'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: OutlinedButton(
              key: const ValueKey('skip-content'),
              onPressed: _busy ? null : _skipContent,
              child: const Text('日記は書かない'),
            ),
          ),
        ],
      );
    }
    if (_phase == 'content') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: FixedTextPages(
              key: const ValueKey('content-preview'),
              followEnd: _voice.active,
              text:
                  _draftError ??
                  _voice.message ??
                  (_content.text.isEmpty ? 'マイクを押して話してください' : _content.text),
            ),
          ),
          SizedBox(
            height: 56,
            child: Row(
              children: [
                IconButton(
                  tooltip: _voice.active ? '音声入力を停止' : '話して入力',
                  onPressed: _busy || _voice.busy
                      ? null
                      : () => _toggleVoice('content'),
                  icon: Icon(
                    _voice.active ? Icons.stop_circle_outlined : Icons.mic_none,
                  ),
                ),
                TextButton(
                  onPressed: _busy || _voice.busy ? null : _back,
                  child: const Text('入力方法'),
                ),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('finish-content'),
                    onPressed: _busy || _voice.busy ? null : _save,
                    child: const Text('入力を終える'),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    if (_phase == 'saving') return const Center(child: Text('保存しています…'));
    if (_phase == 'error') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: FixedTextPages(text: _content.text)),
          SizedBox(
            height: 56,
            child: FilledButton(
              key: const ValueKey('retry-save'),
              onPressed: _busy ? null : _save,
              child: const Text('もう一度保存する'),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 48,
          child: Row(
            children: [
              const SizedBox(width: 64),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '$score点',
                      key: const ValueKey('result-score'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize:
                            MediaQuery.sizeOf(context).width < 350 ||
                                MediaQuery.textScalerOf(context).scale(1) > 1.3
                            ? 20
                            : 32,
                        height: 1,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Text(
                      '3秒後にホームへ',
                      style: TextStyle(fontSize: 9, height: 1.1),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 64,
                height: 48,
                child: TextButton(
                  key: const ValueKey('result-home'),
                  onPressed: _busy ? null : _home,
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  child: const Text('ホームへ', style: TextStyle(fontSize: 10)),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            key: const ValueKey('result-content-frame'),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: DiaryTheme.colours(context).card,
              border: Border.all(color: DiaryTheme.colours(context).border),
              borderRadius: BorderRadius.circular(12),
            ),
            child: FixedTextPages(
              text: _content.text.isEmpty ? '本文はありません' : _content.text,
              onInteraction: _armIdle,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _manualContent() async {
    if (_busy || _voice.busy || _phase != 'choice') return;
    // Existing manual editing remains available while the keyboard policy is
    // resolved. It never changes score input or discards the full transcript.
    setState(() => _phase = 'content');
    await _stop();
    _voiceField = null;
    if (!mounted) return;
    await _persistDraft();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: TextField(
                  controller: _content,
                  focusNode: _focus,
                  maxLines: 5,
                  decoration: const InputDecoration(labelText: '日記の内容'),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('入力を終える'),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted) {
      setState(() {});
      await _persistDraft();
    }
  }

  @override
  Widget build(BuildContext context) {
    final message = switch (_phase) {
      'score' => _prompt(
        widget.date == dateKey(DateTime.now())
            ? 'askTodayScore'
            : 'askYesterdayScore',
      ),
      'choice' => _prompt('askDiaryContentChoice'),
      'content' || 'saving' || 'error' => _prompt('askContent'),
      _ => _comment ?? _prompt('saveCompleteMessages'),
    };
    final body = LayoutBuilder(
      builder: (context, constraints) {
        final scene = DiarySceneLayout.home(
          context,
          constraints.biggest,
          widget.catalog,
          _character,
          '日記を書く',
        );
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: scene.horizontalPadding,
            vertical: scene.verticalPadding,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: scene.portraitHeight,
                child: CharacterPortrait(
                  key: const ValueKey('editor-portrait'),
                  catalog: widget.catalog,
                  id: _character,
                  height: scene.portraitHeight,
                  expression: _phase == 'complete'
                      ? (parseJapaneseScore(_score.text)! >= 80
                            ? 'happy'
                            : parseJapaneseScore(_score.text)! <= 40
                            ? 'worry'
                            : 'normal')
                      : 'normal',
                  assetPath: widget.catalog.displayId(_character) == 'miria'
                      ? 'assets/characters/miria-approved/miria_${_phase == 'complete' ? (parseJapaneseScore(_score.text)! >= 80
                                  ? 'joy'
                                  : parseJapaneseScore(_score.text)! <= 40
                                  ? 'concern'
                                  : 'normal') : 'normal'}.png'
                      : null,
                ),
              ),
              SizedBox(height: scene.gap),
              SizedBox(
                height: scene.bubbleHeight,
                child: SpeechBubble(
                  key: const ValueKey('editor-comment'),
                  compact: scene.compact,
                  name: widget.catalog.name(_character),
                  text: _saveError ?? _draftError ?? message,
                ),
              ),
              SizedBox(height: scene.gap),
              SizedBox(height: scene.actionHeight, child: _controls()),
            ],
          ),
        );
      },
    );
    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_phase == 'complete' ? _home() : _back());
      },
      child: Listener(
        onPointerDown: (_) => _cancelIdle(),
        onPointerMove: (_) => _cancelIdle(),
        onPointerUp: (_) => _armIdle(),
        onPointerCancel: (_) => _armIdle(),
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, _) {
            _armIdle();
            return KeyEventResult.ignored;
          },
          child: widget.inline
              ? _withBack(body)
              : Scaffold(body: SafeArea(child: _withBack(body))),
        ),
      ),
    );
  }

  Widget _withBack(Widget body) => Stack(
    fit: StackFit.expand,
    children: [
      body,
      if (!{'complete', 'saving'}.contains(_phase))
        Positioned(
          top: 0,
          left: 0,
          width: 48,
          height: 48,
          child: IconButton(
            key: const ValueKey('editor-back'),
            tooltip: '戻る',
            onPressed: _busy || _voice.busy ? null : _back,
            icon: const Icon(Icons.arrow_back),
          ),
        ),
    ],
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftTimer?.cancel();
    _cancelIdle();
    _voice.removeListener(_onVoice);
    _voice.dispose();
    _score.dispose();
    _content.dispose();
    _focus.dispose();
    super.dispose();
  }
}
