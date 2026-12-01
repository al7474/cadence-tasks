import 'package:cadence_tasks/app/cadence_app.dart';
import 'package:cadence_tasks/app/providers.dart';
import 'package:cadence_tasks/infrastructure/background/background_sync_worker.dart';
import 'package:cadence_tasks/infrastructure/firebase/firebase_bootstrap.dart';
import 'package:cadence_tasks/infrastructure/widgets/today_widget_interactivity.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, defaultTargetPlatform, kIsWeb;
// Keep compatibility with the declared Flutter 3.38.1 minimum.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  final savedThemeMode = themeModeFromPreferences(preferences);
  final firebaseState = await initializeFirebase();
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    final registered = await HomeWidget.registerInteractivityCallback(
      todayWidgetInteractivityCallback,
    );
    if (registered != true) {
      debugPrint('Today widget actions could not be registered.');
    }
  }
  await scheduleBackgroundCloudSync(firebaseState);

  runApp(
    ProviderScope(
      overrides: [
        firebaseBootstrapStateProvider.overrideWithValue(firebaseState),
        sharedPreferencesProvider.overrideWithValue(preferences),
        themeModeProvider.overrideWith((ref) => savedThemeMode),
      ],
      child: const CadenceApp(),
    ),
  );
}
