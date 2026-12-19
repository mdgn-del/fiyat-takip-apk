import 'package:shared_preferences/shared_preferences.dart';

class SettingsService {
  static const keyIntervalMinutes = 'interval_minutes';
  static const keyNotificationsEnabled = 'notifications_enabled';
  static const keyNotifyOnTarget = 'notify_on_target';
  static const keyNotifyOnDrop = 'notify_on_drop';
  static const keyNotifyOnNewLow = 'notify_on_new_low';
  static const keyNotifyOnBestSourceChange = 'notify_on_best_source_change';

  static const supportedSources = <String>['trendyol', 'hepsiburada', 'n11', 'amazon', 'pazarama'];

  static const sourceLabels = <String, String>{
    'trendyol': 'Trendyol',
    'hepsiburada': 'Hepsiburada',
    'n11': 'n11',
    'amazon': 'Amazon',
    'pazarama': 'Pazarama',
  };

  final SharedPreferences prefs;
  SettingsService(this.prefs);

  int get intervalMinutes => prefs.getInt(keyIntervalMinutes) ?? 30;
  Future<void> setIntervalMinutes(int v) => prefs.setInt(keyIntervalMinutes, v);

  bool get notificationsEnabled => prefs.getBool(keyNotificationsEnabled) ?? true;
  Future<void> setNotificationsEnabled(bool v) => prefs.setBool(keyNotificationsEnabled, v);

  bool get notifyOnTarget => prefs.getBool(keyNotifyOnTarget) ?? true;
  Future<void> setNotifyOnTarget(bool v) => prefs.setBool(keyNotifyOnTarget, v);

  bool get notifyOnDrop => prefs.getBool(keyNotifyOnDrop) ?? true;
  Future<void> setNotifyOnDrop(bool v) => prefs.setBool(keyNotifyOnDrop, v);

  bool get notifyOnNewLow => prefs.getBool(keyNotifyOnNewLow) ?? true;
  Future<void> setNotifyOnNewLow(bool v) => prefs.setBool(keyNotifyOnNewLow, v);

  bool get notifyOnBestSourceChange => prefs.getBool(keyNotifyOnBestSourceChange) ?? true;
  Future<void> setNotifyOnBestSourceChange(bool v) => prefs.setBool(keyNotifyOnBestSourceChange, v);

  bool isSourceEnabled(String source) => prefs.getBool('source_${source}_enabled') ?? true;
  Future<void> setSourceEnabled(String source, bool v) => prefs.setBool('source_${source}_enabled', v);

  String sourceEndpoint(String source) => prefs.getString('source_${source}_endpoint') ?? '';
  Future<void> setSourceEndpoint(String source, String v) => prefs.setString('source_${source}_endpoint', v.trim());

  String sourceApiKey(String source) => prefs.getString('source_${source}_apikey') ?? '';
  Future<void> setSourceApiKey(String source, String v) => prefs.setString('source_${source}_apikey', v.trim());
}
