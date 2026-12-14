import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class MobileStorage {
  MobileStorage({FlutterSecureStorage? secureStorage})
    : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  MobileStorage.inMemory()
    : _secureStorage = const FlutterSecureStorage(),
      _useInMemoryStorage = true;

  static const _runtimeChannel = MethodChannel(
    'com.hospitalityos.mobile/runtime',
  );

  final FlutterSecureStorage _secureStorage;
  final Map<String, String> _memory = {};
  bool _useInMemoryStorage = false;

  Future<void> initialize() async {
    if (!kDebugMode || !Platform.isIOS) return;
    _useInMemoryStorage =
        await _runtimeChannel.invokeMethod<bool>('isSimulator') ?? false;
  }

  Future<String?> read({required String key}) async {
    if (_useInMemoryStorage) return _memory[key];
    return _secureStorage.read(key: key);
  }

  Future<void> write({required String key, required String value}) async {
    if (_useInMemoryStorage) {
      _memory[key] = value;
      return;
    }
    await _secureStorage.write(key: key, value: value);
  }

  Future<void> delete({required String key}) async {
    if (_useInMemoryStorage) {
      _memory.remove(key);
      return;
    }
    await _secureStorage.delete(key: key);
  }
}
