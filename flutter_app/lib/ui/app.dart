import '../services/connection_access.dart';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart' show PlatformException;

import 'package:flutter/gestures.dart' show kLongPressTimeout;

import '../services/banner_guard.dart';

import '../domain/home_speech.dart';
import '../domain/diary_speech.dart';

import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../data/backup_data.dart';
import '../services/backup_service.dart';
import 'backup_page.dart';
import '../domain/models.dart';
import '../services/ads.dart';
import '../services/diary_prompts.dart';
import 'reminder_settings.dart';
import '../services/voice_input.dart';
import '../services/premium_access.dart';
import '../services/subscription.dart';
import '../services/character_access.dart';
import 'theme.dart';
import 'theme_catalog.dart' show calendarInk, uiContrast, uiForeground;
import '../domain/japan_holidays.dart';
import '../domain/monthly_scores.dart';
import 'fixed_pages.dart';
import 'guide.dart';
import 'diary_navigation.dart';
import 'input_modal.dart';
import 'diary_scene.dart';
import 'theme_settings.dart';
import 'settings_support.dart';
import 'diagnostic_dialog.dart';
import 'terms.dart';
import '../domain/ui_theme.dart';

part 'monthly_analysis.dart';
part 'launch_cover.dart';
part 'diary_body.dart';

class DiaryApp extends StatefulWidget {
  const DiaryApp({
    super.key,
    required this.store,
    required this.catalog,
    required this.ads,
    this.network,
    this.launchElapsed,
    this.clock = DateTime.now,
  });
  final Future<bool> Function()? network;
  final DiaryStore store;
  final CharacterCatalog catalog;
  final AdsGateway ads;
  final Duration Function()? launchElapsed;
  final DateTime Function() clock;
  @override
  State<DiaryApp> createState() => _DiaryAppState();
}

class _ConnectionNotice extends StatelessWidget {
  const _ConnectionNotice(this.access);
  final DiaryConnection access;

  @override
  Widget build(BuildContext context) {
    final colours = DiaryTheme.colours(context);
    return Material(
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, bounds) {
            final compact = bounds.maxHeight < 580;
            final gap = compact ? 10.0 : 18.0;
            Widget fit(Widget child) =>
                FittedBox(fit: BoxFit.scaleDown, child: child);
            Widget plan(bool premium, String title, String detail) => Expanded(
              flex: 10,
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.all(compact ? 8 : 16),
                decoration: BoxDecoration(
                  color: premium ? colours.selected : colours.card,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: colours.border),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      flex: 3,
                      child: fit(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              premium
                                  ? Icons.workspace_premium_outlined
                                  : Icons.wifi_rounded,
                              size: 26,
                            ),
                            const SizedBox(width: 8),
                            Semantics(
                              header: true,
                              child: Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(height: compact ? 5 : 12),
                    Flexible(
                      flex: 5,
                      child: fit(
                        Text(
                          detail,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 17,
                            height: compact ? 1.3 : 1.55,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 14 : 22,
                    vertical: gap,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        flex: 10,
                        child: fit(
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.wifi_off_rounded,
                                size: compact ? 36 : 58,
                              ),
                              SizedBox(height: compact ? 4 : 12),
                              const Text(
                                'インターネットに\n接続してください',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(height: gap),
                      plan(false, '無料プラン', '日記を使うには\nインターネット接続が必要です'),
                      SizedBox(height: gap),
                      plan(true, 'プレミアムプラン', '最大3日間（72時間）\nオフラインで使えます'),
                      SizedBox(height: gap),
                      SizedBox(
                        height: compact ? 54 : 64,
                        child: FilledButton.icon(
                          onPressed: access.checking
                              ? null
                              : () => access.check(),
                          icon: const Icon(Icons.refresh_rounded),
                          label: Text(
                            access.checking ? '確認中' : '再試行',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontSize: 19,
                                  fontWeight: FontWeight.bold,
                                  color: Theme.of(context)
                                      .filledButtonTheme
                                      .style
                                      ?.foregroundColor
                                      ?.resolve({}),
                                ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DiaryAppState extends State<DiaryApp> {
  late final connection = widget.network == null
      ? null
      : DiaryConnection(widget.network!, subscription, clock: widget.clock);

  @override
  void dispose() {
    connection?.dispose();
    super.dispose();
  }

  Widget _cover(Widget child) {
    final access = connection;
    if (access == null) return child;
    return ListenableBuilder(
      listenable: access,
      child: child,
      builder: (context, body) {
        final blocked = access.blocked;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: blocked,
              child: Offstage(offstage: blocked, child: body),
            ),
            if (blocked)
              if (access.checking)
                const Material(child: Center(child: Text('確認中')))
              else
                _ConnectionNotice(access),
          ],
        );
      },
    );
  }

  late final _guard = widget.ads is DiaryAds
      ? (widget.ads as DiaryAds).guard
      : null;
  late final _root = <NavigatorObserver>[
    if (_guard != null) BannerObserver(_guard),
  ];
  UiThemeKind? _theme;
  void _preview(UiThemeKind? kind) {
    if (mounted) setState(() => _theme = kind);
  }

  void _syncTheme() {
    if (!mounted) return;
    setState(() => _theme = effectiveTheme(widget.store.state.settings));
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorObservers: _root,
    builder: (_, child) => BannerScope(guard: _guard, child: _cover(child!)),
    title: 'おしゃべり日記',
    debugShowCheckedModeBanner: false,
    theme: DiaryTheme.forKind(_theme),
    locale: const Locale('ja'),
    supportedLocales: const [Locale('ja')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: DiaryShell(
      connection: connection,
      store: widget.store,
      catalog: widget.catalog,
      ads: widget.ads,
      clock: widget.clock,
      launchElapsed: widget.launchElapsed,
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
    this.connection,
    this.onSettingsChanged,
    this.launchElapsed,
    this.clock = DateTime.now,
  });
  final DiaryStore store;
  final CharacterCatalog catalog;
  final AdsGateway ads;
  final DiaryConnection? connection;
  final VoidCallback? onSettingsChanged;
  final Duration Function()? launchElapsed;
  final DateTime Function() clock;
  @override
  State<DiaryShell> createState() => _DiaryShellState();
}

class _DiaryShellState extends State<DiaryShell> with WidgetsBindingObserver {
  (String, String, HomeLine)? _visit;
  final _homeCopy = <HomeLine, String>{};
  Timer? _introTimer;
  Object? _greetingToken;
  Future<void>? _portraits;
  (String, double, double)? _portraitKey;
  late bool _launching = widget.launchElapsed != null;
  (String, bool)? _preparedHome;
  bool _portraitDeadline = false;
  bool _keepInitialSpace = false;
  bool _needsChoice = false;
  bool _automaticChoice = false;
  bool _choosing = false;
  bool _preparingFirstHome = false;
  Timer? _firstHomeDeadline;
  bool _settlingRestore = false;
  Timer? _restoreTransition;

  bool _savingInitialChoice = false;

  Future<void> _finishChoice({required bool restored}) async {
    if (!_choosing || _savingInitialChoice) return;
    if (!restored && !_automaticChoice && widget.store.needsInitialChoice) {
      setState(() => _savingInitialChoice = true);
      try {
        await widget.store.startFresh();
      } catch (_) {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
            content: const Text('設定を保存できませんでした\nもう一度お試しください'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('閉じる'),
              ),
            ],
          ),
        );
        return;
      } finally {
        if (mounted) setState(() => _savingInitialChoice = false);
      }
      if (!mounted) return;
    }
    _awaitingFirstAccess = _checkingAccess;
    if (restored) {
      _restoredBackup();
      // Let the confirmation route close and the restored theme finish changing
      // behind the opaque surface, even with an already cached portrait.
      _settlingRestore = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _restoreTransition = Timer(kThemeAnimationDuration, () {
          if (mounted) setState(() => _settlingRestore = false);
        });
      });
    }
    setState(() {
      _needsChoice = _choosing = false;
      _preparingFirstHome = true;
      _preparedHome = null;
      _portraitDeadline = false;
    });
    _firstHomeDeadline = Timer(const Duration(milliseconds: 900), () {
      if (mounted && _preparingFirstHome) {
        setState(() => _portraitDeadline = true);
      }
    });
  }

  void _endPortraitWait() {
    if (!mounted || !_launching || !_accessForeground) return;
    setState(() => _portraitDeadline = true);
  }

  void _revealDiary() {
    setState(() {
      _keepInitialSpace =
          subscription.configured &&
          !subscription.checked &&
          !subscription.active;
      _launching = false;
    });
  }

  bool _startGreeting = false;

  void _homeDecoded(String id, bool paid) {
    final frame = (id, paid);
    if (!_launching || _preparedHome == frame) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _launching &&
          _preparedHome != frame &&
          _visit?.$2 == id &&
          subscription.active == paid) {
        setState(() => _preparedHome = frame);
      }
    });
  }

  void _showHome() {
    if (!mounted || !_launching || !_accessForeground || !_loaded) return;
    if (!_homeReady) return;
    widget.connection?.reveal();
    if (widget.connection?.blocked == true) return;
    if (_needsChoice) {
      setState(() => _choosing = true);
      return;
    }
    _firstHomeDeadline?.cancel();
    _preparingFirstHome = false;
    _revealDiary();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _afterLaunch();
    });
  }

  bool get _homeReady {
    if (!_loaded || _settlingRestore) return false;
    if (_needsChoice) return true;
    final id = _launchHomeId;
    // A pending entitlement uses the real home without a substitute character.
    return id == null ||
        _preparedHome == (id, subscription.active) ||
        _portraitDeadline;
  }

  String? get _launchHomeId {
    if (!_loaded) return null;
    final settings = widget.store.state.settings;
    final id = widget.catalog.displayId(
      effectiveSelected(settings, now: widget.clock()),
    );
    return _waitingForSelection(settings, id) ? null : id;
  }

  bool _waitingForSelection(DiarySettings settings, String id) {
    final saved = settings.fields['selectedCharacterId'];
    return _awaitingFirstAccess &&
        saved is String &&
        widget.catalog.displayId(saved) != id;
  }

  String _homeFace = 'normal';

  void _endIntro() {
    _greetingToken = null;
    _introTimer?.cancel();
    _introTimer = null;
  }

  // One in-memory reaction. Neither the body nor the text is added to storage.
  (DiaryEntry, String, String)? _todayReaction;

  void _rememberReaction(DiaryEntry entry, String id, String message) {
    if (entry.date != targetDate(widget.clock()) || id != _selected) return;
    _todayReaction = (entry, id, message);
    _endIntro();
    _startGreeting = false;
  }

  void _checkReaction() {
    final last = _todayReaction;
    if (last == null) return;
    final current = widget.store.state.entries[targetDate(widget.clock())];
    final entry = last.$1;
    if (current == null ||
        current.date != entry.date ||
        current.id != entry.id ||
        current.updatedAt != entry.updatedAt ||
        current.score != entry.score ||
        current.content != entry.content ||
        last.$2 != _selected) {
      _todayReaction = null;
    }
  }

  String _homeMessage(DateTime now, String id, DiaryState state) {
    // IndexedStack also builds hidden tabs. Only a visible home starts a visit.
    if (_tab != 0 || !_accessForeground) return '';
    final today = state.entries[dateKey(now)];
    final situation = DiarySpeech.forDay(id, now, today);
    final greeting = situation.homeKind(DiaryMoment.greeting, state.entries)!;
    final visit = (dateKey(now), id, greeting);
    if (_visit != visit) {
      _endIntro();
      _visit = visit;
      _homeCopy.clear();
      _startGreeting = true;
    }
    final last = _todayReaction;
    if (last != null && last.$2 == id) {
      _endIntro();
      _startGreeting = false;
      _homeFace = resultExpression(last.$1.score);
      return situation.response(
        widget.catalog,
        DiaryMoment.returning,
        retained: last.$3,
      );
    }
    if (_startGreeting && !_launching) {
      _startGreeting = false;
      final token = _greetingToken = Object();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _greetingToken != token) return;
        _introTimer = Timer(const Duration(seconds: 2), () async {
          await _portraits;
          if (!mounted || _greetingToken != token || _visit != visit) return;
          setState(_endIntro);
        });
      });
    }
    final kind = situation.homeKind(
      _startGreeting || _greetingToken != null
          ? DiaryMoment.greeting
          : DiaryMoment.home,
      state.entries,
    );
    if (kind == null) {
      final message = situation.response(widget.catalog, DiaryMoment.home);
      _rememberReaction(today!, id, message);
      _homeFace = resultExpression(today.score);
      return message;
    }
    final line = _homeCopy.putIfAbsent(kind, () {
      final lines = homeLines[id]![kind]!;
      return widget.catalog.pick(
        id,
        'home-$kind',
        lines,
        after: _homeCopy[greeting],
      );
    });
    _homeFace = homeExpression(
      kind,
      id,
      line,
      state.entries[dateKey(now)]?.score,
    );
    return line;
  }

  int _tab = 0;
  bool _inputOverlayActive = false, _bannerSuppressed = false;
  Timer? _accessTimer;
  Timer? _homeBoundary;

  // Local calendar boundaries also handle a short or long day around DST.
  void _scheduleHomeBoundary() {
    _homeBoundary?.cancel();
    if (!_accessForeground || !_loaded) return;
    final now = widget.clock().toLocal();
    final hour = [5, 11, 17, 24].firstWhere((h) => h > now.hour);
    final next = DateTime(now.year, now.month, now.day, hour);
    _homeBoundary = Timer(next.difference(now), () {
      if (!mounted || !_accessForeground) return;
      setState(() {});
      _syncReminder();
      _scheduleHomeBoundary();
    });
  }

  bool _refreshingAccess = false, _accessForeground = true;
  Future<void> _refreshAccess() async {
    _accessTimer?.cancel();
    if (!_loaded || !mounted || !_accessForeground || _refreshingAccess) return;
    _refreshingAccess = true;
    try {
      if (subscription.canPersistFallback &&
          !hasPremium(widget.store.state.settings) &&
          selectedRewardExpired(
            widget.store.state.settings,
            now: widget.clock(),
          )) {
        await widget.store.updateSettings(
          (current) =>
              subscription.canPersistFallback &&
                  !hasPremium(current) &&
                  selectedRewardExpired(current, now: widget.clock())
              ? {
                  'selectedCharacterId': regularSelected(
                    current,
                    now: widget.clock(),
                  ),
                }
              : {},
        );
        widget.onSettingsChanged?.call();
      }
    } catch (_) {
      // The derived access state still expires; raw input and failed write stay
      // intact. Resume or another selection retries the atomic preference write.
    } finally {
      _refreshingAccess = false;
    }
    if (!mounted || !_accessForeground) return;
    setState(() {});
    _syncReminder();
    final expiry = nextRewardExpiry(
      widget.store.state.settings,
      widget.clock(),
    );
    if (expiry != null) {
      _accessTimer = Timer(
        expiry.difference(widget.clock().toUtc()),
        _refreshAccess,
      );
    }
  }

  final _review = ReviewRequest();
  int _reviewEpoch = 0;
  bool _noticePending = false;
  void _syncReminder() {
    if (_loaded && mounted) {
      unawaited(syncReminder(widget.store.state, widget.clock()));
    }
  }

  Future<void> _notificationHome() async {
    _noticePending = true;
    if (_launching) return;
    _reviewEpoch++;
    if (!mounted ||
        !_loaded ||
        !_accessForeground ||
        _switching ||
        _backupBlocked) {
      return;
    }
    if (_inputOverlayActive) {
      // The input route owns the live buffer. Its normal back handler first
      // persists the draft and refuses to close on an I/O failure.
      await Navigator.of(context, rootNavigator: true).maybePop();
      return;
    }
    final editor = _editorKey.currentState;
    if (editor != null && !await editor.pause()) return;
    if (!mounted || !_accessForeground) return;
    _noticePending = false;
    Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
    _navigatorKey.currentState?.popUntil((r) => r.isFirst);
    setState(() {
      _editor = null;
      _viewEntry = null;
      _viewCanManage = false;
      _tab = 0;
    });
  }

  void _reviewOnHome() {
    final epoch = ++_reviewEpoch;
    bool safe() {
      final ads = widget.ads;
      return mounted &&
          _loaded &&
          _accessForeground &&
          widget.connection?.blocked != true &&
          epoch == _reviewEpoch &&
          !_noticePending &&
          !_switching &&
          _tab == 0 &&
          _editor == null &&
          _viewEntry == null &&
          !_inputOverlayActive &&
          !_showingAnalysis &&
          !Navigator.of(context, rootNavigator: true).canPop() &&
          _navigatorKey.currentState?.canPop() == false &&
          (ads is! DiaryAds || !ads.reviewBlocked);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (safe()) {
        unawaited(
          BannerScope.system(context, () async {
            if (safe()) {
              await _review.afterSave(widget.store, widget.clock(), safe);
            }
          }),
        );
      }
    });
  }

  final _revision = ValueNotifier<int>(0);
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _revision.value++;
    if (_editor == null || _tab != 0) widget.connection?.edit(false);
  }

  GlobalKey<BackupPageState>? _backupKey;
  bool get _backupBlocked => _backupKey?.currentState?.blocked ?? false;
  Future<void> _openBackup() async {
    final nav = _navigatorKey.currentState;
    if (nav == null || _backupKey != null) return;
    final key = _backupKey = GlobalKey<BackupPageState>();
    try {
      final route = MaterialPageRoute<void>(
        builder: (_) => BackupPage(
          key: key,
          store: widget.store,
          onRestore: _restoredBackup,
          onSaved: () {
            if (mounted) setState(() {});
          },
        ),
      );
      await nav.push(route);
      await route.completed;
    } finally {
      _backupKey = null;
      if (mounted && _noticePending) unawaited(_notificationHome());
    }
  }

  final _settingsKey = GlobalKey<_DiarySettingsPageState>();
  bool _showingAnalysis = false;
  Future<void> _analysis(DateTime month) async {
    if (_showingAnalysis || _tab != 1) return;
    _showingAnalysis = true;
    try {
      final state = widget.store.state;
      if (!hasPremium(state.settings)) {
        final join = await showPremiumOffer(context, 'データ分析');
        if (join == true && mounted && _tab == 1) {
          await _settingsKey.currentState?._openPlan();
        }
        return;
      }
      final now = widget.clock();
      final scores = MonthlyScores(month, state.entries, now);
      final id = widget.catalog.displayId(
        effectiveSelected(state.settings, now: now),
      );
      final route = CupertinoPageRoute<void>(
        builder: (_) => _AnalysisPage(
          scores: scores,
          catalog: widget.catalog,
          id: id,
          store: widget.store,
          selectTab: (index) async {
            await _selectTab(index);
            return mounted && _tab == index;
          },
        ),
      );
      await Navigator.of(context, rootNavigator: true).push(route);
      await route.completed;
    } finally {
      _showingAnalysis = false;
    }
  }

  Widget _characterPage({required bool active, bool pushed = false}) =>
      Scaffold(
        key: pushed ? const ValueKey('plan-character-page') : null,
        appBar: AppBar(title: const Text('キャラクター')),
        body: SafeArea(
          bottom: false,
          child: CharacterPicker(
            active: active,
            accessChanges: _revision,
            store: widget.store,
            catalog: widget.catalog,
            ads: widget.ads,
            clock: widget.clock,
            onChange: () {
              setState(() {});
              unawaited(_refreshAccess());
            },
          ),
        ),
      );
  void _openPlanCharacters() {
    _navigatorKey.currentState?.push(
      CupertinoPageRoute<void>(
        builder: (_) => _characterPage(active: true, pushed: true),
      ),
    );
  }

  Widget _tabs(BuildContext context) {
    _checkReaction();
    final state = widget.store.state;
    Widget page(String title, Widget child) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(bottom: false, child: child),
    );
    return IndexedStack(
      index: _tab,
      children: [
        Scaffold(
          resizeToAvoidBottomInset: false,
          body: SafeArea(
            bottom: false,
            child:
                _editor?.call() ??
                (_viewEntry == null ? _home() : _savedView()),
          ),
        ),
        DiaryCalendar(
          clock: widget.clock,
          entries: state.entries,
          onAnalysis: _analysis,
          onDate: (date) => _detail(date, canManage: true),
        ),
        _characterPage(active: _tab == 2),
        page(
          '設定',
          DiarySettingsPage(
            key: _settingsKey,
            chooseCharacter: _openPlanCharacters,
            active: _tab == 3,
            ads: widget.ads is DiaryAds ? widget.ads as DiaryAds : null,
            clock: widget.clock,
            store: widget.store,
            onChange: () {
              if (!mounted) return;
              // Only subscription changes invalidate ad stock. Saving a
              // colour or notification setting keeps the accepted banner.
              widget.onSettingsChanged?.call();
              setState(() {});
              unawaited(_refreshAccess());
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
  DiaryEditor Function()? _editor;
  String get _selected => widget.catalog.displayId(
    effectiveSelected(widget.store.state.settings, now: widget.clock()),
  );
  (String, String)? _viewReaction;
  DiaryEntry? _viewEntry;
  bool _viewCanManage = false;
  var _editorKey = GlobalKey<_DiaryEditorState>();
  late final _observers = <NavigatorObserver>[
    if (widget.ads is DiaryAds)
      BannerObserver((widget.ads as DiaryAds).guard, nested: true),
  ];
  final _navigatorKey = GlobalKey<NavigatorState>();
  bool _switching = false;
  Future<void> _selectTab(int tab) async {
    if (_switching || _backupBlocked) return;
    _reviewEpoch++;
    _switching = true;
    try {
      final editor = _editorKey.currentState;
      if (tab == 0 && editor?.hasSavedResult == true) {
        _navigatorKey.currentState?.popUntil((r) => r.isFirst);
        await editor!.homeFromNavigation();
        return;
      }
      if (_editor != null && !await (editor?.pause() ?? Future.value(true))) {
        return;
      }
      _navigatorKey.currentState?.popUntil((r) => r.isFirst);
      if (mounted) {
        setState(() {
          if (tab != 0 || _editor != null || _viewEntry != null) {
            _keepInitialSpace = false;
          }
          if (tab != 0) _endIntro();
          _tab = tab;
          _viewEntry = null;
          _viewCanManage = false;
          if (tab == 0) _editor = null;
        });
        if (tab != 0) editor?.setVisible(false);
      }
    } finally {
      _switching = false;
      if (_noticePending && mounted) unawaited(_notificationHome());
    }
  }

  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    promptChannel.setMethodCallHandler((call) async {
      if (call.method == 'canReview') return _review.canLaunch;
      if (call.method == 'home') await _notificationHome();
      return null;
    });
    widget.connection?.addListener(_connectionChanged);
    if (!_launching) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.connection?.reveal();
      });
    }
    subscription.addListener(_membership);
    _open();
  }

  // Only the first access check can defer a greeting. Later refreshes must
  // never replace a visible home with a loading state.
  bool _awaitingFirstAccess = false;
  bool get _checkingAccess =>
      subscription.configured &&
      subscription.busy &&
      !subscription.checked &&
      !subscription.active;

  bool? _previousPaid, _previousAdBlock, _previousVerification;
  void _membership() {
    if (!mounted || !_loaded) return;
    final paid = subscription.active;
    final block = subscription.suppressAds;
    final verifying = subscription.verifyingFree;
    final firstDecision = _awaitingFirstAccess && !_checkingAccess;
    if (firstDecision) _awaitingFirstAccess = false;
    if (!firstDecision &&
        _previousPaid == paid &&
        _previousAdBlock == block &&
        _previousVerification == verifying) {
      return;
    }
    _previousVerification = verifying;
    _previousPaid = paid;
    _previousAdBlock = block;
    if (widget.ads is DiaryAds) (widget.ads as DiaryAds).entitlementChanged();
    widget.onSettingsChanged?.call();
    setState(() {});
    unawaited(_refreshAccess());
  }

  void _restoredBackup() {
    if (!mounted) return;
    setState(() {
      _editor = null;
      _viewEntry = null;
      _visit = null;
      _todayReaction = null;
      _homeCopy.clear();
    });
    widget.onSettingsChanged?.call();
    _syncReminder();
    unawaited(_refreshAccess());
  }

  Future<void> _open() async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      // Overlap account/history verification with migration and diary IO.
      if (_launching) unawaited(subscription.refresh());
      await widget.store.open();
      unawaited(BackupService(widget.store).reconcile());
      if (mounted) {
        if (!_launching) unawaited(subscription.refresh());
        _awaitingFirstAccess = _checkingAccess;
        widget.onSettingsChanged?.call();
        final state = widget.store.state;
        _automaticChoice = backupDue(state);
        _needsChoice =
            _automaticChoice ||
            (widget.store.firstLaunch &&
                state.entries.isEmpty &&
                state.drafts.isEmpty);
        if (_needsChoice && !_launching) _launching = _choosing = true;
        setState(() => _loaded = true);
        if (!_launching) _afterLaunch();
        _scheduleHomeBoundary();
        unawaited(_refreshAccess());
      }
    } catch (error) {
      if (mounted) {
        final code =
            error is PlatformException &&
                RegExp(r'^A1[0-7]$').hasMatch(error.code)
            ? error.code
            : widget.store.openStage;
        setState(() {
          _launching = false;
          _error = '日記データを確認できませんでした\n元のデータは変更していません\nもう一度お試しください';
          if (Platform.isAndroid) _error = '$_error\n確認コード $code';
        });
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _afterLaunch() {
    unawaited(() async {
      try {
        final tapped = await promptChannel.invokeMethod<bool>('ready');
        if (mounted && (tapped == true || _noticePending)) {
          await _notificationHome();
        }
      } catch (_) {
        /* Startup must remain usable without platform channels. */
      }
    }());
    _prepareAds();
  }

  bool _wasBlocked = false;
  void _connectionChanged() {
    final blocked = widget.connection!.blocked;
    if (_wasBlocked == blocked) return;
    _wasBlocked = blocked;
    if (blocked) {
      if (widget.ads is DiaryAds) (widget.ads as DiaryAds).suspendAds();
    } else if (_accessForeground) {
      if (_launching && !_choosing) _showHome();
      _prepareAds();
    }
  }

  void _prepareAds() {
    if (widget.connection?.blocked == true) return;
    if (_launching || !_accessForeground) return;
    final ads = widget.ads;
    if (_loaded && ads is DiaryAds) {
      ads.start();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _accessForeground = state == AppLifecycleState.resumed;
    if (!_accessForeground) {
      _reviewEpoch++;
      _endIntro();
    }
    if (_accessForeground && _noticePending) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _noticePending) unawaited(_notificationHome());
      });
    }
    _scheduleHomeBoundary();
    if (_accessForeground && _loaded) setState(() {});
    widget.connection?.foreground(_accessForeground);
    subscription.foreground(_accessForeground);
    if (!_accessForeground && widget.ads is DiaryAds) {
      (widget.ads as DiaryAds).suspendAds();
    }
    if (_accessForeground) {
      _prepareAds();
      unawaited(_refreshAccess());
    } else {
      _accessTimer?.cancel();
    }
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
    _reviewEpoch++;
    final orphan = draft ?? widget.store.state.drafts[date];
    if (entry == null && orphan != null && orphan['baseUpdatedAt'] != null) {
      final recover = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('以前の下書きがあります'),
          content: const Text('削除した日記の下書きを使いますか？\n新しく書くとこの下書きは消えます'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('新しく書く'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('下書きを使う'),
            ),
          ],
        ),
      );
      if (!mounted || recover == null) return;
      try {
        await widget.store.resolveOrphan(date, orphan, recover: recover);
        draft = widget.store.state.drafts[date];
      } catch (_) {
        if (mounted) showError(context, '下書きを確認できませんでした\nもう一度お試しください');
        return;
      }
      if (!mounted) return;
    }
    if (widget.connection?.allowed == false) return;
    widget.connection?.edit(true);
    setState(() {
      _tab = 0;
      _viewEntry = null;
      _viewCanManage = false;
      if (subscription.active) _keepInitialSpace = false;
      _editorKey = GlobalKey<_DiaryEditorState>();
      final restored = draft ?? widget.store.state.drafts[date];
      _editor = () => DiaryEditor(
        clock: widget.clock,
        character: _selected,
        key: _editorKey,
        store: widget.store,
        catalog: widget.catalog,
        ads: widget.ads,
        date: date,
        entry: entry,
        restored: restored,
        inline: true,
        connection: widget.connection,
        onCommitted: () {
          widget.connection?.edit(false);
          _syncReminder();
          if (_noticePending) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _noticePending) unawaited(_notificationHome());
            });
          }
        },
        onResult: _rememberReaction,
        onSavedReturn: _reviewOnHome,
        onInputModalChanged: (active) {
          if (!active && _noticePending) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _noticePending) unawaited(_notificationHome());
            });
          }
          if (mounted) setState(() => _inputOverlayActive = active);
        },
        onBannerSuppressedChanged: (hidden) {
          if (mounted) setState(() => _bannerSuppressed = hidden);
        },
        onReturnHome: () {
          if (mounted) {
            _noticePending = false;
            setState(() {
              _editor = null;
              _keepInitialSpace = false;
              _tab = 0;
            });
          }
        },
      );
    });
    if (widget.ads is DiaryAds) unawaited(widget.ads.preloadInterstitial());
  }

  Future<void> _detail(String date, {bool canManage = false}) async {
    if (_switching || date.compareTo(targetDate(widget.clock())) > 0) return;
    final entry = widget.store.state.entries[date];
    if (entry == null) {
      await _edit(date);
      return;
    }
    if (_editor != null &&
        !await (_editorKey.currentState?.pause() ?? Future.value(true))) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _editor = null;
      _keepInitialSpace = false;
      _tab = 0;
      _viewEntry = entry;
      _viewReaction = null;
      _viewCanManage = canManage;
    });
  }

  Widget _savedView() {
    final entry = _viewEntry!;
    final id = _selected;
    if (_viewReaction?.$1 != id) {
      _viewReaction = (
        id,
        DiarySpeech.forDay(
          id,
          widget.clock(),
          entry,
        ).response(widget.catalog, DiaryMoment.reading),
      );
    }
    if (_tab == 0 && _accessForeground) {
      _rememberReaction(entry, id, _viewReaction!.$2);
    }
    return SavedDiaryView(
      character: id,
      message: _viewReaction!.$2,
      key: ValueKey((entry.id, entry.updatedAt, _viewCanManage)),
      catalog: widget.catalog,
      entry: entry,
      onBack: () => setState(() {
        _tab = _viewCanManage ? 1 : 0;
        _viewEntry = null;
        _viewCanManage = false;
      }),
      onEdit: !_viewCanManage ? null : () => _edit(entry.date, entry: entry),
      onDelete: !_viewCanManage ? null : () => _deleteViewed(entry),
    );
  }

  Future<void> _deleteViewed(DiaryEntry entry) async {
    final draft = widget.store.state.drafts[entry.date];
    final preserve = DiaryStore.modifiedDraft(entry, draft);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('日記を削除しますか？'),
        content: Text(
          preserve ? '編集中の下書きは残ります\n削除した日記は元に戻せません' : 'この操作は元に戻せません',
        ),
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
    if (confirmed != true ||
        !mounted ||
        !_viewCanManage ||
        _viewEntry != entry) {
      return;
    }
    try {
      await widget.store.delete(
        entry.date,
        entry.updatedAt,
        expectedDraft: draft,
      );
      _syncReminder();
      if (mounted) {
        setState(() {
          _viewEntry = null;
          _viewCanManage = false;
          _tab = 1;
        });
      }
    } catch (_) {
      if (mounted) showError(context, '削除できませんでした\n日記を読み直してお試しください');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.launchElapsed == null && !_launching) return _diary();
    final ready = _launching && _homeReady;
    if (_preparingFirstHome && ready && _accessForeground) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showHome());
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: _launching,
          child: ExcludeSemantics(
            excluding: _launching,
            child: IgnorePointer(
              ignoring: _launching,
              child: !_needsChoice && (_loaded || !_launching)
                  ? _diary()
                  : const SizedBox.expand(),
            ),
          ),
        ),
        if (_choosing || _preparingFirstHome)
          ColoredBox(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: _choosing
                ? AbsorbPointer(
                    absorbing: _savingInitialChoice,
                    child: BackupPage(
                      store: widget.store,
                      start: _automaticChoice ? BackupStart.save : null,
                      onStartFresh: () => _finishChoice(restored: false),
                      onRestore: () => _finishChoice(restored: true),
                    ),
                  )
                : const SizedBox.expand(),
          )
        else if (_launching)
          _LaunchCover(
            elapsed: widget.launchElapsed!,
            foreground: _accessForeground,
            homeReady: ready,
            onReady: _showHome,
            onPortraitDeadline: _endPortraitWait,
          ),
      ],
    );
  }

  Future<void> _recoverDiary() async {
    if (_opening) return;
    setState(() => _opening = true);
    var restored = false;
    try {
      final damaged = await widget.store.damagedGeneration();
      if (!mounted) return;
      final ok = await backupChannel
          .invokeMethod<bool>('authenticateRecovery')
          .timeout(const Duration(minutes: 1));
      if (!mounted || ok != true) return;
      restored =
          await Navigator.of(context, rootNavigator: true).push<bool>(
            MaterialPageRoute(
              builder: (route) => BackupPage(
                store: widget.store,
                start: BackupStart.restore,
                damaged: damaged,
                onRestore: () => Navigator.of(route).pop(true),
              ),
            ),
          ) ==
          true;
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'データと端末の本人確認を確認してください\n元のファイルは保全されます');
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
    if (mounted && restored) await _open();
  }

  Widget _diary() {
    if (!_loaded) {
      return Scaffold(
        appBar: AppBar(title: const Text('おしゃべり日記')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _error == null
                ? const CircularProgressIndicator()
                : SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 24),
                        FilledButton(
                          onPressed: _opening ? null : _open,
                          child: const Text('もう一度確認する'),
                        ),
                        if (widget.store.openStage == 'D11')
                          OutlinedButton(
                            onPressed: _opening ? null : _recoverDiary,
                            child: const Text('本人確認してバックアップから復元'),
                          ),
                      ],
                    ),
                  ),
          ),
        ),
      );
    }
    const slot = DiaryFooter.separatorHeight + DiaryAdBanner.reservedHeight;
    final footer = DiaryFooter(
      // Only verified access releases the slot. Ad loading, dialogs and
      // foreground changes must leave the navigation in place.
      banner: widget.ads is DiaryAds && !subscription.active
          ? DiaryAdBanner(
              ads: widget.ads as DiaryAds,
              visible: !_launching && !_bannerSuppressed,
            )
          : null,
      navigation: DiaryNavigation(selectedIndex: _tab, onSelected: _selectTab),
    );
    return ExcludeFocus(
      key: const ValueKey("diary-background-focus"),
      excluding: _inputOverlayActive,
      child: ExcludeSemantics(
        key: const ValueKey("diary-background-semantics"),
        excluding: _inputOverlayActive,
        child: IgnorePointer(
          key: const ValueKey("diary-background-input-block"),
          ignoring: _inputOverlayActive,
          child: Scaffold(
            resizeToAvoidBottomInset: false,
            body: NavigatorPopHandler<void>(
              enabled: true,
              onPopWithResult: (_) => _navigatorKey.currentState?.maybePop(),
              child: Navigator(
                key: _navigatorKey,
                observers: _observers,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => ValueListenableBuilder<int>(
                    valueListenable: _revision,
                    builder: (context, _, _) => _tabs(context),
                  ),
                ),
              ),
            ),
            bottomNavigationBar: Padding(
              // Keep visible home controls stationary if verification finishes later.
              padding: EdgeInsets.only(
                bottom:
                    _keepInitialSpace &&
                        subscription.active &&
                        widget.ads is DiaryAds
                    ? slot
                    : 0,
              ),
              child: footer,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openToday() {
    _endIntro();
    // A tap may arrive before the midnight frame or after a clock change.
    final date = targetDate(widget.clock());
    if (widget.store.state.entries.containsKey(date)) return _detail(date);
    return _edit(date, scene: _captureHomeScene());
  }

  Widget _home() {
    final now = widget.clock().toLocal();
    final state = widget.store.state;
    final id = widget.catalog.displayId(
      effectiveSelected(state.settings, now: now),
    );
    final date = targetDate(now);
    final exists = state.entries.containsKey(date);
    final waiting = _waitingForSelection(state.settings, id);
    final paid = subscription.active;
    final message = waiting ? '' : _homeMessage(now, id, state);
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
        final key = (
          id,
          scene.portraitHeight,
          MediaQuery.devicePixelRatioOf(context),
        );
        if (!waiting && _portraitKey != key) {
          _portraitKey = key;
          _portraits = Future.wait([
            for (final face in ['normal', 'happy', 'worry', 'content', 'anger'])
              PortraitPreparation.warm(
                context,
                widget.catalog,
                id,
                scene.portraitHeight,
                face,
              ),
          ]).then((_) {});
        }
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
                  child: waiting
                      ? Center(
                          child: scene.portraitHeight < 24
                              ? const SizedBox.shrink()
                              : Icon(
                                  Icons.menu_book_rounded,
                                  size: scene.portraitHeight.clamp(24.0, 72.0),
                                ),
                        )
                      : CharacterPortrait(
                          key: const ValueKey('home-portrait'),
                          aboveComment: true,
                          onDecoded: _launching
                              ? () => _homeDecoded(id, paid)
                              : null,
                          expression: _homeFace,
                          catalog: widget.catalog,
                          id: id,
                          height: scene.portraitHeight,
                        ),
                ),
                SizedBox(
                  height: scene.bubbleHeight,
                  child: waiting
                      ? Center(
                          child: Text(
                            scene.compact ? '点数だけでも\n日記を残せます' : '点数だけでも日記を残せます',
                            textAlign: TextAlign.center,
                          ),
                        )
                      : SpeechBubble(
                          key: const ValueKey('home-comment'),
                          compact: scene.compact,
                          name: widget.catalog.name(id),
                          text: message,
                        ),
                ),
                SizedBox(height: scene.controlsGap()),
                SizedBox(
                  height: scene.controlsHeight(),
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
                          onPressed: _openToday,
                          child: Text(action, textAlign: TextAlign.center),
                        ),
                      ),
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

  @override
  void dispose() {
    _restoreTransition?.cancel();
    _firstHomeDeadline?.cancel();
    _endIntro();
    _homeBoundary?.cancel();
    _accessTimer?.cancel();
    widget.connection?.removeListener(_connectionChanged);
    subscription.removeListener(_membership);
    WidgetsBinding.instance.removeObserver(this);
    widget.ads.dispose();
    promptChannel.setMethodCallHandler(null);
    _revision.dispose();
    super.dispose();
  }
}

String characterPortraitAsset(
  CharacterCatalog catalog,
  String id,
  String expression,
) {
  final display = catalog.displayId(id);
  final approved = switch (expression) {
    'happy' || 'joy' => 'joy',
    'worry' || 'concern' => 'concern',
    'anger' => 'anger',
    'content' => 'content',
    _ => 'normal',
  };
  final directory = display == 'miria' ? 'miria-approved' : 'portraits';
  return 'assets/characters/$directory/${display}_$approved.webp';
}

String resultExpression(int score) => score >= 90
    ? 'happy'
    : score >= 70
    ? 'content'
    : score <= 40
    ? 'worry'
    : 'normal';

String homeExpression(HomeLine kind, String id, String line, int? today) {
  return switch (kind) {
    HomeLine.gentle => 'worry',
    HomeLine.bright => 'happy',
    HomeLine.comfort => resultExpression(today ?? 50),
    HomeLine.morningChat ||
    HomeLine.breakTime ||
    HomeLine.invitation => 'content',
    _ => 'normal',
  };
}

// The app root supplies real asset preparation. Embedded scenes can supply a
// deterministic decoder or render without an asset bundle.
class PortraitPreparation extends InheritedWidget {
  const PortraitPreparation({
    super.key,
    required super.child,
    this.load = precacheImage,
  });
  final Future<void> Function(ImageProvider, BuildContext) load;
  static Future<void> warm(
    BuildContext context,
    CharacterCatalog catalog,
    String id,
    double height,
    String expression,
  ) async {
    final scope = context.getInheritedWidgetOfExactType<PortraitPreparation>();
    if (scope == null) return;
    final portrait = CharacterPortrait(
      catalog: catalog,
      id: id,
      height: height,
      expression: expression,
    );
    try {
      await scope.load(portrait.provider(context), context);
    } catch (_) {
      /* Image.errorBuilder supplies the fallback. */
    }
  }

  @override
  bool updateShouldNotify(PortraitPreparation oldWidget) =>
      load != oldWidget.load;
}

class CharacterPortrait extends StatelessWidget {
  const CharacterPortrait({
    super.key,
    required this.catalog,
    required this.id,
    this.expression = 'normal',
    this.assetPath,
    this.onDecoded,
    this.aboveComment = false,
    this.height = 170,
  });
  final CharacterCatalog catalog;
  final String id;
  final String expression;
  final String? assetPath;
  final VoidCallback? onDecoded;
  final double height;

  final bool aboveComment;

  // Logical pixels, measured against the 3x reference. Keep one baseline
  // per character across all expressions and leave standalone art untouched.
  static const _commentOffsets = <String, double>{
    'alice': 1,
    'crow': 1,
    'eve': 1,
    'koharu': 1,
    'lilith': 1,
    'maou': 8 / 3,
    'musashi': 1,
    'nagisa': 1,
    'noah': 1,
    'nonta': 3,
    'okanemochi': 3,
    'pontarou': 16 / 3,
    'reina': 4 / 3,
    'ren': 1,
    'ryu': 1,
    'shion': 1,
    'takeru': 13 / 3,
    'takumi': 1,
  };

  static const _scales = {
    'musashi': 1.165,
    'ren': 1.16,
    'gou': 1.125,
    'ryu': 1.145,
    'okanemochi': 1.21,
    'eve': 1.20,
    'crow': 1.20,
    'marine': 1.075,
    'noah': 1.065,
    'alice': 1.01,
  };

  ImageProvider provider(BuildContext context) {
    final scale = _scales[catalog.displayId(id)];
    final pixels = height * MediaQuery.devicePixelRatioOf(context);
    final decodeHeight =
        (scale == null ? pixels.round() : (pixels * scale / 4).ceil() * 4)
            .clamp(1, 8192);
    return ResizeImage.resizeIfNeeded(
      null,
      decodeHeight,
      AssetImage(assetPath ?? characterPortraitAsset(catalog, id, expression)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = _scales[catalog.displayId(id)];
    final image = Image(
      image: provider(context),
      frameBuilder: onDecoded == null
          ? null
          : (_, child, frame, _) {
              if (frame != null) onDecoded!();
              return child;
            },
      height: height,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) {
        onDecoded?.call();
        return SizedBox(
          height: height,
          child: const Icon(Icons.face_rounded, size: 72),
        );
      },
    );
    final offset = aboveComment ? _commentOffsets[catalog.displayId(id)] : null;
    final artwork = scale == null
        ? image
        : SizedBox(
            height: height,
            child: Center(
              widthFactor: 1,
              child: AspectRatio(
                aspectRatio: 3 / 4,
                child: ClipRect(
                  child: Transform.scale(
                    scale: scale,
                    alignment: Alignment.bottomCenter,
                    child: image,
                  ),
                ),
              ),
            ),
          );
    return Semantics(
      label: catalog.name(id),
      image: true,
      // Anchor to the contained artwork, not the surrounding letterbox.
      child: offset == null
          ? artwork
          : ClipRect(
              child: Transform.translate(
                offset: Offset(0, offset),
                child: artwork,
              ),
            ),
    );
  }
}

class SpeechBubble extends StatelessWidget {
  const SpeechBubble({
    super.key,
    required this.name,
    required this.text,
    this.compact = false,
    this.messageGroup,
    this.scrollable = false,
  });
  final Key? messageGroup;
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

  Widget _message(BuildContext context) {
    final key = messageGroup == null ? null : ValueKey(text);
    final style = sceneMessageStyle(context, compact);
    final lines = text.split('\n');
    // Keep authored breaks even on narrow devices and at larger font scales.
    // Longer system errors retain their full, paginated presentation.
    final body =
        lines.length <= 2 && lines.every((line) => line.characters.length <= 18)
        ? FittedBox(
            key: key,
            fit: BoxFit.scaleDown,
            alignment: Alignment.topLeft,
            child: Text(text, style: style, softWrap: false),
          )
        : FixedTextPages(key: key, text: text, style: style);
    if (messageGroup == null || MediaQuery.disableAnimationsOf(context)) {
      return body;
    }
    return AnimatedSwitcher(
      key: messageGroup,
      duration: const Duration(milliseconds: 180),
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [
          for (final old in previous)
            ExcludeSemantics(child: IgnorePointer(child: old)),
          ?current,
        ],
      ),
      child: body,
    );
  }

  Widget _contents(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(name, style: sceneNameStyle(context, compact)),
      const SizedBox(height: 4),
      Expanded(child: _message(context)),
    ],
  );
}

Color futureCalendarInk(Color base, Color surface) {
  // Keep the weekday hue and reduce contrast only as far as readable.
  var low = 0.0, high = .55;
  for (var i = 0; i < 8; i++) {
    final mid = (low + high) / 2;
    if (uiContrast(Color.lerp(base, surface, mid)!, surface) >= 3.5) {
      low = mid;
    } else {
      high = mid;
    }
  }
  return Color.lerp(base, surface, low)!;
}

class CalendarDayLabel extends StatelessWidget {
  const CalendarDayLabel({
    super.key,
    required this.date,
    required this.day,
    required this.dateInk,
    required this.holiday,
    required this.score,
    required this.future,
  });
  final String date;
  final Color? dateInk;
  final String? holiday;
  final int day;
  final int? score;
  final bool future;
  @override
  Widget build(BuildContext context) {
    final line = MediaQuery.textScalerOf(context).scale(18);
    final color = future
        ? DiaryTheme.colours(context).muted
        : Theme.of(context).textTheme.bodyMedium?.color;
    final surface = Theme.of(context).scaffoldBackgroundColor;
    final ink = future
        ? futureCalendarInk(
            dateInk ?? Theme.of(context).colorScheme.onSurface,
            surface,
          )
        : dateInk ?? color;
    Widget label(String text, String id, {bool bold = false}) => SizedBox(
      height: line,
      width: double.infinity,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            key: ValueKey('calendar-$id-$date'),
            maxLines: 1,
            style: TextStyle(
              fontSize: bold ? 15 : 13,
              height: bold ? 1.15 : null,
              fontWeight: bold ? FontWeight.w700 : FontWeight.normal,
              color: bold ? color : ink,
            ),
          ),
        ),
      ),
    );
    // Equal half-rows put the score exactly halfway to next week's date.
    Widget half(Widget child) => Expanded(
      child: Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Align(alignment: Alignment.topCenter, child: child),
      ),
    );
    final labels = Column(
      children: [
        half(label('$day', 'date')),
        half(
          score == null
              ? const SizedBox.shrink()
              : label('$score点', 'score', bold: true),
        ),
      ],
    );
    final name = holiday;
    if (name == null) return labels;
    return LayoutBuilder(
      builder: (context, size) {
        // Leave both original line boxes untouched, including the score on the last week.
        final gap = size.maxHeight / 2 - line;
        return Stack(
          fit: StackFit.expand,
          children: [
            labels,
            Positioned(
              left: 1,
              right: 1,
              top: 3 + line,
              height: gap.clamp(0.0, size.maxHeight),
              child: Align(
                alignment: Alignment.topCenter,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    _holidayLabel(name, size.maxWidth - 2, gap),
                    key: ValueKey('calendar-holiday-$date'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: ink,
                      fontSize: 11,
                      height: 1.1,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static String _holidayLabel(String name, double width, double gap) {
    final short = switch (name) {
      '体育の日（スポーツの日）' => '体育の日',
      '即位礼正殿の儀の行われる日' => '即位礼正殿の儀',
      _ => name,
    };
    if (short.length * 10 <= width) return short;
    if (gap >= 20) {
      return switch (short) {
        '建国記念の日' => '建国記念\nの日',
        '勤労感謝の日' => '勤労感謝\nの日',
        '天皇誕生日' => '天皇\n誕生日',
        '国民の休日' => '国民の\n休日',
        'みどりの日' => 'みどり\nの日',
        'こどもの日' => 'こども\nの日',
        'スポーツの日' => 'スポーツ\nの日',
        '天皇の即位の日' => '天皇の\n即位の日',
        '即位礼正殿の儀' => '即位礼\n正殿の儀',
        _ => short,
      };
    }
    return switch (short) {
      '建国記念の日' => '建国記念',
      '勤労感謝の日' => '勤労感謝',
      'スポーツの日' => 'スポーツ',
      '天皇の即位の日' => '即位の日',
      '即位礼正殿の儀' => '即位礼',
      _ => short,
    };
  }
}

class DiaryCalendar extends StatefulWidget {
  const DiaryCalendar({
    super.key,
    required this.entries,
    required this.onDate,
    this.onAnalysis,
    this.clock = DateTime.now,
  });
  final DateTime Function() clock;
  final Map<String, DiaryEntry> entries;
  final Future<void> Function(String) onDate;
  final ValueChanged<DateTime>? onAnalysis;
  @override
  State<DiaryCalendar> createState() => _DiaryCalendarState();
}

class _DiaryCalendarState extends State<DiaryCalendar> {
  late DateTime _current = DateUtils.dateOnly(widget.clock().toLocal());
  late DateTime month = _current;

  @override
  void didUpdateWidget(DiaryCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final now = widget.clock().toLocal();
    if (!DateUtils.isSameMonth(_current, now)) {
      if (DateUtils.isSameMonth(month, _current)) {
        month = DateTime(now.year, now.month);
        _weekPage = 0;
        _swipeStart = null;
      }
      _current = now;
    }
  }

  void _returnToCurrentMonth() {
    final today = DateUtils.dateOnly(widget.clock().toLocal());
    if (DateUtils.isSameMonth(month, today)) return;
    setState(() {
      _current = today;
      month = DateTime(today.year, today.month);
      _weekPage = 0;
      _swipeStart = null;
    });
  }

  int _weekPage = 0;
  void _month(int delta) => setState(() {
    month = DateTime(month.year, month.month + delta);
    _weekPage = 0;
  });

  Offset? _swipeStart;

  void _finishSwipe(DragEndDetails details) {
    final start = _swipeStart;
    _swipeStart = null;
    if (start == null) return;
    final delta = details.globalPosition - start;
    if (delta.dx.abs() >= 48 && delta.dx.abs() > delta.dy.abs() * 1.3) {
      _month(delta.dx < 0 ? 1 : -1);
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onPanDown: (details) => _swipeStart = details.globalPosition,
    onPanCancel: () => _swipeStart = null,
    onPanEnd: _finishSwipe,
    child: Listener(
      // A platform cancellation can end a drag that already won the arena.
      onPointerCancel: (_) => _swipeStart = null,
      child: Scaffold(
        appBar: AppBar(
          title: GestureDetector(
            onTap: _returnToCurrentMonth,
            child: const Text('カレンダー'),
          ),
          centerTitle: true,
          actions: [
            if (widget.onAnalysis != null)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: IconButton(
                  key: const ValueKey('calendar-analysis'),
                  tooltip: 'データ分析',
                  onPressed: () => widget.onAnalysis!(month),
                  padding: EdgeInsets.zero,
                  icon: Container(
                    width: 39,
                    height: 39,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Theme.of(context).colorScheme.primary
                            .withValues(alpha: .55),
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.insights_rounded,
                      size: 26,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
          ],
        ),
        body: SafeArea(bottom: false, child: _calendar(context)),
      ),
    ),
  );

  Widget _calendar(BuildContext context) {
    final today = widget.clock().toLocal();
    final surface = Theme.of(context).scaffoldBackgroundColor;
    final first = DateTime(month.year, month.month, 1).weekday % 7;
    final colours = DiaryTheme.colours(context);
    final rule = BorderSide(
      color: colours.border.withValues(
        alpha: colours == DiaryTheme.classicColours ? 1 : .55,
      ),
      width: .8,
    );
    final days = DateTime(month.year, month.month + 1, 0).day;
    final weeks = ((first + days + 6) ~/ 7);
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
            child: LayoutBuilder(
              builder: (context, size) {
                final cellHeight =
                    (MediaQuery.textScalerOf(context).scale(28) + 20).clamp(
                      56.0,
                      double.infinity,
                    );
                final textScale = MediaQuery.textScalerOf(context);
                final minRow = 2 * (textScale.scale(18) + 11);
                // Keep the existing grid unless the name would touch the score.
                var rows = ((size.maxHeight - 24 - 48) / cellHeight)
                    .floor()
                    .clamp(1, weeks);
                final available = size.maxHeight - textScale.scale(24);
                if (available - (rows < weeks ? 48 : 0) < rows * minRow) {
                  rows = ((available - 48) / minRow).floor().clamp(1, rows);
                }
                final pageCount = (weeks / rows).ceil();
                _weekPage = _weekPage.clamp(0, pageCount - 1);
                return Column(
                  children: [
                    Row(
                      children: [
                        for (var index = 0; index < 7; index++)
                          Expanded(
                            child: Text(
                              '日月火水木金土'[index],
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: calendarInk(
                                  index == 0 ? DateTime.sunday : index,
                                  surface,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    Expanded(
                      child: DecoratedBox(
                        key: const ValueKey('calendar-grid'),
                        decoration: BoxDecoration(
                          border: Border(top: rule, left: rule),
                        ),
                        child: Column(
                          children: [
                            for (
                              var week = _weekPage * rows;
                              week < ((_weekPage + 1) * rows).clamp(0, weeks);
                              week++
                            )
                              Expanded(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (
                                      var weekday = 0;
                                      weekday < 7;
                                      weekday++
                                    )
                                      Expanded(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            border: Border(
                                              right: rule,
                                              bottom: rule,
                                            ),
                                          ),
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
                                              final value = DateTime(
                                                month.year,
                                                month.month,
                                                day,
                                              );
                                              final date = dateKey(value);
                                              final entry =
                                                  widget.entries[date];
                                              final future = value.isAfter(
                                                today,
                                              );
                                              final holiday = japanHolidayName(
                                                value,
                                              );
                                              final dateInk = calendarInk(
                                                value.weekday,
                                                surface,
                                                holiday: holiday != null,
                                              );
                                              final cell = Semantics(
                                                label:
                                                    '$date${holiday == null ? '' : ' $holiday'}${entry == null ? ' 未記入' : ' ${entry.score}点'}',
                                                child: InkWell(
                                                  key: ValueKey(
                                                    'calendar-cell-$date',
                                                  ),
                                                  onTap: future
                                                      ? null
                                                      : () =>
                                                            widget.onDate(date),
                                                  child: DecoratedBox(
                                                    decoration: BoxDecoration(
                                                      border:
                                                          date == dateKey(today)
                                                          ? Border.all(
                                                              color: colours
                                                                  .accent,
                                                              width: 2.25,
                                                            )
                                                          : null,
                                                    ),
                                                    child: CalendarDayLabel(
                                                      holiday: holiday,
                                                      dateInk: dateInk,
                                                      date: date,
                                                      day: day,
                                                      score: entry?.score,
                                                      future: future,
                                                    ),
                                                  ),
                                                ),
                                              );
                                              if (holiday == null) return cell;
                                              return Tooltip(
                                                message: holiday,
                                                excludeFromSemantics: true,
                                                child: cell,
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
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
        ],
      ),
    );
  }
}

/// Both saved results and later reads share this fixed scene and lower panel.
/// Reading has no save, voice, advertisement or idle-return owner.
class DiarySceneFrame extends StatelessWidget {
  final ValueChanged<double>? onLayout;
  const DiarySceneFrame({
    this.onLayout,
    super.key,
    required this.catalog,
    required this.character,
    required this.score,
    required this.complete,
    required this.message,
    required this.controls,
    required this.keyPrefix,
  });
  final CharacterCatalog catalog;
  final String character, message, keyPrefix;
  final int score;
  final bool complete;
  final Widget controls;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scene = DiarySceneLayout.home(
        context,
        constraints.biggest,
        catalog,
        character,
        '日記を書く',
      );
      onLayout?.call(scene.portraitHeight);
      final expression = complete ? resultExpression(score) : 'normal';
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
                key: ValueKey('$keyPrefix-portrait'),
                aboveComment: true,
                catalog: catalog,
                id: character,
                height: scene.portraitHeight,
                expression: expression,
              ),
            ),
            SizedBox(
              height: scene.bubbleHeight,
              child: SpeechBubble(
                key: ValueKey('$keyPrefix-comment'),
                compact: scene.compact,
                name: catalog.name(character),
                text: message,
              ),
            ),
            SizedBox(height: scene.controlsGap(result: complete)),
            SizedBox(
              height: scene.controlsHeight(result: complete),
              child: controls,
            ),
          ],
        ),
      );
    },
  );
}

class DiaryResultPanel extends StatelessWidget {
  const DiaryResultPanel({
    super.key,
    required this.score,
    required this.content,
    this.onEdit,
    this.onDelete,
  });
  final int score;
  final String content;
  final VoidCallback? onEdit, onDelete;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        height: 48,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Text(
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
            ),
            if (onEdit != null)
              Positioned(
                left: 0,
                top: 0,
                width: 48,
                height: 48,
                child: IconButton(
                  key: const ValueKey('view-edit'),
                  tooltip: '日記を編集する',
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                ),
              ),
            if (onDelete != null)
              Positioned(
                right: 0,
                top: 0,
                width: 48,
                height: 48,
                child: IconButton(
                  key: const ValueKey('view-delete'),
                  tooltip: '日記を削除する',
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline),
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
          child: _DiaryBody(text: content),
        ),
      ),
    ],
  );
}

class SavedDiaryView extends StatelessWidget {
  final String character, message;
  const SavedDiaryView({
    required this.character,
    required this.message,
    super.key,
    required this.catalog,
    required this.entry,
    required this.onBack,
    this.onEdit,
    this.onDelete,
  });
  final CharacterCatalog catalog;
  final DiaryEntry entry;
  final VoidCallback onBack;
  final VoidCallback? onEdit, onDelete;
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) onBack();
    },
    child: Semantics(
      label: '保存済み日記 ${entry.date}',
      child: Stack(
        fit: StackFit.expand,
        children: [
          DiarySceneFrame(
            catalog: catalog,
            character: character,
            score: entry.score,
            complete: true,
            message: message,
            keyPrefix: 'saved',
            controls: DiaryResultPanel(
              score: entry.score,
              content: entry.content,
              onEdit: onEdit,
              onDelete: onDelete,
            ),
          ),
          if (onEdit != null || onDelete != null)
            Positioned(
              left: 0,
              top: 0,
              width: 48,
              height: 48,
              child: IconButton(
                tooltip: '戻る',
                onPressed: onBack,
                icon: Icon(
                  Icons.arrow_back,
                  color: DiaryTheme.colours(context).muted,
                ),
              ),
            ),
        ],
      ),
    ),
  );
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
    maintainBottomViewPadding: true,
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

class CharacterUnlockDialog extends StatelessWidget {
  const CharacterUnlockDialog({super.key, required this.name});
  final String name;
  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const ValueKey('unlock-dialog'),
    insetPadding: const EdgeInsets.all(16),
    titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
    title: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$nameを解放',
          key: const ValueKey('unlock-title'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const Divider(height: 20, thickness: 1),
      ],
    ),
    content: const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('広告を見て解放しますか？', textAlign: TextAlign.center),
        SizedBox(height: 8),
        Text(
          '解放日を含む7日間です\n8日目の午前0時に終了します',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13),
        ),
      ],
    ),
    actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
    actions: [
      Row(
        children: [
          Expanded(
            child: TextButton(
              key: const ValueKey('unlock-cancel'),
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 56),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('キャンセル'),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: FilledButton(
              key: const ValueKey('unlock-watch'),
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 56),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('広告を見る'),
            ),
          ),
        ],
      ),
    ],
  );
}

enum _Genre {
  women('女性', {
    'miria',
    'himari',
    'chiyobaa',
    'tsubaki',
    'yui',
    'emi',
    'serina',
    'sakura',
    'reina',
    'nagisa',
    'chikage',
    'kureha',
    'mitsuka',
    'ritsu',
    'sae',
    'rinka',
    'shizuru',
    'natsume',
    'suzu',
    'iori',
    'kasumi',
    'akane',
    'chitose',
    'sayuri',
    'reika',
    'momoka',
    'rui',
    'hinata',
    'yura',
  }),
  men('男性', {
    'leon',
    'genjii',
    'aoi',
    'jiiyamaru',
    'takeru',
    'kaito',
    'haru',
    'ryu',
    'sora',
    'ren',
    'gou',
    'takumi',
    'musashi',
    'okanemochi',
    'masato',
    'keisuke',
    'itsuki',
    'souta',
    'minho',
    'yujin',
    'seojin',
    'haneul',
    'asahi',
    'jun',
    'riku',
  }),
  animals('動物', {
    'pochi',
    'nyao',
    'pandamaru',
    'pyoko',
    'kotaro',
    'mochikichi',
    'penta',
    'nonta',
    'kurumi',
    'fukuro',
    'pukari',
    'hiyoko',
  }),
  fantasy('ファンタジー', {});

  const _Genre(this.label, this.ids);
  final String label;
  final Set<String> ids;
  static _Genre of(String id) =>
      values.firstWhere((g) => g.ids.contains(id), orElse: () => fantasy);
  _Genre get next => values[(index + 1) % values.length];
}

class CharacterPicker extends StatefulWidget {
  const CharacterPicker({
    super.key,
    this.active = true,
    this.accessChanges,
    required this.store,
    required this.catalog,
    required this.ads,
    required this.onChange,
    this.clock = DateTime.now,
  });
  final bool active;
  final Listenable? accessChanges;
  final DiaryStore store;
  final CharacterCatalog catalog;
  final AdsGateway ads;
  final VoidCallback onChange;
  final DateTime Function() clock;
  @override
  State<CharacterPicker> createState() => _CharacterPickerState();
}

// Observe pointer travel without competing with GridView's drag recognizer.
// A completed hold consumes the contact before the dialog is pushed.
class _GridPress {
  Timer? _timer;
  void dispose() => _timer?.cancel();

  static const _limit = 8.0;
  final _contacts = <int>{};
  Offset _start = Offset.zero;
  bool blocked = false;

  void down(PointerDownEvent event, bool scrolling, [VoidCallback? onHold]) {
    // The card sees the down before Scrollable can hold a ballistic scroll.
    // The grid also observes touches in its gaps and outside visible cards.
    if (!_contacts.add(event.pointer)) return;
    _timer?.cancel();
    if (_contacts.length == 1) {
      _start = event.position;
      if (onHold != null && !scrolling) {
        _timer = Timer(kLongPressTimeout, () {
          if (blocked || !_contacts.contains(event.pointer)) return;
          blocked = true;
          onHold();
        });
      }
    }
    blocked = scrolling || _contacts.length != 1;
  }

  void move(PointerEvent event) {
    if (_contacts.contains(event.pointer) &&
        (event.position - _start).distanceSquared >= _limit * _limit) {
      blocked = true;
    }
  }

  void cancelTap() {
    if (_contacts.isNotEmpty) blocked = true;
  }

  void end(PointerEvent event) {
    move(event);
    if (!_contacts.remove(event.pointer)) return;
    _timer?.cancel();
    if (_contacts.isEmpty && blocked) {
      // Tap callbacks run during this up event. Keep keyboard activation
      // independent of the preceding touch once dispatch has finished.
      scheduleMicrotask(() {
        if (_contacts.isEmpty) blocked = false;
      });
    }
  }
}

class _CharacterPickerState extends State<CharacterPicker>
    with WidgetsBindingObserver {
  bool _choosing = false, _showingDetails = false;
  bool _waitingForReward = false;
  int _visit = 0;
  final _retryRewards = <String>{};
  final _pendingRewards = <String, (RewardPeriod, String)>{};
  Future<bool> _choose(
    Map<String, dynamic> character, {
    bool adRequested = false,
    bool Function()? detailCurrent,
  }) async {
    if (_choosing || (_showingDetails && detailCurrent == null)) return false;
    final id = character['id'] as String;
    if (effectiveSelected(widget.store.state.settings, now: widget.clock()) ==
        id) {
      return false;
    }
    final selectedBefore =
        widget.store.state.settings.fields['selectedCharacterId'];
    final pending = _pendingRewards[id];
    if (pending != null && !pending.$1.end.isAfter(widget.clock().toUtc())) {
      _pendingRewards.remove(id);
      _retryRewards.remove(id);
    }
    final visit = _visit;
    bool here() => mounted && widget.active && visit == _visit;
    _choosing = true;
    try {
      bool allowed() =>
          hasPremium(widget.store.state.settings) ||
          regularCharacterAvailable(
            widget.store.state.settings,
            id,
            now: widget.clock(),
          );
      // A selection never implies consent to an ad, even across an expiry.
      if (detailCurrent != null) {
        if (!detailCurrent() || !allowed()) return false;
      } else if (!allowed() && !_pendingRewards.containsKey(id)) {
        if (!adRequested) {
          final approved = await showDialog<bool>(
            context: context,
            builder: (context) =>
                CharacterUnlockDialog(name: widget.catalog.name(id)),
          );
          if (approved != true || !mounted) return false;
        }
        if (!allowed()) {
          _waitingForReward = true;
          final bool earnedReward;
          try {
            earnedReward = await widget.ads.reward(
              canPresent: () =>
                  here() &&
                  !allowed() &&
                  !Navigator.of(context, rootNavigator: true).canPop(),
            );
          } finally {
            _waitingForReward = false;
          }
          if (!earnedReward) {
            if (mounted && here()) {
              showError(context, '広告の報酬を受け取れませんでした\n時間をおいてお試しください');
            }
            return false;
          }
          final details = widget.ads is EarnedRewardDetails
              ? widget.ads as EarnedRewardDetails
              : null;
          final earned = details?.rewardEarnedAtUtc;
          final grant = details?.rewardGrantId;
          final at = earned ?? widget.clock().toUtc();
          final period = details is DiaryAds ? details.rewardPeriod : null;
          _pendingRewards[id] = (
            period ?? RewardPeriod.earned(at),
            grant ?? 'earned-$id-${at.microsecondsSinceEpoch}',
          );
        }
      }
      _Genre? previous;
      await widget.store.updateSettings((current) {
        if (detailCurrent != null && (!here() || !detailCurrent())) {
          throw StateError('Selection dialog no longer active');
        }
        final oldId = widget.catalog.displayId(
          effectiveSelected(current, now: widget.clock()),
        );
        final receipt = _pendingRewards[id];
        final Map<String, dynamic> update;
        if (receipt != null) {
          update = earnedCharacterUpdate(
            current,
            id,
            receipt.$1.start,
            period: receipt.$1,
            grantId: receipt.$2,
            now: widget.clock(),
          );
        } else if (hasPremium(current) ||
            regularCharacterAvailable(current, id, now: widget.clock())) {
          update = {'selectedCharacterId': id};
        } else {
          throw StateError('Access changed while choosing');
        }
        if (current.fields['selectedCharacterId'] != selectedBefore) {
          update.remove('selectedCharacterId');
        } else if (oldId != id && update['selectedCharacterId'] == id) {
          previous = _Genre.of(oldId);
        }
        return update;
      });
      _pendingRewards.remove(id);
      _retryRewards.remove(id);
      if (!mounted) return false;
      if (previous != null &&
          effectiveSelected(widget.store.state.settings, now: widget.clock()) ==
              id) {
        _lastSelection = id;
        _previousGenre = previous;
        if (!widget.active) _prepareHidden();
      }
      widget.onChange();
      return effectiveSelected(
            widget.store.state.settings,
            now: widget.clock(),
          ) ==
          id;
    } catch (_) {
      if (_pendingRewards.containsKey(id)) _retryRewards.add(id);
      if (mounted && detailCurrent == null) {
        showError(context, 'キャラクターを保存できませんでした\nもう一度お試しください');
      }
      return false;
    } finally {
      _choosing = false;
      if (mounted) setState(() {});
    }
  }

  // IndexedStack retains this state (including unsaved earned rewards).
  // The highlighted card can differ from the first card until sort or reentry.
  final _press = _GridPress();
  String? _lastSelection;
  _Genre? _previousGenre;
  DiarySettings? _preparedSettings;
  String get _currentSelection => widget.catalog.displayId(
    effectiveSelected(widget.store.state.settings, now: widget.clock()),
  );

  void _prepareHidden() {
    _open(previous: _previousGenre);
    _preparedSettings = widget.store.state.settings;
  }

  final _scroll = ScrollController(keepScrollOffset: false);
  void _down(PointerDownEvent event, [VoidCallback? onHold]) => _press.down(
    event,
    _scroll.hasClients && _scroll.position.isScrollingNotifier.value,
    onHold,
  );
  late _Genre _first;
  late List<Map<String, dynamic>> _order;

  void _open({_Genre? first, _Genre? previous}) {
    final selected = _currentSelection;
    _lastSelection = selected;
    _first = first ?? _Genre.of(selected);
    final others = _Genre.values.where((g) => g != _first).toList()..shuffle();
    // The old character's group is independent of any manual sort.
    if (previous != null && others.remove(previous)) others.insert(0, previous);
    final groups = {
      for (final g in [_first, ...others]) g: <Map<String, dynamic>>[],
    };
    // The genre button controls slots 2 onward. Pin only at this snapshot.
    final pinned = <Map<String, dynamic>>[];
    for (final character in widget.catalog.characters) {
      final id = character['id'] as String;
      if (id == selected) {
        pinned.add(character);
      } else {
        groups[_Genre.of(id)]!.add(character);
      }
    }
    final settings = widget.store.state.settings;
    final catalog = widget.catalog.characters;
    final rank = {for (final (index, c) in catalog.indexed) c['id']: index};
    final days = {
      for (final c in catalog) c['id']: settings.usageDays(c['id'] as String),
    };
    for (final group in groups.values) {
      group.sort((a, b) {
        final byUsage = days[b['id']]!.compareTo(days[a['id']]!);
        return byUsage != 0
            ? byUsage
            : rank[a['id']]!.compareTo(rank[b['id']]!);
      });
    }
    _order = [...pinned, for (final group in groups.values) ...group];
  }

  void _reorder({_Genre? first}) {
    _press.cancelTap();
    setState(
      () =>
          _open(first: first, previous: first == null ? _previousGenre : null),
    );
    if (first == null) _previousGenre = null;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  bool _backgrounded = false;
  bool _interrupted = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.active) return;
    if (state == AppLifecycleState.resumed) {
      final reopen = _backgrounded && !_interrupted;
      _backgrounded = _interrupted = false;
      if (reopen) _reorder();
      return;
    }
    _press.cancelTap();
    // Remember the entire interruption, even when dismissal precedes resume.
    final ads = widget.ads;
    _interrupted =
        _interrupted ||
        _waitingForReward ||
        (ads is DiaryAds && ads.presentingFullScreen) ||
        Navigator.of(context, rootNavigator: true).canPop();
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _backgrounded = true;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _press.dispose();
    _scroll.removeListener(_press.cancelTap);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_press.cancelTap);
    if (widget.active) _open();
  }

  @override
  void didUpdateWidget(CharacterPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) {
      if (oldWidget.active) {
        _visit++;
        // The hidden build detaches the grid. Its next position starts at zero.
        _prepareHidden();
      }
      _press.cancelTap();
      _backgrounded = _interrupted = false;
      return;
    }
    if (!oldWidget.active) {
      if (!identical(_preparedSettings, widget.store.state.settings) ||
          _lastSelection != _currentSelection) {
        _open(previous: _previousGenre);
      }
      _preparedSettings = null;
      _previousGenre = null;
    } else if (_lastSelection != _currentSelection) {
      // An expiry or a plan change can replace the selection without a tap.
      _press.cancelTap();
      _previousGenre = null;
      _open(previous: _Genre.of(_lastSelection!));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.active && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return const SizedBox.shrink();
    final settings = widget.store.state.settings;
    final now = widget.clock();
    final current = widget.catalog.displayId(
      effectiveSelected(settings, now: now),
    );
    final premium = hasPremium(settings);
    final colors = DiaryTheme.colours(context);
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    // Keep the reward action prominent against both light and dark cards.
    final primary = theme.colorScheme.primary;
    final strongInk = uiForeground(colors.card);
    var accent = primary;
    for (
      var step = 1;
      step <= 20 && uiContrast(accent, colors.card) < 4.5;
      step++
    ) {
      accent = Color.lerp(primary, strongInk, step / 20)!;
    }
    final choice = Color.lerp(colors.card, accent, .15)!;
    final choiceInk = uiContrast(ink, choice) >= 4.5
        ? ink
        : uiForeground(choice);
    final onAccent = uiForeground(accent);

    Widget card(Map<String, dynamic> character, double height) {
      final id = character['id'] as String;
      final name = character['name'] as String;
      final description = character['description'] as String;
      final selected = current == id;
      final unlocked =
          premium || regularCharacterAvailable(settings, id, now: now);
      final retry = _retryRewards.contains(id);
      String? status(DiarySettings state, DateTime time) {
        if (hasPremium(state) ||
            state.unlocked.contains(id) ||
            rewardExpiry(state, id) == null) {
          return null;
        }
        final days = rewardRemainingDays(state, id, time);
        return days > 0 ? 'あと$days日' : '利用期限が終了しました';
      }

      final deadline = status(settings, now);
      final remaining = unlocked ? deadline : null;
      final label = selected
          ? '選択中'
          : retry
          ? '保存再試行'
          : unlocked
          ? '選ぶ'
          : '広告で7日';
      final action = selected ? null : () => _choose(character);
      Future<void> details() async {
        if (_choosing || _showingDetails) return;
        _showingDetails = true;
        final bool? requested;
        final visit = _visit;
        final touch = _GridPress();
        bool failed = false;
        try {
          requested = await showDialog<bool>(
            context: context,
            barrierColor: const Color(0xA3000000),
            // Dialog routes are outside the grid. Follow the shell's midnight,
            // expiry and resume notifications even while the route stays open.
            builder: (ctx) => Listener(
              onPointerDown: (event) => touch.down(event, false),
              onPointerMove: touch.move,
              onPointerUp: touch.end,
              onPointerCancel: touch.end,
              child: StatefulBuilder(
                builder: (ctx, refresh) => ListenableBuilder(
                  listenable: widget.accessChanges ?? subscription,
                  builder: (context, _) {
                    final latest = widget.store.state.settings;
                    final time = widget.clock();
                    bool currentDialog() =>
                        mounted &&
                        widget.active &&
                        visit == _visit &&
                        ctx.mounted &&
                        ModalRoute.of(ctx)?.isCurrent == true;
                    return _CharacterDetails(
                      selected:
                          widget.catalog.displayId(
                            effectiveSelected(latest, now: time),
                          ) ==
                          id,
                      failed: failed,
                      onSelect: () async {
                        if (touch.blocked || _choosing || !currentDialog()) {
                          return;
                        }
                        final saved = await _choose(
                          character,
                          detailCurrent: currentDialog,
                        );
                        if (!ctx.mounted || !currentDialog()) return;
                        if (saved) {
                          Navigator.pop(ctx, false);
                        } else {
                          refresh(() => failed = true);
                        }
                      },
                      catalog: widget.catalog,
                      id: id,
                      name: name,
                      description: description,
                      deadline: status(latest, time),
                      locked:
                          !hasPremium(latest) &&
                          !regularCharacterAvailable(latest, id, now: time),
                      retry: retry,
                    );
                  },
                ),
              ),
            ),
          );
        } finally {
          _showingDetails = false;
        }
        if (requested == true && mounted && widget.active && visit == _visit) {
          // A retry can only reuse its receipt. It never opts into a new ad.
          await _choose(character, adRequested: !retry);
        }
      }

      final surface = DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? colors.selected : colors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accent : colors.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(3, 4, 3, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CharacterPortrait(
                          catalog: widget.catalog,
                          id: id,
                          height: height,
                        ),
                        if (remaining != null)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: .72),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                  vertical: 1,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    remaining,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      height: 1.2,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(
                    height: 22,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        name,
                        style: TextStyle(
                          color: ink,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          height: 1.15,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 3,
              right: 3,
              bottom: 4,
              height: 28,
              child: FilledButton(
                key: ValueKey('character-select-$id'),
                style: ButtonStyle(
                  minimumSize: const WidgetStatePropertyAll(Size.zero),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 3),
                  ),
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  backgroundColor: WidgetStatePropertyAll(
                    selected
                        ? colors.card
                        : unlocked || retry
                        ? choice
                        : accent,
                  ),
                  foregroundColor: WidgetStatePropertyAll(
                    selected
                        ? accent
                        : unlocked || retry
                        ? choiceInk
                        : onAccent,
                  ),
                  side: WidgetStatePropertyAll(
                    selected ? BorderSide(color: accent) : BorderSide.none,
                  ),
                  overlayColor: const WidgetStatePropertyAll(
                    Colors.transparent,
                  ),
                ),
                // The card owns pointer, keyboard and accessibility actions.
                onPressed: null,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
      return Listener(
        key: ValueKey('character-card-$id'),
        onPointerDown: (event) => _down(event, () {
          if (mounted && widget.active) details();
        }),
        child: Semantics(
          key: ValueKey('character-info-$id'),
          container: true,
          button: true,
          selected: selected,
          excludeSemantics: true,
          label: [name, label, description, ?deadline].join('、'),
          hint: '長押しで詳細を開く',
          onTap: action,
          onLongPress: details,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () {
              if (!_press.blocked) action?.call();
            },
            child: FocusableActionDetector(
              enabled: action != null,
              actions: {
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    action?.call();
                    return null;
                  },
                ),
              },
              child: surface,
            ),
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
          child: Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              key: const ValueKey('character-sort'),
              onPressed: () => _reorder(first: _first.next),
              style: OutlinedButton.styleFrom(
                foregroundColor: ink,
                backgroundColor: colors.card,
                side: BorderSide(color: colors.border),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                minimumSize: const Size(0, 34),
              ),
              icon: const Icon(
                Icons.sort_rounded,
                size: 19,
                semanticLabel: '並び替え',
              ),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _first.label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final width = (box.maxWidth - 16 - 3 * 6) / 4;
              final height = (width * 4 / 3).clamp(64.0, 180.0);
              return Listener(
                onPointerDown: _down,
                onPointerMove: _press.move,
                onPointerUp: _press.end,
                onPointerCancel: _press.end,
                child: GridView.builder(
                  key: const ValueKey('character-list'),
                  controller: _scroll,
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    crossAxisSpacing: 6,
                    mainAxisSpacing: 8,
                    mainAxisExtent: height + 58,
                  ),
                  itemCount: _order.length,
                  itemBuilder: (context, index) => card(_order[index], height),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _CharacterDetails extends StatelessWidget {
  const _CharacterDetails({
    required this.catalog,
    required this.id,
    required this.name,
    required this.description,
    required this.deadline,
    required this.locked,
    required this.selected,
    required this.onSelect,
    required this.failed,
    required this.retry,
  });
  final CharacterCatalog catalog;
  final String id, name, description;
  final String? deadline;
  final bool locked, retry, selected, failed;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final height = MediaQuery.sizeOf(context).height;
    final compact = height < 640;
    final enlarged = MediaQuery.textScalerOf(context).scale(16) > 20;
    final large = compact && enlarged
        ? 120.0
        : (height * .30).clamp(140.0, 260.0);
    final gap = SizedBox(height: compact ? 6 : 12);
    final outline = Color.lerp(
      colors.primary,
      uiForeground(colors.surface),
      .35,
    )!;
    void finish(bool request) {
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, request);
      }
    }

    final extra = ((height - 540) / 8).clamp(4.0, 12.0);
    // On full-height screens the sort row starts below the app bar.
    // Preserve room for the existing scrollable content on short screens.
    final dialog = Dialog(
      key: const ValueKey('character-details'),
      alignment: Alignment.topCenter,
      insetPadding: EdgeInsets.fromLTRB(
        20,
        compact ? 12 : kToolbarHeight,
        20,
        12,
      ),
      backgroundColor: colors.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                name,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              gap,
              CharacterPortrait(catalog: catalog, id: id, height: large),
              gap,
              ExcludeSemantics(
                child: Row(
                  children: [
                    for (final expression in const [
                      'joy',
                      'anger',
                      'concern',
                      'content',
                    ])
                      Expanded(
                        child: AspectRatio(
                          aspectRatio: 3 / 4,
                          child: CharacterPortrait(
                            catalog: catalog,
                            id: id,
                            expression: expression,
                            height: 110,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              gap,
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  description,
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge,
                ),
              ),
              if (deadline != null)
                Text(deadline!, textAlign: TextAlign.center),
              if (failed && !locked && !selected)
                Text(
                  '選択を保存できませんでした\nもう一度お試しください',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.error),
                ),
              SizedBox(height: 18 + extra),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    flex: 2,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 50),
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      onPressed: () => finish(false),
                      child: const Text('閉じる'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (!locked)
                    Expanded(
                      flex: 2,
                      // The disabled button must also consume taps so the
                      // surrounding tap-to-dismiss gesture cannot win.
                      child: GestureDetector(
                        excludeFromSemantics: true,
                        behavior: HitTestBehavior.opaque,
                        onTap: () {},
                        child: FilledButton(
                          key: const ValueKey('details-select'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 50),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                          ),
                          onPressed: selected ? null : onSelect,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(selected ? '選択中' : '選ぶ'),
                          ),
                        ),
                      ),
                    )
                  else ...[
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!retry) ...[
                            Text(
                              '広告で7日間解放',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 5),
                          ],
                          FilledButton(
                            key: const ValueKey('details-action'),
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.primary,
                              foregroundColor: uiForeground(colors.primary),
                              side: BorderSide(color: outline, width: 1.5),
                              minimumSize: const Size(0, 50),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            onPressed: () => finish(true),
                            child: Text(
                              retry ? '保存再試行' : '広告を見る',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (locked) return dialog;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: () => finish(false),
      child: dialog,
    );
  }
}

class DiarySettingsPage extends StatefulWidget {
  final bool active;
  const DiarySettingsPage({
    this.active = true,
    this.chooseCharacter,
    super.key,
    this.ads,
    required this.store,
    required this.onChange,
    this.clock = DateTime.now,
  });
  final VoidCallback? chooseCharacter;
  final DiaryAds? ads;
  final DateTime Function() clock;
  final DiaryStore store;
  final VoidCallback onChange;
  @override
  State<DiarySettingsPage> createState() => _DiarySettingsPageState();
}

class _DiarySettingsPageState extends State<DiarySettingsPage> {
  final _scroll = ScrollController(keepScrollOffset: false);
  @override
  void didUpdateWidget(DiarySettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.active && _scroll.hasClients) _scroll.jumpTo(0);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _openPlan() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PremiumPlanPage(
        store: widget.store,
        onChange: widget.onChange,
        chooseTheme: () => _chooseTheme(fromPlan: true),
        chooseCharacter: widget.chooseCharacter,
      ),
    ),
  );

  Future<void> _chooseTheme({bool fromPlan = false}) async {
    final app = context.findAncestorStateOfType<_DiaryAppState>();
    Widget selection() => ThemeSelectionPage(
      store: widget.store,
      onChange: widget.onChange,
      chooseCharacter: widget.chooseCharacter,
      onPreview: (kind) => app?._preview(kind),
      inPlanRoute: fromPlan,
    );
    final saved = fromPlan
        ? await Navigator.of(context).push(
            CupertinoPageRoute<bool>(
              builder: (_) => Scaffold(
                key: const ValueKey('plan-theme-page'),
                body: selection(),
              ),
            ),
          )
        : await showGeneralDialog<bool>(
            context: context,
            pageBuilder: (_, animation, secondary) => selection(),
          );
    if (!mounted) return;
    app?._syncTheme();
    if (saved == true) widget.onChange();
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.store.state.settings;
    final notice = backupNotice(widget.store.state);
    Widget row(
      String id,
      IconData icon,
      String title,
      VoidCallback onTap, {
      String? subtitle,
    }) {
      final warning = id == 'backup' && notice != null;
      return ListTile(
        key: ValueKey('setting-$id'),
        contentPadding: EdgeInsets.zero,
        minTileHeight: 48,
        title: Row(
          children: [
            SettingsLeadingIcon(
              id == 'premium' ? const PremiumMark() : Icon(icon),
            ),
            const SizedBox(width: 16),
            Expanded(child: Text(title)),
          ],
        ),
        subtitle: warning
            ? Row(
                children: [
                  const SizedBox(
                    width: 32,
                    child: Icon(
                      Icons.warning_rounded,
                      color: Color(0xffe9ad00),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(child: Text(notice)),
                ],
              )
            : subtitle == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(left: 48),
                child: Text(subtitle),
              ),
        trailing: const Icon(Icons.chevron_right, size: 20),
        onTap: onTap,
      );
    }

    final items = <Widget>[
      row(
        'premium',
        Icons.star,
        'プレミアムプラン',
        _openPlan,
        subtitle: subscription.active
            ? (ownerStoreTest ? 'ストア加入中（テスト）' : '加入中')
            : '月額プラン・購入の復元',
      ),
      row(
        'theme',
        Icons.color_lens_outlined,
        'カラーテーマ',
        _chooseTheme,
        subtitle: effectiveTheme(settings)?.label ?? 'クラシック',
      ),
      row(
        'notifications',
        Icons.notifications_outlined,
        '通知設定',
        () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                ReminderSettings(store: widget.store, clock: widget.clock),
          ),
        ),
      ),
      row('backup', Icons.backup_outlined, 'バックアップ', () {
        final shell = context.findAncestorStateOfType<_DiaryShellState>();
        if (shell != null) {
          unawaited(shell._openBackup());
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) =>
                BackupPage(store: widget.store, onRestore: widget.onChange),
          ),
        );
      }),
      row(
        'guide',
        Icons.import_contacts_outlined,
        '使い方',
        () => Navigator.of(context)
            .push(CupertinoPageRoute<void>(builder: (_) => const GuidePage())),
      ),
      row(
        'faq',
        Icons.help_outline,
        'よくある質問',
        () => Navigator.of(
          context,
        ).push(MaterialPageRoute<void>(builder: (_) => const GuidePage.faq())),
      ),
      row(
        'contact',
        Icons.support_agent,
        '問い合わせ',
        () => confirmSite(context, DiarySite.contact),
        subtitle: '不適切な広告の報告もこちら',
      ),
      row(
        'privacy',
        Icons.verified_user_outlined,
        'プライバシーポリシー',
        () => confirmSite(context, DiarySite.privacy),
      ),
      row(
        'homepage',
        Icons.language,
        'ホームページ',
        () => confirmSite(context, DiarySite.homepage),
      ),
      row('terms', Icons.article_outlined, '利用規約', () => openTerms(context)),
      row(
        'ad-privacy',
        Icons.shield_outlined,
        '広告のプライバシー設定',
        () => confirmAdSettings(context),
      ),
      row(
        'about',
        Icons.info_outline,
        'アプリ情報',
        () => showDialog<void>(
          context: context,
          builder: (_) =>
              AboutDiary(report: () => DiaryAds.reportFor(widget.ads)),
        ),
      ),
      row(
        'license',
        Icons.insert_drive_file_outlined,
        'OSSライセンス',
        () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const FixedLicensePage()),
        ),
      ),
    ];
    return SingleChildScrollView(
      key: const ValueKey('settings-list'),
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Column(children: items),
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
  final String? character;
  final DateTime Function() clock;
  const DiaryEditor({
    this.clock = DateTime.now,
    this.character,
    super.key,
    required this.store,
    required this.catalog,
    required this.ads,
    required this.date,
    this.entry,
    this.restored,
    this.onReturnHome,
    this.onCommitted,
    this.connection,
    this.onResult,
    this.onSavedReturn,
    this.scene,
    this.inline = false,
    this.onInputModalChanged,
    this.onBannerSuppressedChanged,
  });
  final DiaryStore store;
  final CharacterCatalog catalog;
  final AdsGateway ads;
  final String date;
  final DiaryEntry? entry;
  final Map<String, dynamic>? restored;
  final DiaryConnection? connection;
  final VoidCallback? onReturnHome, onCommitted, onSavedReturn;
  final void Function(DiaryEntry, String, String)? onResult;
  final DiarySceneLayout? scene;
  final bool inline;
  final ValueChanged<bool>? onInputModalChanged;
  final ValueChanged<bool>? onBannerSuppressedChanged;
  @override
  State<DiaryEditor> createState() => _DiaryEditorState();
}

class _DiaryEditorState extends State<DiaryEditor> with WidgetsBindingObserver {
  final _score = TextEditingController();
  final _content = TextEditingController();
  final _focus = FocusNode();
  late final VoiceInput _voice;
  String get _character =>
      widget.character ??
      widget.catalog.displayId(
        effectiveSelected(widget.store.state.settings, now: widget.clock()),
      );
  String _phase = 'score';
  bool _inputModalOpen = false, _bannerRestorePending = false;
  Map<String, dynamic>? _pendingInput;
  String? _savingMessage;
  String? _savingCharacter;
  String? _savingPhase;
  int _draftEpoch = 0;
  DiaryEntry? _saveCandidate;
  final Map<String, String> _promptCache = {};
  String _prompt(DiaryMoment moment) {
    final situation = DiarySpeech(
      _character,
      widget.clock(),
      widget.date,
      _content.text.isEmpty ? DiaryRecord.scoreOnly : DiaryRecord.withBody,
      parseJapaneseScore(_score.text),
    );
    final kind = situation.promptPool(moment);
    return _promptCache.putIfAbsent(
      '$_character:$kind',
      () => widget.catalog.phrase(_character, kind),
    );
  }

  bool _busy = false;
  bool _leaving = false;
  bool _allowPop = false;
  Timer? _draftTimer;
  Timer? _idleTimer;
  int _idleEpoch = 0;
  bool _visible = true;
  int _foregroundGeneration = 0;
  bool _foreground = true;
  bool _pendingHome = false;
  Future<void> _draftWrites = Future<void>.value();
  String? _draftError;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _score.text =
        widget.restored?['score']?.toString() ??
        widget.entry?.score.toString() ??
        '';
    _content.text =
        widget.restored?['content'] as String? ?? widget.entry?.content ?? '';
    _pendingInput = widget.restored?['pendingInput'] is Map
        ? jsonMap(widget.restored!['pendingInput'])
        : null;
    final restoredPhase = widget.restored?['phase'];
    final restoredScore = parseJapaneseScore(_score.text);
    if (restoredScore != null) {
      _phase = switch (restoredPhase) {
        'choice' => 'choice',
        'content' => 'choice',
        'confirm' || 'saving' || 'error' => 'choice',
        _ => 'score',
      };
    }
    _voice = VoiceInput()..addListener(_onVoice);
    _score.addListener(_scheduleDraft);
    _content.addListener(_scheduleDraft);
  }

  void _onVoice() {
    if (mounted && !_inputModalOpen) setState(() {});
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
      if (widget.restored != null) ...diaryData(widget.restored!),
      'targetDate': widget.date,
      'pendingInput': _pendingInput,
      'score': _score.text,
      'content': _content.text,
      'baseUpdatedAt': widget.restored != null
          ? widget.restored!['baseUpdatedAt']
          : widget.entry?.updatedAt,
      'phase': _phase,
    };
    _draftWrites = _draftWrites.then((_) async {
      if (epoch != _draftEpoch || _phase == 'complete') return;
      try {
        await widget.store.saveDraft(draft);
        if (mounted && _draftError != null) setState(() => _draftError = null);
      } catch (_) {
        if (mounted) {
          setState(() => _draftError = '書きかけを保存できませんでした\nこの画面を閉じずに再試行してください');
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

  bool _scrollingBody = false;
  void _afterVisibleFrame() {
    if (_phase != 'complete') return;
    final epoch = _idleEpoch;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && epoch == _idleEpoch) _armIdle();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _armIdle() {
    _cancelIdle();
    if (!mounted ||
        _scrollingBody ||
        _phase != 'complete' ||
        _inputModalOpen ||
        _bannerRestorePending ||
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
      _afterVisibleFrame();
    } else {
      _cancelIdle();
    }
  }

  bool _reviewCandidate = false;
  void _finishHome() {
    if (!mounted) return;
    if (!_foreground || !_visible) {
      _pendingHome = true;
      return;
    }
    _pendingHome = false;
    setState(() => _allowPop = true);
    widget.onReturnHome?.call();
    if (_reviewCandidate) widget.onSavedReturn?.call();
    _reviewCandidate = false;
    if (!widget.inline) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _foregroundGeneration++;
    _cancelIdle();
    if (_inputModalOpen) return;
    if (_foreground) {
      if (_pendingHome) {
        _finishHome();
      } else {
        _afterVisibleFrame();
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

  Future<void> _next() async {
    if (_busy || _voice.busy || _phase != 'score') return;
    final score = parseJapaneseScore(_score.text) ?? 50;
    setState(() {
      _score.text = '$score';
      _phase = 'choice';
    });
    _focus.unfocus();
    unawaited(_prepareResult(score));
    await _persistDraft();
  }

  Future<void> _chooseVoice() => _openInput('voice');

  Future<void> _skipContent() async {
    if (_accepting || _busy || _inputModalOpen) return;
    final pending = _pendingInput?['text'];
    if (pending is String && pending != _content.text) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('入力中の本文を破棄しますか？'),
          content: Text(
            _content.text.isEmpty && (widget.entry?.content ?? '').isEmpty
                ? '入力中の本文を破棄して点数だけ保存します'
                : '入力中の変更を破棄して元の本文を残します',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('破棄して保存'),
            ),
          ],
        ),
      );
      if (!mounted ||
          discard != true ||
          _busy ||
          _pendingInput?['text'] != pending) {
        return;
      }
    }
    if (_content.text.isEmpty) {
      final restored = widget.restored?['content'] as String? ?? '';
      final existing = widget.entry?.content ?? '';
      if (restored.isNotEmpty || existing.isNotEmpty) {
        _content.text = restored.isNotEmpty ? restored : existing;
      }
    }
    await _save();
  }

  double _portraitHeight = 170;
  bool _staged = false, _paintBehindAd = false;
  String _reaction(int score) => _promptCache.putIfAbsent(
    '$_character:result:$score',
    () => DiarySpeech.forDay(
      _character,
      widget.clock(),
      _saveCandidate!,
    ).response(widget.catalog, DiaryMoment.saved),
  );

  Future<void> _prepareResult(int score) async {
    while (mounted) {
      final id = _character, height = _portraitHeight;
      await PortraitPreparation.warm(
        context,
        widget.catalog,
        id,
        height,
        resultExpression(score),
      );
      if (!mounted || (id == _character && height == _portraitHeight)) return;
    }
  }

  Future<void> _save() async {
    if (_busy || _leaving || !{'choice', 'content', 'error'}.contains(_phase)) {
      return;
    }
    final generation = _foregroundGeneration;
    final savingMessage = _sceneMessage;
    _cancelIdle();
    setState(() {
      _savingCharacter = _character;
      _savingPhase = _phase;
      _savingMessage = savingMessage;
      _accepting = false;
      _busy = true;
      _saveError = null;
      _phase = 'saving';
    });
    await _stop();
    if (!mounted) return;
    _focus.unfocus();
    _draftEpoch++;
    _draftTimer?.cancel();
    await _draftWrites;
    if (!mounted) return;
    final now = DateTime.now().toUtc().toIso8601String();
    final score = parseJapaneseScore(_score.text)!;
    final old = widget.entry;
    final entry = _saveCandidate ??= DiaryEntry({
      ...?old?.fields,
      'id': old?.id ?? 'flutter-${DateTime.now().microsecondsSinceEpoch}',
      'targetDate': widget.date,
      'score': score,
      'content': _content.text,
      'createdAt': old?.createdAt ?? now,
      'updatedAt': now,
    });
    try {
      // A restored draft must still match the entry it was based on.
      final expected = widget.restored == null
          ? old?.updatedAt
          : widget.restored!['baseUpdatedAt'] as String?;
      await widget.store.save(
        entry,
        expectedUpdatedAt: expected,
        recordUsage: (settings) {
          // Resolve access inside the same serialized update as the entry.
          final instant = widget.clock();
          final id = widget.catalog.displayId(
            effectiveSelected(settings, now: instant),
          );
          return settings.recordUsage(id, instant);
        },
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _phase = 'error';
          _busy = false;
          _saveError = '保存できませんでした\n入力内容は残っています\n日記が更新されている場合は\n読み直してください';
        });
      }
      return;
    }
    if (!mounted) return;
    widget.onCommitted?.call();
    // Build and lay out the final scene as soon as persistence succeeds.
    // Never queue an ad behind decoding, pagination or another Flutter frame.
    setState(() => _staged = true);
    var covered = false, ready = false, closed = false;
    (String, double)? preparedFor;
    void paintUnderAd() {
      if (!mounted ||
          closed ||
          !covered ||
          !ready ||
          _paintBehindAd ||
          preparedFor != (_character, _portraitHeight)) {
        return;
      }
      setState(() => _paintBehindAd = true);
    }

    final prepared = _prepareResult(score).then((_) {
      if (!mounted) return;
      preparedFor = (_character, _portraitHeight);
      ready = true;
      paintUnderAd();
    });
    try {
      final ads = widget.ads;
      bool eligible() =>
          mounted &&
          widget.connection?.blocked != true &&
          generation == _foregroundGeneration &&
          _foreground &&
          _visible &&
          _phase == 'saving' &&
          !_leaving;
      // The keyboard can outlive the dialog's reverse animation.
      if (eligible() && _bannerRestorePending) {
        _keyboardClosed = Completer<void>();
        await _keyboardClosed!.future.timeout(
          const Duration(milliseconds: 450),
          onTimeout: () {},
        );
        _keyboardClosed = null;
      }
      // Reserve this save for a native review instead of stacking two
      // full-screen presentations on people who save just once per day.
      if (eligible() &&
          widget.onSavedReturn != null &&
          reviewDue(widget.store.state, widget.clock()) &&
          (ads is! DiaryAds || !ads.reviewBlocked) &&
          await reviewAvailable()) {
        _reviewCandidate = eligible();
      } else if (eligible()) {
        await ads.beforeResult(
          canPresent: eligible,
          onCovered: () {
            covered = true;
            paintUnderAd();
          },
        );
      }
    } catch (_) {
      /* Diary is already saved. */
    }
    closed = true;
    await prepared;
    if (!mounted) return;
    if (preparedFor != (_character, _portraitHeight)) {
      await _prepareResult(score);
      if (!mounted) return;
    }
    setState(() {
      _phase = 'complete';
      _busy = false;
      _draftError = null;
    });
    widget.onResult?.call(entry, _character, _reaction(score));
    _afterVisibleFrame();
  }

  Future<void> _back() async {
    if (_accepting || _busy || _leaving || _phase == 'complete') return;
    await _stop();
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

  bool get hasSavedResult => _phase == 'complete';
  Future<void> homeFromNavigation() async {
    _cancelIdle();
    _visible = true;
    await _home();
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
    if (mounted) _finishHome();
  }

  Future<bool> pause() async {
    _cancelIdle();
    if (_accepting || _busy || _leaving || _inputModalOpen) return false;
    _leaving = true;
    try {
      await _stop();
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

  Completer<void>? _keyboardClosed;
  bool _accepting = false;
  Widget _controls() {
    if (_accepting) return const Center(child: Text('保存しています…'));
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
      final colors = Theme.of(context).colorScheme;
      final color = uiContrast(colors.primary, colors.surface) >= 4.5
          ? colors.primary
          : colors.onSurface;
      final outline = OutlinedButton.styleFrom(
        foregroundColor: color,
        backgroundColor: Colors.transparent,
        side: BorderSide(color: color, width: 1.5),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        textStyle: Theme.of(context).textTheme.labelLarge
            ?.copyWith(fontSize: 16, fontWeight: FontWeight.bold),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: outline,
                    key: const ValueKey('choose-voice'),
                    onPressed: _busy ? null : _chooseVoice,
                    icon: const Icon(Icons.mic_none),
                    label: const Text('音声入力'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: outline,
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
            child: FilledButton(
              key: const ValueKey('skip-content'),
              style: FilledButton.styleFrom(
                foregroundColor: uiForeground(
                  DiaryTheme.colours(context).accent,
                ),
              ),
              onPressed: _busy ? null : _skipContent,
              child: const Text('日記は書かない'),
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
          Expanded(child: _DiaryBody(text: _content.text)),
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
    throw StateError('Unexpected editor phase: $_phase');
  }

  Future<void> _manualContent() => _openInput('manual');
  Future<bool> _persistPending(Map<String, dynamic> pending) async {
    if (!mounted) return false;
    _pendingInput = Map<String, dynamic>.from(pending);
    await _persistDraft();
    return _draftError == null;
  }

  @override
  void didChangeMetrics() {
    if (_bannerRestorePending &&
        mounted &&
        View.of(context).viewInsets.bottom == 0) {
      _bannerRestorePending = false;
      _keyboardClosed?.complete();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_inputModalOpen) {
          widget.onBannerSuppressedChanged?.call(false);
          _armIdle();
        }
      });
    }
  }

  Future<void> _openInput(String mode) async {
    if (_accepting || _busy || _inputModalOpen || _phase != 'choice') return;
    _inputModalOpen = true;
    _draftTimer?.cancel();
    _cancelIdle();
    widget.onInputModalChanged?.call(true);
    widget.onBannerSuppressedChanged?.call(true);
    await _stop();
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final pendingText = _pendingInput?['text'];
    final initial = pendingText is String ? pendingText : _content.text;
    final face = resultExpression(parseJapaneseScore(_score.text) ?? 50);
    final route = DialogRoute<DiaryInputResult>(
      context: context,
      barrierDismissible: false,
      useSafeArea: mode != 'voice',
      barrierColor: mode == 'voice' ? Colors.transparent : Colors.black54,
      builder: (_) => DiaryInputModal(
        portrait: (height) => CharacterPortrait(
          key: const ValueKey('voice-portrait'),
          catalog: widget.catalog,
          id: _character,
          expression: face,
          height: height,
        ),
        mode: mode,
        baseline: initial,
        initialText: initial,
        voice: _voice,
        onDraft: _persistPending,
        onAccepting: () {
          if (mounted) setState(() => _accepting = true);
        },
      ),
    );
    final result = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _inputModalOpen = false;
    widget.onInputModalChanged?.call(false);
    if (View.of(context).viewInsets.bottom == 0) {
      widget.onBannerSuppressedChanged?.call(false);
    } else {
      _bannerRestorePending = true;
    }
    if (result?.accepted == true) {
      setState(() {
        _content.text = result!.text;
        _pendingInput = null;
      });
      await _persistDraft();
      if (mounted) await _save();
    } else {
      setState(() {});
    }
  }

  String get _sceneMessage {
    // Saving is not another question. Keep the complete visible message until
    // the save resolves, including an error message during a retry.
    if (_phase == 'saving' && _savingCharacter == _character) {
      return _savingMessage!;
    }
    final message = switch (_phase == 'saving' ? _savingPhase : _phase) {
      'score' => _prompt(DiaryMoment.score),
      'choice' => _prompt(DiaryMoment.choice),
      'content' || 'error' => _prompt(DiaryMoment.input),
      _ => _reaction(parseJapaneseScore(_score.text)!),
    };
    return _saveError ?? _draftError ?? message;
  }

  @override
  Widget build(BuildContext context) {
    final score = parseJapaneseScore(_score.text) ?? 50;
    final complete = _phase == 'complete';
    final showResult = complete || _paintBehindAd;
    Widget scene(bool result) => DiarySceneFrame(
      catalog: widget.catalog,
      character: _character,
      score: score,
      complete: result,
      message: result ? _reaction(score) : _sceneMessage,
      keyPrefix: 'editor',
      onLayout: (height) => _portraitHeight = height,
      controls: result
          ? DiaryResultPanel(score: score, content: _content.text)
          : _controls(),
    );
    final body = Stack(
      fit: StackFit.expand,
      children: [
        if (_staged)
          Offstage(
            key: const ValueKey('prepared-result'),
            offstage: !showResult,
            child: ExcludeSemantics(
              excluding: !complete,
              child: IgnorePointer(
                ignoring: !complete,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is ScrollStartNotification) {
                      _scrollingBody = true;
                      _cancelIdle();
                    } else if (notification is ScrollEndNotification) {
                      _scrollingBody = false;
                      _armIdle();
                    }
                    return false;
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: complete ? _home : null,
                    child: scene(true),
                  ),
                ),
              ),
            ),
          ),
        if (!showResult) scene(false),
      ],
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
              : Scaffold(
                  resizeToAvoidBottomInset: false,
                  body: SafeArea(child: _withBack(body)),
                ),
        ),
      ),
    );
  }

  Widget _withBack(Widget body) => Stack(
    fit: StackFit.expand,
    children: [
      body,
      if (!_accepting && !{'complete', 'saving'}.contains(_phase))
        Positioned(
          top: 0,
          left: 0,
          width: 48,
          height: 48,
          child: IconButton(
            key: const ValueKey('editor-back'),
            tooltip: '戻る',
            style: IconButton.styleFrom(
              foregroundColor: DiaryTheme.colours(context).muted,
            ),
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
