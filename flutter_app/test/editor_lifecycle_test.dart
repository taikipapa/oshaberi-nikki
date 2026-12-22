import "dart:convert";

import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:material_ui/material_ui.dart";
import "package:oshaberi_nikki/ui/app.dart";
import "package:oshaberi_nikki/domain/models.dart";

import "editor_test.dart" show MemoryStore, NoAds;
import 'grid_order.dart';

import 'package:oshaberi_nikki/services/character_access.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const ch = MethodChannel("com.daitaina.oshaberi/voice");
  final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final other in [false, true]) {
    testWidgets('voice with calendar replacement $other', (t) async {
      t.view.physicalSize = const Size(1179, 2556);
      t.view.devicePixelRatio = 3;
      final c = CharacterCatalog(
        jsonMap(
          jsonDecode(
            (await t.runAsync(
              () => rootBundle.loadString('assets/characters.json'),
            ))!,
          ),
        ),
      );
      final store = MemoryStore();
      store.current = store.current.copy(entries: {}, drafts: {});
      var token = '';
      m.setMockMethodCallHandler(ch, (call) async {
        if (call.method == 'start') {
          token = call.arguments['token'];
          return true;
        }
        return null;
      });
      await t.pumpWidget(
        DiaryApp(
          clock: () => DateTime(2026, 12, 15),
          store: store,
          catalog: c,
          ads: NoAds(),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.byKey(const ValueKey('home-write')));
      if (other) {
        await tap(find.text('カレンダー').last);
        final d = DateTime(2026, 12, 15);
        await tap(
          find.byKey(
            ValueKey('calendar-date-${dateKey(DateTime(d.year, d.month, 1))}'),
          ),
        );
      }
      await tap(find.text('この点数で次へ'));
      await tap(find.byKey(const ValueKey('choose-voice')));
      await tap(find.byKey(const ValueKey('voice-start')));
      expect(token, isNotEmpty);

      await m.handlePlatformMessage(
        ch.name,
        ch.codec.encodeMethodCall(
          MethodCall('event', {
            'token': token,
            'text': '認識できた',
            'done': true,
            'final': true,
          }),
        ),
        (_) {},
      );
      await t.pump();
      await t.pumpAndSettle();
      final text = t.widget<TextField>(find.byType(TextField)).controller!.text;

      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
      m.setMockMethodCallHandler(ch, null);
      expect(text, '認識できた');
    });
  }
  late CharacterCatalog c;
  setUpAll(() async {
    c = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
  });
  for (final what in ['expire', 'draft', 'calendar', 'past']) {
    testWidgets(what, (t) async {
      t.view.physicalSize = const Size(1179, 2556);
      t.view.devicePixelRatio = 3;
      var now = DateTime(2026, 12, 31, 23, 59, 54);
      final store = MemoryStore(), ads = NoAds();
      if (what == 'expire') {
        await store.updateSettings(
          (s) => earnedCharacterUpdate(
            s,
            'lilith',
            DateTime(2026, 12, 25, 15),
            now: now,
            grantId: 'QA',
          ),
        );
      }
      await t.pumpWidget(
        DiaryApp(store: store, catalog: c, ads: ads, clock: () => now),
      );
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      if (what == 'expire') {
        await tap(find.text('キャラクター').last);
        expect(gridOrder(t).first, 'lilith');
        now = DateTime(2027, 1, 1);
        await t.pump(const Duration(seconds: 7));
        await t.pumpAndSettle();
        expect(gridOrder(t).first, 'miria');
      } else if (what == 'draft') {
        await tap(find.byKey(const ValueKey('home-write')));
        await tap(find.text('この点数で次へ'));
        await tap(find.byKey(const ValueKey('choose-manual')));
        await t.enterText(
          find.byKey(const ValueKey('modal-input')),
          'TEST-123',
        );
        store.failDraft = true;
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('input-modal')), findsOneWidget);
        expect(
          t.widget<TextField>(find.byType(TextField)).controller!.text,
          'TEST-123',
        );
        store.failDraft = false;
        await tap(find.byKey(const ValueKey('draft-retry')));
        expect(
          store.state.drafts.values.last["pendingInput"]["text"],
          'TEST-123',
        );
        expect(find.byKey(const ValueKey('input-modal')), findsNothing);
      } else {
        if (what == 'past') {
          await tap(find.text('カレンダー').last);
          await t.fling(find.text('2026年12月'), const Offset(140, 0), 800);
          await t.pumpAndSettle();
          expect(find.text('2026年11月'), findsOneWidget);
          await tap(find.text('ホーム').last);
        }
        now = DateTime(2027, 1, 1);
        await t.pump(const Duration(seconds: 7));
        await t.pumpAndSettle();
        await tap(find.text('カレンダー').last);
        expect(
          find.text(what == 'past' ? '2026年11月' : '2027年1月'),
          findsOneWidget,
        );
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });
  }
}
