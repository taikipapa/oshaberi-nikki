import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

/// A single device-only record. The native side authenticates every field.
abstract interface class AccessHistory {
  Future<String?> load();
  Future<void> replace(String? value);
}

class DeviceAccessHistory implements AccessHistory {
  const DeviceAccessHistory();
  static const _channel = MethodChannel('com.daitaina.oshaberi/links');
  static Future<int> uptime() async =>
      (await _channel.invokeMethod<int>('accessUptime'))!;
  @override
  Future<String?> load() => _channel.invokeMethod<String>('readAccessHistory');
  @override
  Future<void> replace(String? value) =>
      _channel.invokeMethod<void>('replaceAccessHistory', value);
}

String accessScope(String account, bool apple, bool sandbox) {
  if (account.trim().isEmpty) throw const FormatException();
  return sha256
      .convert(
        utf8.encode(jsonEncode(['oshaberi-v1', account, apple, sandbox])),
      )
      .toString();
}

// An interface is not proof of Internet access. Only a verified response
// confirms a successful query. Missing permissions and timeouts are unknown.
Future<bool> noNetworkInterface() async {
  try {
    final interfaces = await NetworkInterface.list().timeout(
      const Duration(seconds: 2),
    );
    return interfaces.every((i) => i.addresses.isEmpty);
  } catch (_) {
    return false;
  }
}
