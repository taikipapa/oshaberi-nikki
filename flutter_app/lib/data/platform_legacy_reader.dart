import 'package:flutter/services.dart';

import 'migration.dart';

class PlatformLegacyReader implements LegacyReader {
  static const channel = MethodChannel('com.daitaina.oshaberi/legacy_storage');
  @override
  Future<Map<String, String>> read() async {
    final result = await channel.invokeMapMethod<String, String>('readLegacy');
    if (result == null) {
      throw StateError('Old storage reader returned no result');
    }
    return Map.unmodifiable(result);
  }
}
