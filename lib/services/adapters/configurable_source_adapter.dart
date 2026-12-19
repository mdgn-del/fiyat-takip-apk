import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/search_result.dart';
import '../settings_service.dart';
import 'source_adapter.dart';

/// Generic adapter for an authorized/permissioned JSON search endpoint.
/// Expected (flexible): {"results":[{"title","price","currency","url","seller"}]} or a JSON list.
class ConfigurableSourceAdapter implements SourceAdapter {
  @override
  final String id;
  @override
  final String label;

  ConfigurableSourceAdapter({required this.id, required this.label});

  @override
  Future<List<SearchResult>> search(String query, SettingsService settings) async {
    final endpoint = settings.sourceEndpoint(id);
    if (endpoint.isEmpty) return const [];
    final uri = _buildUri(endpoint, query);
    final headers = <String, String>{'Accept': 'application/json'};
    final apiKey = settings.sourceApiKey(id);
    if (apiKey.isNotEmpty) {
      headers['Authorization'] = 'Bearer $apiKey';
      headers['X-Api-Key'] = apiKey;
    }
    final resp = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      return const [];
    }
    final decoded = json.decode(resp.body);
    final items = _extractItems(decoded);
    final results = <SearchResult>[];
    for (final item in items) {
      if (item is! Map) continue;
      final map = item.map((k, v) => MapEntry(k.toString(), v));
      final title = _pickString(map, ['title', 'name', 'productName', 'product_title']);
      final url = _pickString(map, ['url', 'link', 'productUrl', 'product_url']);
      final price = _pickPrice(map, ['price', 'currentPrice', 'salePrice', 'price_try', 'amount']);
      final currency = _pickString(map, ['currency', 'currencyCode']) ?? 'TRY';
      final seller = _pickString(map, ['seller', 'store', 'merchant', 'shop']);
      if (title == null || url == null) continue;
      results.add(SearchResult(
        source: id,
        title: title,
        price: price,
        currency: currency,
        url: url,
        seller: seller,
      ));
    }
    return results;
  }

  Uri _buildUri(String endpoint, String query) {
    final base = Uri.parse(endpoint);
    final params = Map<String, String>.from(base.queryParameters);
    params.putIfAbsent('q', () => query);
    params.putIfAbsent('query', () => query);
    return base.replace(queryParameters: params);
  }

  List<dynamic> _extractItems(dynamic decoded) {
    if (decoded is List) return decoded;
    if (decoded is Map) {
      for (final key in ['results', 'items', 'products', 'data', 'offers']) {
        final v = decoded[key];
        if (v is List) return v;
        if (v is Map && v['items'] is List) return v['items'] as List;
      }
    }
    return const [];
  }

  String? _pickString(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final v = map[k];
      if (v == null) continue;
      final s = v.toString().trim();
      if (s.isNotEmpty) return s;
    }
    return null;
  }

  double? _pickPrice(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final v = map[k];
      final p = _toDouble(v);
      if (p != null) return p;
    }
    return null;
  }

  double? _toDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    var s = v.toString().trim();
    if (s.isEmpty) return null;
    s = s.replaceAll(RegExp(r'[^0-9,\.]'), '');
    if (s.isEmpty) return null;
    // Handle 12.999,90 (TR) and 12,999.90 (EN)
    final hasComma = s.contains(',');
    final hasDot = s.contains('.');
    if (hasComma && hasDot) {
      if (s.lastIndexOf(',') > s.lastIndexOf('.')) {
        s = s.replaceAll('.', '').replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    } else if (hasComma) {
      // could be decimal comma
      final parts = s.split(',');
      if (parts.length == 2 && parts[1].length <= 2) {
        s = s.replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    } else if (hasDot) {
      final parts = s.split('.');
      if (!(parts.length == 2 && parts[1].length <= 2)) {
        // likely thousand separators
        final last = parts.last;
        if (last.length == 3) s = s.replaceAll('.', '');
      }
    }
    return double.tryParse(s);
  }
}
