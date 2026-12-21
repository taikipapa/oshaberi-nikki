import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/home_speech.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/services/subscription.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;

import 'billing_fixture.dart';
import 'entry_recovery_test.dart' show MemoryHistory;
import 'editor_test.dart' show MemoryStore, NoAds;

class DelayedStore extends Fake {
  DelayedStore(super.apple);
  final gate = Completer<void>();
  @override
  Future<rc.CustomerInfo> read() async {
    await gate.future;
    return super.read();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CharacterCatalog catalog;
  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
  });
  final portrait = find.byKey(const ValueKey('home-portrait'));
  final bubble = find.byKey(const ValueKey('home-comment'));
  final write = find.byKey(const ValueKey('home-write'));
  void check(WidgetTester t, String id, HomeLine kind, String face) {
    final image = t.widget<CharacterPortrait>(portrait);
    final speech = t.widget<SpeechBubble>(bubble);
    expect(image.id, id);
    expect(image.expression, face);
    expect(speech.name, catalog.name(id));
    expect(homeLines[id]![kind], contains(speech.text));
  }

  for (final apple in [true, false]) {
    testWidgets(
      'verified history survives a delayed offline read apple=$apple',
      (t) async {
        final history = MemoryHistory();
        final original = subscription;
        Subscription create(Fake store) => Subscription(
          store,
          sales: true,
          clock: () => start,
          history: history,
          account: () async => 'account',
          uptime: () async => 900000,
        );
        final seed = create(Fake(apple)..current = info(apple: apple));
        await seed.refresh();
        expect(seed.active, isTrue);
        seed.dispose();
        final api = DelayedStore(apple)..offline = true;
        final session = create(api);
        useSubscriptionForTest(session);
        addTearDown(() {
          session.dispose();
          useSubscriptionForTest(original);
        });
        final store = MemoryStore()
          ..current = DiaryState(
            settings: DiarySettings({'selectedCharacterId': 'kaito'}),
          );
        await t.pumpWidget(
          DiaryApp(
            store: store,
            catalog: catalog,
            ads: NoAds(),
            clock: () => DateTime(2026, 12, 21, 14),
          ),
        );
        await t.pump();
        expect(session.active, isTrue);
        expect(session.busy, isTrue);
        check(t, 'kaito', HomeLine.noon, 'normal');
        api.gate.complete();
        await t.pumpAndSettle();
        expect(session.checked, isFalse);
        expect(session.active, isTrue);
        check(t, 'kaito', HomeLine.noon, 'normal');
        await t.pump(const Duration(seconds: 2));
        await t.pump();
        check(t, 'kaito', HomeLine.breakTime, 'content');
        await t.pumpWidget(const SizedBox());
      },
    );

    for (final scenario in [
      'paid',
      'failed',
      'expired',
      'free',
      'unlocked',
      'resume',
      'open',
    ]) {
      testWidgets('first home $scenario apple=$apple', (t) async {
        final original = subscription;
        final api = DelayedStore(apple)..offline = scenario == 'failed';
        api.current = info(
          apple: apple,
          paid: scenario != 'free' && scenario != 'expired',
          end: scenario == 'expired'
              ? start.subtract(const Duration(days: 1))
              : null,
        );
        final session = Subscription(api, sales: true, clock: () => start);
        useSubscriptionForTest(session);
        addTearDown(() {
          session.dispose();
          useSubscriptionForTest(original);
        });
        final id = scenario == 'unlocked' ? 'miria' : 'kaito';
        final store = MemoryStore();
        store.current = DiaryState(
          settings: DiarySettings({
            'selectedCharacterId': id,
            'scoreInputMethod': 'manual',
          }),
        );
        await t.pumpWidget(
          DiaryApp(
            store: store,
            catalog: catalog,
            ads: NoAds(),
            clock: () => DateTime(2026, 12, 21, 14),
          ),
        );
        await t.pump();
        expect(write, findsOneWidget);
        expect(session.active, isFalse);
        if (scenario == 'unlocked') {
          check(t, id, HomeLine.noon, 'normal');
        } else {
          expect(
            t.widgetList<CharacterPortrait>(portrait).map((p) => p.id),
            isEmpty,
          );
          expect(bubble, findsNothing);
        }
        await t.pump(const Duration(seconds: 2));
        if (scenario == 'open') {
          await t.tap(write);
          await t.pumpAndSettle();
          expect(write, findsNothing);
        } else if (scenario != 'unlocked') {
          expect(portrait, findsNothing);
          expect(bubble, findsNothing);
        }
        if (scenario == 'resume') {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          await t.pump();
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pump();
          expect(portrait, findsNothing);
        }
        api.gate.complete();
        await t.pump();
        await t.pump();
        expect(store.state.settings.fields['selectedCharacterId'], id);
        if (scenario != 'open' && scenario != 'unlocked') {
          final paid = scenario == 'paid' || scenario == 'resume';
          expect(session.active, paid);
          final shown = paid ? id : 'leon';
          check(t, shown, HomeLine.noon, 'normal');
          await t.pump(const Duration(milliseconds: 1999));
          check(t, shown, HomeLine.noon, 'normal');
          await t.pump(const Duration(milliseconds: 1));
          await t.pump();
          check(t, shown, HomeLine.breakTime, 'content');
          if (scenario == 'failed') {
            api.offline = false;
            t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
            await t.pump();
            t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
            await t.pumpAndSettle();
            expect(session.active, isTrue);
            check(t, id, HomeLine.noon, 'normal');
            expect(store.state.settings.fields['selectedCharacterId'], id);
          }
        }
        await t.pumpWidget(const SizedBox());
      });
    }
  }
}
