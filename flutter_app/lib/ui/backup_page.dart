import 'dart:async';

import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';

import '../data/backup_data.dart';
import '../data/diary_store.dart';
import '../services/backup_service.dart';
import '../services/banner_guard.dart';

class _BackupWarning extends StatelessWidget {
  const _BackupWarning({required this.protected});
  final bool protected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = protected
        ? '機種変更や再インストールの前にパスワードを控えてください。\n新しい端末や再インストール後は、保存したパスワードを確認できません。'
        : '日記や下書きは暗号化されず\nファイルを持つ人なら誰でも読めてしまいます';
    return Semantics(
      key: const ValueKey('backup-warning'),
      container: true,
      excludeSemantics: true,
      label: '注意。$text',
      child: Container(
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: colors.onErrorContainer,
              size: 22,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.onErrorContainer, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<String?> _password(BuildContext context, bool saving) =>
    showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _Password(saving),
    );

class _Password extends StatefulWidget {
  const _Password(this.saving);
  final bool saving;
  @override
  State<_Password> createState() => _PasswordState();
}

class _PasswordState extends State<_Password> with WidgetsBindingObserver {
  final shown = <TextEditingController>{};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && mounted) setState(shown.clear);
  }

  final first = TextEditingController(), again = TextEditingController();
  String? error;
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    first.dispose();
    again.dispose();
    super.dispose();
  }

  Widget field(TextEditingController c, String label) => TextField(
    controller: c,
    obscureText: !shown.contains(c),
    autofillHints: null,
    enableInteractiveSelection: false,
    enableSuggestions: false,
    autocorrect: false,
    enableIMEPersonalizedLearning: false,
    decoration: InputDecoration(
      labelText: label,
      suffixIcon: IconButton(
        tooltip: shown.contains(c) ? '入力を隠す' : '入力を表示',
        onPressed: () => setState(() {
          if (!shown.remove(c)) shown.add(c);
        }),
        icon: Icon(
          shown.contains(c)
              ? Icons.visibility_off_outlined
              : Icons.visibility_outlined,
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.saving ? 'パスワードを設定' : 'パスワードを入力'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.saving
                ? '12文字以上で設定してください。この端末のアプリ内だけに保存します。'
                : '保存時のパスワードを入力してください。',
          ),
          field(first, 'パスワード'),
          if (widget.saving) field(again, 'もう一度入力'),
          if (error != null)
            Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('キャンセル'),
      ),
      FilledButton(
        onPressed: () {
          if (!validPassword(first.text)) {
            setState(() => error = '12文字以上、UTF-8で1024バイト以内にしてください。');
            return;
          }
          if (widget.saving && first.text != again.text) {
            setState(() => error = 'パスワードが一致しません。');
            return;
          }
          Navigator.pop(context, first.text);
        },
        child: Text(widget.saving ? '次へ' : '内容を確認'),
      ),
    ],
  );
}

Future<bool> confirmBackup(
  BuildContext context,
  String title,
  String message,
  String yes,
  String no,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(message)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(no)),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;

enum BackupStart { save, restore }

class BackupPage extends StatefulWidget {
  const BackupPage({
    super.key,
    required this.store,
    required this.onRestore,
    this.onSaved,
    this.start,
  });
  final DiaryStore store;
  final VoidCallback onRestore;
  final VoidCallback? onSaved;
  final BackupStart? start;
  @override
  State<BackupPage> createState() => BackupPageState();
}

class BackupPageState extends State<BackupPage> with WidgetsBindingObserver {
  bool get blocked => busy || settingsBusy || _launchPending;
  late bool _launchPending = widget.start != null;
  BackupPolicy? policy;
  bool settingsBusy = false;
  String? revealed;
  Timer? hideTimer;
  bool active = true;
  void _hide() {
    hideTimer?.cancel();
    revealed = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false) _hide();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    active = state == AppLifecycleState.resumed;
    if (!active && mounted) setState(_hide);
  }

  Future<void> _notifyNative(String method, [Object? value]) async {
    try {
      await backupChannel.invokeMethod<void>(method, value);
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hide();
    unawaited(_notifyNative('cancelReveal'));
    unawaited(_notifyNative('secureWindow', false));
    super.dispose();
  }

  Future<void> _load() async {
    try {
      policy = await service.policy();
    } catch (_) {
      policy = null;
      message = '保護設定を確認できません。端末のロックを解除して再確認してください。';
    }
    if (mounted) setState(() {});
  }

  Future<void> _showSecret() async {
    if (settingsBusy || busy) return;
    if (revealed != null) {
      setState(_hide);
      return;
    }
    setState(() {
      settingsBusy = true;
      message = null;
    });
    try {
      final value = await BannerScope.system(
        context,
        () => backupChannel.invokeMethod<String>('reveal'),
      );
      if (value == null) return;
      // Device credentials can complete just before the resumed event.
      for (var i = 0; mounted && !active && i < 30; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (!mounted || !active || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      setState(() => revealed = value);
      hideTimer = Timer(const Duration(seconds: 20), () {
        if (mounted) setState(_hide);
      });
    } on PlatformException catch (error) {
      message = error.code == 'lock'
          ? '表示には端末の画面ロックが必要です。'
          : '本人確認ができなかったため表示できません。';
    } catch (_) {
      message = 'パスワードを表示できませんでした。';
    } finally {
      if (mounted) setState(() => settingsBusy = false);
    }
  }

  Future<bool> _setPassword() async {
    final secret = await _password(context, true);
    if (!mounted || secret == null) return false;
    final next = await service.policy('setPassword', secret);
    if (!next.protected || !next.saved) throw PasswordUnavailable();
    policy = next;
    return true;
  }

  Future<void> _configure({bool? enable}) async {
    if (busy || settingsBusy) return;
    setState(() {
      _hide();
      settingsBusy = true;
      message = null;
    });
    try {
      if (enable == null) {
        if (policy?.saved == true &&
            !await confirmBackup(
              context,
              'パスワードを変更しますか？',
              '変更前のファイルには元のパスワードが必要です。元のパスワードを控えてから変更してください。',
              '変更する',
              'キャンセル',
            )) {
          return;
        }
        if (!mounted) return;
        if (await _setPassword()) message = 'パスワードを保存しました。';
      } else {
        if (!enable &&
            !await confirmBackup(
              context,
              'パスワード保護をオフにしますか？',
              '次から暗号化せずに保存します。ファイルを入手した人は日記や下書きを読めます。これまでのファイルと保存済みパスワードは変わりません。',
              '保護をオフにする',
              'キャンセル',
            )) {
          return;
        }
        if (!mounted) return;
        policy = await service.policy('setProtection', enable);
        if (enable && policy?.saved == false && mounted) await _setPassword();
      }
    } catch (_) {
      policy = null;
      message = '保護設定を保存できませんでした。再確認してください。';
    } finally {
      if (mounted) setState(() => settingsBusy = false);
    }
  }

  late final service = BackupService(widget.store);
  bool busy = false, cancelled = false;
  String? message;
  String stage = '';
  int step = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_notifyNative('secureWindow', true));
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      setState(() => _launchPending = false);
      if (widget.start == BackupStart.save) {
        unawaited(_run(BackupMode.automatic));
      }
      if (widget.start == BackupStart.restore) unawaited(_run(null));
    });
  }

  void progress(int n, String text) {
    if (!mounted || cancelled) throw BackupCancelled();
    if (mounted) {
      setState(() {
        stage = text;
        step = n;
      });
    }
  }

  Future<void> _run(BackupMode? mode) async {
    if (busy || settingsBusy) return;
    setState(() {
      _hide();
      busy = true;
      cancelled = false;
      message = null;
      step = 0;
      stage = mode == null ? 'ファイルを選択してください' : '準備しています';
    });
    try {
      if (mode != null) {
        final current = await service.policy();
        if (!mounted) return;
        policy = current;
        if (current.protected && !current.saved && !await _setPassword()) {
          return;
        }
        if (!mounted) return;
        final name = await BannerScope.system(
          context,
          () => service.save(mode, progress),
        );
        widget.onSaved?.call();
        message = 'バックアップが完了しました\n$name';
      } else {
        final bytes = await BannerScope.system(context, service.pick);
        if (!mounted || bytes == null) return;
        RestorePlan? plan;
        if (!encryptedBackup(bytes)) {
          plan = await service.inspect(bytes, null, progress);
        } else {
          if (policy?.saved == true) {
            try {
              plan = await service.inspect(bytes, null, progress);
            } on PlatformException {
              /* An older file may use a different password. */
            }
          }
          if (plan == null) {
            if (!mounted || cancelled) return;
            final password = await _password(context, false);
            if (password == null || !mounted) return;
            plan = await service.inspect(bytes, password, progress);
          }
        }
        if (!mounted) return;
        if (cancelled) throw BackupCancelled();
        if (plan.conflicts.isNotEmpty) {
          message =
              '同じ日付またはIDに異なる記録があります。\n${plan.conflicts.join('、')}\n上書きを防ぐため、何も復元していません。';
          return;
        }
        final restoreSettings = await _preview(plan);
        if (!mounted || restoreSettings == null) return;
        progress(5, 'まとめて復元しています');
        await widget.store.restoreBackup(plan, preferences: restoreSettings);
        if (!mounted) return;
        widget.onRestore();
        message =
            '復元が完了しました\n日記${plan.additions.length}件・下書き${plan.newDrafts.length}件を追加しました。';
      }
    } on BackupCancelled {
      if (cancelled) message = '処理を中断しました。保存中のファイルが残ることがあります。';
      return;
    } on PasswordUnavailable {
      message = 'パスワードの設定を確認してください。保護なしでは保存しません。';
    } on BackupTooLarge {
      message = '容量の上限（32 MB）を超えています。保存していません。';
    } on BackupChanged {
      message = '途中でデータが変わりました。最新の内容でもう一度保存してください。';
    } on StateError {
      message = 'データが更新されました。内容を確認し直してください。';
    } catch (_) {
      message = mode == null
          ? '復元を確認できませんでした。ファイル、パスワードと空き容量を確認してください。'
          : 'バックアップの完了を確認できませんでした。空き容量と保存先を確認してください。自動保存先は選び直せます。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<bool?> _preview(RestorePlan plan) {
    bool prefs = plan.base.entries.isEmpty && plan.base.drafts.isEmpty;
    return showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('復元内容の確認'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '追加する日記 ${plan.additions.length}件\n追加する下書き ${plan.newDrafts.length}件\n同じ内容のため除外 ${plan.duplicates}件',
                ),
                const Text('現在の日記と下書きは残ります。購入や広告の利用権は変更しません。'),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: prefs,
                  onChanged: (v) => update(() => prefs = v == true),
                  title: const Text('設定も復元する'),
                  subtitle: const Text(
                    '配色・入力方法・キャラクター・通知時刻を保存時の設定に変更します。通知のオン／オフは変わりません。',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed:
                  (!prefs && plan.additions.isEmpty && plan.newDrafts.isEmpty)
                  ? null
                  : () => Navigator.pop(c, prefs),
              child: const Text('復元する'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _disable() async {
    if (busy ||
        !await confirmBackup(
          context,
          '自動バックアップをオフにしますか？',
          '保存済みのファイルは残ります。',
          'オフにする',
          'キャンセル',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      busy = true;
      cancelled = false;
      message = null;
      step = 0;
      stage = '設定を保存しています';
    });
    try {
      await widget.store.disableBackup();
    } catch (_) {
      message = '設定を保存できませんでした。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.store.state, local = localBackup(state);
    final enabled = local['folder'] is String;
    final date = DateTime.tryParse(local['last']?.toString() ?? '')?.toLocal();
    return PopScope(
      canPop: !blocked,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('バックアップ'),
          automaticallyImplyLeading: !blocked,
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
            children: [
              if (busy) ...[
                const SizedBox(height: 24),
                LinearProgressIndicator(value: step / 6),
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(stage, textAlign: TextAlign.center),
                ),
                if (step > 0 && step < 5)
                  TextButton(
                    onPressed: cancelled
                        ? null
                        : () => setState(() => cancelled = true),
                    child: Text(cancelled ? '中断しています' : '中断する'),
                  ),
              ] else ...[
                if (message != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Semantics(liveRegion: true, child: Text(message!)),
                    ),
                  ),
                if (date == null)
                  const ColoredBox(
                    color: Color(0xfffff3bd),
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(Icons.warning_rounded, color: Color(0xffab7200)),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'まだバックアップしていません',
                              style: TextStyle(
                                color: Color(0xff543900),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Text(
                    '最終保存　${date.toString().substring(0, 16)}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _run(BackupMode.manual),
                  icon: const Icon(Icons.save_outlined),
                  label: const Text('手動バックアップ'),
                ),
                const Text('選んだフォルダに .oshaberi ファイルを新しく作ります'),
                const SizedBox(height: 12),
                SwitchListTile(
                  key: const ValueKey('backup-protected'),
                  contentPadding: EdgeInsets.zero,
                  value: policy?.protected ?? true,
                  title: const Text('パスワード保護'),
                  subtitle: policy == null
                      ? const Text('設定を確認してください')
                      : policy!.protected
                      ? const Text('暗号化して保存します')
                      : null,
                  onChanged: settingsBusy || policy == null
                      ? null
                      : (v) => _configure(enable: v),
                ),
                if (policy == null)
                  TextButton(onPressed: _load, child: const Text('再確認')),
                if (policy?.saved == true)
                  Row(
                    children: [
                      Expanded(
                        child: revealed == null
                            ? const Text('保存済み　••••••••')
                            : ExcludeSemantics(
                                child: Text(revealed!, softWrap: true),
                              ),
                      ),
                      IconButton(
                        tooltip: revealed == null ? '本人確認して表示' : 'パスワードを隠す',
                        onPressed: settingsBusy ? null : _showSecret,
                        icon: Icon(
                          revealed == null
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ],
                  ),
                if (policy?.protected == true)
                  TextButton(
                    key: const ValueKey('backup-set-password'),
                    onPressed: settingsBusy ? null : () => _configure(),
                    child: Text(
                      policy?.saved == true ? 'パスワードを変更' : 'パスワードを設定',
                    ),
                  ),
                if (policy != null)
                  _BackupWarning(protected: policy!.protected),
                const Divider(height: 32),
                SwitchListTile(
                  key: const ValueKey('backup-auto'),
                  contentPadding: EdgeInsets.zero,
                  value: enabled,
                  onChanged: (v) => v ? _run(BackupMode.setup) : _disable(),
                  title: const Text('自動バックアップ'),
                  subtitle: const Text('最初に保存先を選び\n次回から起動時に自動保存します'),
                ),
                if (enabled) ...[
                  OutlinedButton(
                    onPressed: () => _run(BackupMode.automatic),
                    child: const Text('今すぐバックアップ'),
                  ),
                  TextButton(
                    onPressed: () => _run(BackupMode.setup),
                    child: const Text('保存先を選び直す'),
                  ),
                ],
                const Divider(height: 32),
                OutlinedButton.icon(
                  onPressed: () => _run(null),
                  icon: const Icon(Icons.folder_open),
                  label: const Text('バックアップから復元'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
