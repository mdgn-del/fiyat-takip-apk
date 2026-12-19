import '../../models/search_result.dart';
import '../settings_service.dart';

abstract class SourceAdapter {
  String get id;
  String get label;
  Future<List<SearchResult>> search(String query, SettingsService settings);
}
