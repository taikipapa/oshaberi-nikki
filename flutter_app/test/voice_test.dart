import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/services/voice_input.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.daitaina.oshaberi/voice');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  Future<void> event(Map<String, dynamic> args) async {
    final reply = Completer<void>();
    messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall('event', args)),
      (_) => reply.complete(),
    );
    await reply.future;
  }

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test(
    'stop keeps the shown words at once and drops every later result',
    () async {
      var token = '';
      messenger.setMockMethodCallHandler(channel, (call) async {
        final args = Map<String, dynamic>.from(call.arguments as Map);
        if (call.method == 'start') {
          token = args['token'] as String;
          return true;
        }
        if (call.method == 'cancel') {
          final id = args['token'];
          await event({'token': id, 'text': '公園に行った', 'final': true});
          await event({'token': id, 'done': true});
        }
        return null;
      });
      final voice = VoiceInput();
      await voice.start('今日は');
      final old = token;
      await event({'token': old, 'text': '公園'});
      expect(voice.text, '今日は公園');
      final stopping = voice.stop();
      expect(voice.active, isFalse);
      expect(voice.busy, isFalse);
      await stopping;
      expect(voice.text, '今日は公園');
      await voice.start(voice.text);
      await event({'token': old, 'text': '古い結果', 'final': true, 'done': true});
      expect(voice.active, isTrue);
      expect(voice.text, '今日は公園');
      await event({
        'token': token,
        'text': 'また明日',
        'final': true,
        'done': true,
      });
      expect(voice.text, '今日は公園また明日');
      voice.dispose();
    },
  );
  test('stop with no speech leaves the microphone silent', () async {
    late String token;
    messenger.setMockMethodCallHandler(channel, (call) async {
      token = (call.arguments as Map)['token'] as String;
      return true;
    });
    final voice = VoiceInput();
    await voice.start('');
    await event({'token': token, 'error': true, 'done': true});
    expect(voice.active, isFalse);
    expect(voice.message, isNull);
    voice.dispose();
  });
  test('denied permissions preserve baseline and release busy state', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'start' ? false : null,
    );
    final voice = VoiceInput();
    await voice.start('消さない');
    expect(voice.text, '消さない');
    expect(voice.active, isFalse);
    expect(voice.busy, isFalse);
    expect(voice.message, isNotNull);
    voice.dispose();
  });
  test(
    'permission result after stop cannot start or overwrite another session',
    () async {
      final permission = Completer<bool>();
      var token = '';
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'start') {
          token = (call.arguments as Map)['token'] as String;
          return permission.future;
        }
        if (call.method == 'stop') await event({'token': token, 'done': true});
        return null;
      });
      final voice = VoiceInput();
      final start = voice.start('先にある本文');
      await Future<void>.delayed(Duration.zero);
      expect(voice.preparing, isTrue);
      await voice.stop();
      expect(voice.preparing, isFalse);
      permission.complete(true);
      await start;
      expect(voice.active, isFalse);
      expect(voice.text, '先にある本文');
      voice.dispose();
    },
  );
  test('partial-only natural ending stays visible without a notice', () async {
    var token = '';
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'start') {
        token = (call.arguments as Map)['token'] as String;
        return true;
      }
      return null;
    });
    final voice = VoiceInput();
    await voice.start('');
    await event({'token': token, 'text': '七十'});
    await event({'token': token, 'done': true});
    expect(voice.text, '七十');
    expect(voice.message, isNull);
    voice.dispose();
  });
  test('empty OS final cannot discard an already visible partial', () async {
    var token = '';
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'start') {
        token = (call.arguments as Map)['token'] as String;
        return true;
      }
      return null;
    });
    final voice = VoiceInput();
    await voice.start('既存の本文');
    await event({'token': token, 'text': '途中の音声'});
    await event({'token': token, 'text': '', 'final': true, 'done': true});
    expect(voice.text, '既存の本文途中の音声');
    expect(voice.message, isNull);
    voice.dispose();
  });
}
