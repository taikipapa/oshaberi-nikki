import 'package:material_ui/material_ui.dart';

import '../data/diary_store.dart';
import '../services/banner_guard.dart';
import '../services/diary_prompts.dart';

class ReminderSettings extends StatefulWidget {
  const ReminderSettings({super.key, required this.store, required this.clock});
  final DiaryStore store;
  final DateTime Function() clock;
  @override
  State<ReminderSettings> createState() => _ReminderSettingsState();
}

class _ReminderSettingsState extends State<ReminderSettings>
    with WidgetsBindingObserver {
  bool busy = false;
  String? message;
  static const denied = '通知が許可されていません。端末の設定で通知を許可してください。';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    if (busy || !reminderEnabled(widget.store.state.settings)) return;
    try {
      final ok = await promptChannel.invokeMethod<bool>('authorized');
      if (mounted && !busy) {
        setState(() => message = ok == true ? null : denied);
      }
    } catch (_) {
      if (mounted) setState(() => message = '通知の許可を確認できませんでした');
    }
  }

  Future<void> _change({bool? enabled, int? minute}) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    final store = widget.store;
    final clock = widget.clock;
    try {
      if (enabled == true &&
          await BannerScope.system(
                context,
                () => promptChannel.invokeMethod<bool>('authorize'),
              ) !=
              true) {
        message = denied;
        return;
      }
      if (!mounted) return;
      await store.updateSettings(
        (_) => {'dailyReminder': ?enabled, 'reminderMinute': ?minute},
      );
      final ok = await syncReminder(store.state, clock());
      if (!ok) message = '通知を更新できませんでした。端末の通知設定をご確認ください。';
    } catch (_) {
      message = '設定を保存できませんでした。もう一度お試しください。';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.store.state.settings;
    final minute = reminderMinute(settings);
    final time = TimeOfDay(hour: minute ~/ 60, minute: minute % 60);
    return Scaffold(
      appBar: AppBar(title: const Text('通知設定')),
      body: SafeArea(
        child: ListView(
          children: [
            SwitchListTile(
              key: const ValueKey('daily-reminder'),
              secondary: const Icon(Icons.notifications_outlined),
              title: const Text('日記の通知'),
              subtitle: const Text('今日の日記がまだないときに選択中のキャラクターがお知らせします'),
              value: reminderEnabled(settings),
              onChanged: busy ? null : (v) => _change(enabled: v),
            ),
            ListTile(
              key: const ValueKey('reminder-time'),
              leading: const Icon(Icons.schedule),
              title: const Text('通知時刻'),
              trailing: Text(
                '${time.hour.toString().padLeft(2, "0")}:${time.minute.toString().padLeft(2, "0")}',
              ),
              onTap: busy
                  ? null
                  : () async {
                      final selected = await showTimePicker(
                        context: context,
                        initialTime: time,
                      );
                      if (mounted && selected != null) {
                        await _change(
                          minute: selected.hour * 60 + selected.minute,
                        );
                      }
                    },
            ),
            if (message != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  message!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
