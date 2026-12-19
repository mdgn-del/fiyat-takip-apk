import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../data/database.dart';
import 'notification_service.dart';
import 'settings_service.dart';
import 'tracking_service.dart';

const String kPeriodicTaskName = 'price_check_periodic';
const String kPeriodicTaskUnique = 'price_check_periodic_unique';

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase();
      final notifications = NotificationService();
      await notifications.init();
      final tracking = TrackingService(db: db, prefs: prefs, notifications: notifications);
      await tracking.checkAllActiveProducts();
      return Future.value(true);
    } catch (_) {
      return Future.value(false);
    }
  });
}

class BackgroundService {
  static bool _initialized = false;

  static Future<void> init({TrackingService? tracking}) async {
    if (_initialized) return;
    await Workmanager().initialize(callbackDispatcher, isInDebugMode: false);
    _initialized = true;
  }

  static Future<void> registerPeriodicTask(SharedPreferences prefs) async {
    final settings = SettingsService(prefs);
    final minutes = settings.intervalMinutes.clamp(15, 24 * 60);
    await Workmanager().cancelByUniqueName(kPeriodicTaskUnique);
    await Workmanager().registerPeriodicTask(
      kPeriodicTaskUnique,
      kPeriodicTaskName,
      frequency: Duration(minutes: minutes),
      existingWorkPolicy: ExistingWorkPolicy.update,
      constraints: Constraints(networkType: NetworkType.connected),
      backoffPolicy: BackoffPolicy.linear,
      backoffPolicyDelay: const Duration(minutes: 10),
    );
  }
}
