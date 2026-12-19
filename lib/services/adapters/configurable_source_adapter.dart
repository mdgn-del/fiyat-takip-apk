import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import '../../models/search_result.dart';
import '../settings_service.dart';
import 'source_adapter.dart';

/// Source adapter with two modes:
/// 1) If a custom endpoint is configured: GET endpoint?q=...
/// 2) Otherwise: best-effort direct public search-page fetch (fragile; sites may block/change).
class ConfigurableSourceAdapter implements SourceAdapter {
  @override
  final String id;
  @override
  final String label;

  ConfigurableSourceAdapter({required this.id, required this.label});

  static const _headers = {
    'User-Agent': 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
    'Accept': 'text/html,application/json;q=0.9,*/*;q=0.8',
    'Accept-Language': 'tr-TR,tr;q=0.9,en-US;q=0.7,en;q=0.6',
    'Cache-Control': 'no-cache',
  };

  @override
  Future<List<SearchResult>> search(String query, SettingsService settings) async {
    final endpoint = settings.sourceEndpoint(id);
    if (endpoint.isNotEmpty) {
      return _searchEndpoint(endpoint, query, settings);
    }
    return _searchDirect(query);
  }

  Future<List<SearchResult>> _searchEndpoint(String endpoint, String query, SettingsService settings) async {
    final uri = _buildUri(endpoint, query);
    final headers = <String, String>{'Accept': 'application/json', ..._headers};
    final apiKey = settings.sourceApiKey(id);
    if (apiKey.isNotEmpty) {
      headers['Authorization'] = 'Bearer $apiKey';
      headers['X-Api-Key'] = apiKey;
    }
    final resp = await http.get(uri, headers: headers).timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) return const [];
    final decoded = json.decode(resp.body);
    final items = _extractItems(decoded);
    final results = <SearchResult>[];
    for (final item in items) {
      if (item is! Map) continue;
      final map = item.map((k, v) => MapEntry(k.toString(), v));
      final title = _pickString(map, ['title', 'name', 'productName', 'product_title']);
      final url = _pickString(map, ['url', 'link', 'productUrl', 'product_url']);
      final price = _pickPrice(map, ['price', 'currentPrice', 'salePrice', 'price_try', 'amount', 'sellingPrice', 'discountedPrice']);
      final currency = _pickString(map, ['currency', 'currencyCode']) ?? 'TRY';
      final seller = _pickString(map, ['seller', 'store', 'merchant', 'shop']);
      if (title == null || url == null) continue;
      results.add(SearchResult(source: id, title: title, price: price, currency: currency, url: _absUrl(url), seller: seller));
    }
    return results;
  }

  Future<List<SearchResult>> _searchDirect(String query) async {
    final url = _searchUrl(query);
    if (url == null) return const [];
    try {
      final resp = await http.get(Uri.parse(url), headers: _headers).timeout(const Duration(seconds: 15));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return const [];
      final body = resp.body;
      final results = switch (id) {
        'trendyol' => _parseTrendyol(body),
        'hepsiburada' => _parseHepsiburada(body),
        'n11' => _parseN11(body),
        'amazon' => _parseAmazon(body),
        'pazarama' => _parsePazarama(body),
        _ => <SearchResult>[],
      };
      // keep reasonable count
      return results.take(12).toList();
    } catch (_) {
      return const [];
    }
  }

  String? _searchUrl(String query) {
    final q = Uri.encodeComponent(query.trim());
    return switch (id) {
      'trendyol' => 'https://www.trendyol.com/sr?q=$q',
      'hepsiburada' => 'https://www.hepsiburada.com/ara?q=$q',
      'n11' => 'https://www.n11.com/arama?q=$q',
      'amazon' => 'https://www.amazon.com.tr/s?k=$q',
      'pazarama' => 'https://www.pazarama.com/arama?q=$q',
      _ => null,
    };
  }

  List<SearchResult> _parseTrendyol(String body) {
    final out = <SearchResult>[];
    // Try embedded state JSON: "products":[{..."name":...,"price":...,"url":...}]
    final stateMatch = RegExp(r'__SEARCH_APP_INITIAL_STATE__\s*=\s*(\{.*?\});?\s*</script>', dotAll: true).firstMatch(body);
    if (stateMatch != null) {
      try {
        final decoded = json.decode(stateMatch.group(1)!);
        final products = _deepFindList(decoded, ['products']);
        for (final p in products) {
          if (p is! Map) continue;
          final m = p.map((k, v) => MapEntry(k.toString(), v));
          final title = _pickString(m, ['name', 'title', 'productName']);
          String? url = _pickString(m, ['url', 'productUrl']);
          final price = _pickPrice(m, ['price', 'sellingPrice', 'discountedPrice', 'originalPrice'])
              ?? _pickNestedPrice(m, ['price']);
          if (title == null || url == null) continue;
          if (!url.startsWith('http')) url = 'https://www.trendyol.com${url.startsWith('/') ? '' : '/'}$url';
          out.add(SearchResult(source: id, title: title, price: price, currency: 'TRY', url: url, seller: _pickString(m, ['brandName', 'merchantName'])));
        }
        if (out.isNotEmpty) return out;
      } catch (_) {}
    }
    // Fallback: HTML cards
    final doc = html_parser.parse(body);
    for (final a in doc.querySelectorAll('a[href*="-p-"]')) {
      final href = a.attributes['href'];
      if (href == null || !href.contains('-p-')) continue;
      final title = a.querySelector('.prdct-desc-cntnr-name, .prdct-desc-cntnr-ttl, [class*=product-name]')?.text.trim() ?? a.text.trim();
      if (title.isEmpty || title.length < 5) continue;
      final priceText = a.querySelector('[class*=prc-box-dscntd], [class*=price], .prc-box-sllng')?.text;
      final price = _toDouble(priceText);
      final full = href.startsWith('http') ? href : 'https://www.trendyol.com${href.startsWith('/') ? '' : '/'}$href';
      out.add(SearchResult(source: id, title: _clean(title), price: price, currency: 'TRY', url: full, seller: null));
    }
    return _dedupe(out);
  }

  List<SearchResult> _parseHepsiburada(String body) {
    final out = <SearchResult>[];
    // Try JSON-LD / embedded state
    final scripts = RegExp(r'<script[^>]*type="application/ld\+json"[^>]*>(.*?)</script>', dotAll: true).allMatches(body);
    for (final m in scripts) {
      try {
        final decoded = json.decode(m.group(1)!);
        final items = _deepFindList(decoded, ['itemListElement']);
        for (final it in items) {
          if (it is! Map) continue;
          final mm = it.map((k, v) => MapEntry(k.toString(), v));
          final item = (mm['item'] is Map) ? (mm['item'] as Map).map((k, v) => MapEntry(k.toString(), v)) : mm;
          final title = _pickString(item, ['name', 'title']);
          final url = _pickString(item, ['url']);
          final price = _pickNestedPrice(item, ['offers']) ?? _pickPrice(item, ['price']);
          if (title != null && url != null) {
            out.add(SearchResult(source: id, title: title, price: price, currency: 'TRY', url: _absUrl(url), seller: null));
          }
        }
      } catch (_) {}
    }
    if (out.isNotEmpty) return _dedupe(out);

    final doc = html_parser.parse(body);
    for (final card in doc.querySelectorAll('li[class*=productListContent], article, a[href*="-p-"]')) {
      final a = card.querySelector('a[href]') ?? (card.localName == 'a' ? card : null);
      if (a == null) continue;
      final href = a.attributes['href'];
      if (href == null) continue;
      final title = (card.querySelector('h3, [data-test-id=product-card-name], [class*=title]')?.text ?? a.text).trim();
      if (title.isEmpty || title.length < 5) continue;
      final price = _toDouble(card.querySelector('[data-test-id*=price], [class*=price]')?.text);
      final full = href.startsWith('http') ? href : 'https://www.hepsiburada.com${href.startsWith('/') ? '' : '/'}$href';
      out.add(SearchResult(source: id, title: _clean(title), price: price, currency: 'TRY', url: full, seller: null));
    }
    return _dedupe(out);
  }

  List<SearchResult> _parseN11(String body) {
    final out = <SearchResult>[];
    final doc = html_parser.parse(body);
    for (final card in doc.querySelectorAll('li.column, .catalogView .columnContent, ul.list-ul > li')) {
      final a = card.querySelector('a[href*="n11.com/urun"], a.plink, a[href]');
      final href = a?.attributes['href'];
      if (href == null || !href.contains('n11.com')) continue;
      final title = (card.querySelector('h3, .productName, .proName, [class*=title]')?.text ?? a?.text ?? '').trim();
      if (title.isEmpty || title.length < 5) continue;
      final priceText = card.querySelector('ins, .newPrice, [class*=newPrice], [class*=price]')?.text;
      out.add(SearchResult(source: id, title: _clean(title), price: _toDouble(priceText), currency: 'TRY', url: href.startsWith('http') ? href : 'https://www.n11.com$href', seller: card.querySelector('.sallerName, [class*=seller]')?.text.trim()));
    }
    return _dedupe(out);
  }

  List<SearchResult> _parseAmazon(String body) {
    final out = <SearchResult>[];
    final doc = html_parser.parse(body);
    for (final card in doc.querySelectorAll('[data-component-type="s-search-result"], div.s-result-item[data-asin]')) {
      final asin = card.attributes['data-asin'];
      final a = card.querySelector('h2 a[href], a.a-link-normal.s-no-outline[href]');
      final href = a?.attributes['href'];
      final title = (card.querySelector('h2 span, h2')?.text ?? '').trim();
      if (title.isEmpty || href == null) continue;
      final whole = card.querySelector('.a-price-whole')?.text;
      final frac = card.querySelector('.a-price-fraction')?.text;
      double? price;
      if (whole != null) {
        price = _toDouble('${whole.replaceAll('.', '').replaceAll(',', '').trim()},${(frac ?? '00').trim()}');
      } else {
        price = _toDouble(card.querySelector('.a-price .a-offscreen')?.text);
      }
      final full = href.startsWith('http') ? href : 'https://www.amazon.com.tr${href.startsWith('/') ? '' : '/'}$href';
      out.add(SearchResult(source: id, title: _clean(title), price: price, currency: 'TRY', url: full, seller: null));
      if (asin == null && out.isEmpty) {}
    }
    return _dedupe(out);
  }

  List<SearchResult> _parsePazarama(String body) {
    final out = <SearchResult>[];
    // Try embedded __NEXT_DATA__ / JSON
    final next = RegExp(r'<script[^>]*id="__NEXT_DATA__"[^>]*>(.*?)</script>', dotAll: true).firstMatch(body);
    if (next != null) {
      try {
        final decoded = json.decode(next.group(1)!);
        final products = _deepFindList(decoded, ['products', 'items', 'productList']);
        for (final p in products) {
          if (p is! Map) continue;
          final m = p.map((k, v) => MapEntry(k.toString(), v));
          final title = _pickString(m, ['name', 'title', 'displayName', 'productName']);
          String? url = _pickString(m, ['url', 'seoUrl', 'productUrl', 'slug']);
          final price = _pickPrice(m, ['price', 'salePrice', 'discountedPrice', 'listPrice', 'currentPrice'])
              ?? _pickNestedPrice(m, ['price']);
          if (title == null) continue;
          if (url == null) continue;
          if (!url.startsWith('http')) url = 'https://www.pazarama.com${url.startsWith('/') ? '' : '/'}$url';
          out.add(SearchResult(source: id, title: title, price: price, currency: 'TRY', url: url, seller: _pickString(m, ['sellerName', 'merchantName'])));
        }
        if (out.isNotEmpty) return out;
      } catch (_) {}
    }
    final doc = html_parser.parse(body);
    for (final card in doc.querySelectorAll('a[href*="/urun/"], [class*=product-card], [class*=ProductCard]')) {
      final a = card.localName == 'a' ? card : card.querySelector('a[href]');
      final href = a?.attributes['href'];
      if (href == null) continue;
      final title = (card.querySelector('[class*=name], [class*=title], h3, h2')?.text ?? a?.text ?? '').trim();
      if (title.length < 5) continue;
      final price = _toDouble(card.querySelector('[class*=price], [class*=Price]')?.text);
      final full = href.startsWith('http') ? href : 'https://www.pazarama.com${href.startsWith('/') ? '' : '/'}$href';
      out.add(SearchResult(source: id, title: _clean(title), price: price, currency: 'TRY', url: full, seller: null));
    }
    return _dedupe(out);
  }

  List<dynamic> _deepFindList(dynamic node, List<String> keys) {
    final found = <dynamic>[];
    void walk(dynamic n) {
      if (n is Map) {
        for (final entry in n.entries) {
          final k = entry.key.toString();
          final v = entry.value;
          if (keys.contains(k) && v is List && v.isNotEmpty) {
            found.addAll(v);
          }
          walk(v);
        }
      } else if (n is List) {
        for (final e in n) {
          walk(e);
        }
      }
    }
    walk(node);
    return found;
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

  double? _pickNestedPrice(Map<String, dynamic> map, List<String> keys) {
    for (final k in keys) {
      final v = map[k];
      if (v is Map) {
        final m = v.map((kk, vv) => MapEntry(kk.toString(), vv));
        final p = _pickPrice(m, ['value', 'sellingPrice', 'discountedPrice', 'salePrice', 'price', 'amount', 'current']);
        if (p != null) return p;
      } else if (v is List && v.isNotEmpty && v.first is Map) {
        final m = (v.first as Map).map((kk, vv) => MapEntry(kk.toString(), vv));
        final p = _pickPrice(m, ['price', 'value', 'amount']);
        if (p != null) return p;
      }
    }
    return null;
  }

  double? _toDouble(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    var s = v.toString().trim();
    if (s.isEmpty) return null;
    s = s.replaceAll(RegExp(r'[^0-9,\.\s]'), '').replaceAll(' ', '');
    if (s.isEmpty) return null;
    final hasComma = s.contains(',');
    final hasDot = s.contains('.');
    if (hasComma && hasDot) {
      if (s.lastIndexOf(',') > s.lastIndexOf('.')) {
        s = s.replaceAll('.', '').replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    } else if (hasComma) {
      final parts = s.split(',');
      if (parts.length == 2 && parts[1].length <= 2) {
        s = s.replaceAll(',', '.');
      } else {
        s = s.replaceAll(',', '');
      }
    } else if (hasDot) {
      final parts = s.split('.');
      if (!(parts.length == 2 && parts[1].length <= 2)) {
        final last = parts.last;
        if (last.length == 3) s = s.replaceAll('.', '');
      }
    }
    return double.tryParse(s);
  }

  String _absUrl(String url) {
    if (url.startsWith('http')) return url;
    final base = switch (id) {
      'trendyol' => 'https://www.trendyol.com',
      'hepsiburada' => 'https://www.hepsiburada.com',
      'n11' => 'https://www.n11.com',
      'amazon' => 'https://www.amazon.com.tr',
      'pazarama' => 'https://www.pazarama.com',
      _ => '',
    };
    if (base.isEmpty) return url;
    return '$base${url.startsWith('/') ? '' : '/'}$url';
  }

  String _clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

  List<SearchResult> _dedupe(List<SearchResult> items) {
    final seen = <String>{};
    final out = <SearchResult>[];
    for (final r in items) {
      final key = _clean(r.url);
      if (key.isEmpty) continue;
      if (seen.add(key)) out.add(r);
    }
    return out;
  }
}
