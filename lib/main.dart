import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/database.dart';
import 'services/background_service.dart';
import 'services/notification_service.dart';
import 'services/tracking_service.dart';
import 'ui/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('tr_TR', null);
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase();
  final notifications = NotificationService();
  await notifications.init();
  final tracking = TrackingService(db: db, prefs: prefs, notifications: notifications);
  await BackgroundService.init(tracking: tracking);
  await BackgroundService.registerPeriodicTask(prefs);
  runApp(FiyatTakipApp(db: db, prefs: prefs, notifications: notifications, tracking: tracking));
}

class FiyatTakipApp extends StatelessWidget {
  final AppDatabase db;
  final SharedPreferences prefs;
  final NotificationService notifications;
  final TrackingService tracking;

  const FiyatTakipApp({
    super.key,
    required this.db,
    required this.prefs,
    required this.notifications,
    required this.tracking,
  });

  @override
  Widget build(BuildContext context) {
    final seed = Colors.teal;
    return MaterialApp(
      title: 'Fiyat Takip',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.light),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: HomeScreen(db: db, prefs: prefs, notifications: notifications, tracking: tracking),
    );
  }
}
