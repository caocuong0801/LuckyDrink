import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'net/room_client.dart';
import 'state/app_controller.dart';
import 'state/settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
