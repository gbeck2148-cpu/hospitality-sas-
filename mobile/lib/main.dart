import 'package:flutter/material.dart';

import 'app.dart';
import 'app_context.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await mobileStorage.initialize();
  await loadMobileThemePreference();
  runApp(const HospitalityMobileApp());
}
