import 'dart:async';

import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ads/ad_config.dart';
import 'app.dart';
import 'net/room_client.dart';
import 'state/app_controller.dart';
import 'state/settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Fire-and-forget: ads must never delay startup.
  if (AdConfig.enabled) unawaited(MobileAds.instance.initialize());
  final prefs = await SharedPreferences.getInstance();
  final settings = Settings(prefs);
  final client = RoomClient(
    url: Uri.parse(settings.serverUrl),
    credentials: PrefsCredentialsStore(prefs),
  );
  final controller = AppController(client: client, settings: settings);
  runApp(LuckyDrinkApp(controller: controller));
  await controller.start();
}
