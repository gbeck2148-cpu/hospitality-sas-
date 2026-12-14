import 'package:flutter/material.dart';

import 'data/hospitality_api.dart';
import 'data/mobile_storage.dart';

final MobileStorage mobileStorage = MobileStorage();
final HospitalityApi hospitalityApi = HospitalityApi(storage: mobileStorage);
final ValueNotifier<ThemeMode> mobileThemeMode = ValueNotifier(
  ThemeMode.system,
);
final ValueNotifier<String?> mobileThemePreferenceError = ValueNotifier(null);
final MobileStorage _themeStorage = mobileStorage;

Future<void> loadMobileThemePreference() async {
  try {
    final saved = await _themeStorage.read(key: 'mobile_theme_mode');
    mobileThemeMode.value = switch (saved) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    mobileThemePreferenceError.value = null;
  } catch (error) {
    mobileThemePreferenceError.value = error.toString();
  }
}

Future<void> setMobileThemeMode(ThemeMode mode) async {
  try {
    await _themeStorage.write(key: 'mobile_theme_mode', value: mode.name);
    mobileThemeMode.value = mode;
    mobileThemePreferenceError.value = null;
  } catch (error) {
    mobileThemePreferenceError.value = error.toString();
    rethrow;
  }
}

const Color enamel = Color(0xFF142B43);
const Color indigo = Color(0xFF4968BB);
const Color teal = Color(0xFF2D9A8D);
const Color amber = Color(0xFFE6B642);
const Color ground = Color(0xFFF4F6FB);
const Color ink = Color(0xFF202B40);
const Color line = Color(0xFFDDE2EC);

class MobileSession {
  const MobileSession({
    required this.principal,
    required this.tenant,
    required this.email,
  });

  final ApiPrincipal principal;
  final String tenant;
  final String email;
}
