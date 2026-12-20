import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import '../models/offer.dart';
import '../models/price_point.dart';
import '../models/product.dart';
import '../models/search_result.dart';
import 'adapters/configurable_source_adapter.dart';
import 'adapters/source_adapter.dart';
import 'notification_service.dart';
import 'settings_service.dart';

class TrackingResultSummary {
  final int checkedOffers;
  final int priceChanges;
  final int notificationsSent;
  final List<String> notes;
  const TrackingResultSummary({required this.checkedOffers, required this.priceChanges, required this.notificationsSent, required this.notes});
}

class TrackingService {
  final AppDatabase db;
  final SharedPreferences prefs;
  final NotificationService notifications;
  late final List<SourceAdapter> adapters;

  TrackingService({required this.db, required this.prefs, required this.notifications}) {
    adapters = [
      ConfigurableSourceAdapter(id: 'trendyol', label: 'Trendyol'),
      ConfigurableSourceAdapter(id: 'hepsiburada', label: 'Hepsiburada'),
      ConfigurableSourceAdapter(id: 'n11', label: 'n11'),
      ConfigurableSourceAdapter(id: 'amazon', label: 'Amazon'),
      ConfigurableSourceAdapter(id: 'pazarama', label: 'Pazarama'),
    ];
  }

  SettingsService get settings => SettingsService(prefs);

  Future<List<SearchResult>> searchAll(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final enabled = adapters.where((a) => settings.isSourceEnabled(a.id)).toList();
    final futures = enabled.map((a) async {
      try {
        return await a.search(q, settings);
      } catch (_) {
        return <SearchResult>[];
      }
    });
    final lists = await Future.wait(futures);
    final all = lists.expand((e) => e).toList();
    final seen = <String>{};
    final deduped = <SearchResult>[];
    for (final r in all) {
      final key = '${r.source}|${r.url}';
      if (seen.add(key)) deduped.add(r);
    }
    deduped.sort((a, b) {
      final ap = a.price ?? double.infinity;
      final bp = b.price ?? double.infinity;
      final c = ap.compareTo(bp);
      if (c != 0) return c;
      return a.source.compareTo(b.source);
    });
    return deduped;
  }

  Future<Product> addProduct(String name, {double? targetPrice}) async {
    final product = Product(name: name.trim(), targetPrice: targetPrice, active: true, createdAt: DateTime.now());
    final id = await db.insertProduct(product);
    return product.copyWith(id: id);
  }

  Future<void> addOffersFromResults(int productId, List<SearchResult> results) async {
    for (final r in results) {
      final offer = Offer(
        productId: productId,
        source: r.source,
        title: r.title,
        url: r.url,
        seller: r.seller,
        active: true,
        lastPrice: r.price,
        currency: r.currency,
        lastCheckedAt: r.price != null ? DateTime.now() : null,
      );
      final id = await db.insertOffer(offer);
      if (r.price != null) {
        await db.insertPricePoint(PricePoint(offerId: id, price: r.price!, currency: r.currency, checkedAt: DateTime.now()));
      }
    }
  }

  Future<void> addManualOffer({required int productId, required String source, required String title, required String url, double? price, String currency = 'TRY'}) async {
    final offer = Offer(
      productId: productId,
      source: source,
      title: title,
      url: url,
      seller: null,
      active: true,
      lastPrice: price,
      currency: currency,
      lastCheckedAt: price != null ? DateTime.now() : null,
    );
    final id = await db.insertOffer(offer);
    if (price != null) {
      await db.insertPricePoint(PricePoint(offerId: id, price: price, currency: currency, checkedAt: DateTime.now()));
    }
  }

  String detectSource(String url) {
    final u = Uri.tryParse(url);
    final host = (u?.host ?? '').toLowerCase();
    if (host.contains('trendyol')) return 'trendyol';
    if (host.contains('hepsiburada')) return 'hepsiburada';
    if (host.contains('n11')) return 'n11';
    if (host.contains('amazon')) return 'amazon';
    if (host.contains('pazarama')) return 'pazarama';
    return 'diger';
  }

  Future<({double? price, String? title})> fetchFromLink(String url) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null) return (price: null, title: null);
      final resp = await http.get(uri, headers: const {
        'User-Agent': 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
        'Accept-Language': 'tr-TR,tr;q=0.9,en-US;q=0.7,en;q=0.6',
      }).timeout(const Duration(seconds: 15));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return (price: null, title: null);
      final doc = html_parser.parse(resp.body);
      String? title = doc.querySelector('meta[property="og:title"]')?.attributes['content'];
      title ??= doc.querySelector('meta[name="twitter:title"]')?.attributes['content'];
      title ??= doc.querySelector('h1')?.text;
      title ??= doc.querySelector('title')?.text;
      final price = _extractPriceFromHtml(doc);
      return (price: price, title: (title ?? '').trim().isEmpty ? null : title?.trim());
    } catch (_) {
      return (price: null, title: null);
    }
  }

  Future<Product> addProductFromLink({
    required String name,
    required String url,
    double? targetPrice,
    double? initialPrice,
    String? source,
  }) async {
    final product = await addProduct(name, targetPrice: targetPrice);
    if (product.id == null) return product;
    await addManualOffer(
      productId: product.id!,
      source: source ?? detectSource(url),
      title: name,
      url: url,
      price: initialPrice,
    );
    return product;
  }

  Future<TrackingResultSummary> checkAllActiveProducts() async {
    final products = await db.getProducts(activeOnly: true);
    var checked = 0;
    var changes = 0;
    var sent = 0;
    final notes = <String>[];
    for (final p in products) {
      final r = await checkProduct(p);
      checked += r.checkedOffers;
      changes += r.priceChanges;
      sent += r.notificationsSent;
      notes.addAll(r.notes);
    }
    return TrackingResultSummary(checkedOffers: checked, priceChanges: changes, notificationsSent: sent, notes: notes);
  }

  Future<TrackingResultSummary> checkProduct(Product product) async {
    if (product.id == null) return const TrackingResultSummary(checkedOffers: 0, priceChanges: 0, notificationsSent: 0, notes: []);
    final offers = await db.getOffersForProduct(product.id!, activeOnly: true);
    if (offers.isEmpty) return const TrackingResultSummary(checkedOffers: 0, priceChanges: 0, notificationsSent: 0, notes: []);
    final previousBest = _bestOffer(offers);

    var checked = 0;
    var changes = 0;
    var sent = 0;
    final notes = <String>[];

    for (final offer in offers) {
      final refreshed = await _refreshOffer(offer, product.name);
      if (refreshed == null) continue;
      checked++;
      final oldPrice = offer.lastPrice;
      final newPrice = refreshed.price;
      if (newPrice == null) continue;
      final changed = oldPrice == null || (oldPrice - newPrice).abs() >= 0.01;
      if (changed) {
        changes++;
        await db.insertPricePoint(PricePoint(offerId: offer.id!, price: newPrice, currency: refreshed.currency, checkedAt: DateTime.now()));
      }
      final updated = offer.copyWith(
        lastPrice: newPrice,
        currency: refreshed.currency,
        lastCheckedAt: DateTime.now(),
        title: refreshed.title.isNotEmpty ? refreshed.title : offer.title,
        url: refreshed.url.isNotEmpty ? refreshed.url : offer.url,
        seller: refreshed.seller ?? offer.seller,
      );
      await db.updateOffer(updated);

      if (settings.notificationsEnabled && settings.notifyOnTarget && product.targetPrice != null && newPrice <= product.targetPrice!) {
        final ok = await _canSendAlert(product.id!, 'target', offerId: offer.id!, cooldownHours: 12);
        if (ok) {
          await notifications.showPriceAlert(
            id: _nid(product.id!, offer.id!, 1),
            title: 'Hedef fiyata düştü',
            body: '${product.name} • ${_sourceLabel(offer.source)}: ${_fmt(newPrice)} (hedef ${_fmt(product.targetPrice!)})',
          );
          await db.insertAlert(productId: product.id!, offerId: offer.id!, reason: 'target');
          sent++;
        }
      }

      if (settings.notificationsEnabled && settings.notifyOnDrop && oldPrice != null && newPrice < oldPrice) {
        final dropPct = ((oldPrice - newPrice) / oldPrice) * 100;
        if (dropPct >= 3 || (oldPrice - newPrice) >= 1) {
          final ok = await _canSendAlert(product.id!, 'drop', offerId: offer.id!, cooldownHours: 6);
          if (ok) {
            await notifications.showPriceAlert(
              id: _nid(product.id!, offer.id!, 2),
              title: 'Fiyat düştü',
              body: '${product.name} • ${_sourceLabel(offer.source)}: ${_fmt(oldPrice)} → ${_fmt(newPrice)}',
            );
            await db.insertAlert(productId: product.id!, offerId: offer.id!, reason: 'drop');
            sent++;
          }
        }
      }
    }

    final refreshedOffers = await db.getOffersForProduct(product.id!, activeOnly: true);
    final best = _bestOffer(refreshedOffers);
    final low7 = await db.minPriceForProduct(product.id!, days: 7);
    final low30 = await db.minPriceForProduct(product.id!, days: 30);

    if (best != null && best.lastPrice != null) {
      if (settings.notificationsEnabled && settings.notifyOnNewLow) {
        final p = best.lastPrice!;
        if (low30 != null && p <= low30 + 0.01) {
          final ok = await _canSendAlert(product.id!, 'low30', offerId: best.id, cooldownHours: 12);
          if (ok) {
            await notifications.showPriceAlert(
              id: _nid(product.id!, best.id!, 3),
              title: '30 günün en düşük fiyatı',
              body: '${product.name} • ${_sourceLabel(best.source)}: ${_fmt(p)} (7g: ${_fmt(low7)} / 30g: ${_fmt(low30)})',
            );
            await db.insertAlert(productId: product.id!, offerId: best.id!, reason: 'low30');
            sent++;
          }
        } else if (low7 != null && p <= low7 + 0.01) {
          final ok = await _canSendAlert(product.id!, 'low7', offerId: best.id, cooldownHours: 12);
          if (ok) {
            await notifications.showPriceAlert(
              id: _nid(product.id!, best.id!, 4),
              title: '7 günün en düşük fiyatı',
              body: '${product.name} • ${_sourceLabel(best.source)}: ${_fmt(p)} (7g: ${_fmt(low7)} / 30g: ${_fmt(low30)})',
            );
            await db.insertAlert(productId: product.id!, offerId: best.id!, reason: 'low7');
            sent++;
          }
        }
      }

      if (settings.notificationsEnabled && settings.notifyOnBestSourceChange && previousBest?.id != best.id) {
        final ok = await _canSendAlert(product.id!, 'best_source', cooldownHours: 6);
        if (ok) {
          await notifications.showPriceAlert(
            id: _nid(product.id!, best.id!, 5),
            title: 'En uygun kaynak değişti',
            body: '${product.name} • En uygun: ${_sourceLabel(best.source)} ${_fmt(best.lastPrice)}',
          );
          await db.insertAlert(productId: product.id!, offerId: best.id!, reason: 'best_source');
          sent++;
        }
      }
    }

    return TrackingResultSummary(checkedOffers: checked, priceChanges: changes, notificationsSent: sent, notes: notes);
  }

  Future<SearchResult?> _refreshOffer(Offer offer, String productName) async {
    final adapter = adapters.firstWhereOrNull((a) => a.id == offer.source);
    SearchResult? match;
    if (adapter != null && settings.isSourceEnabled(adapter.id)) {
      try {
        final results = await adapter.search(productName, settings);
        if (results.isNotEmpty) {
          match = results.firstWhereOrNull((r) => _normUrl(r.url) == _normUrl(offer.url));
          match ??= results.firstWhereOrNull((r) => _similar(r.title, offer.title));
          match ??= results.first;
        }
      } catch (_) {}
    }

    // Fallback: fetch product page directly (works for manual links / when search is blocked)
    if (offer.url.isNotEmpty) {
      final fromLink = await fetchFromLink(offer.url);
      final direct = fromLink.price;
      if (direct != null) {
        return SearchResult(
          source: offer.source,
          title: (fromLink.title != null && fromLink.title!.isNotEmpty) ? fromLink.title! : offer.title,
          price: direct,
          currency: offer.currency,
          url: offer.url,
          seller: offer.seller,
        );
      }
      // If link worked partially (title only), keep it; otherwise keep any search match.
      if (fromLink.title != null && fromLink.title!.isNotEmpty) {
        return SearchResult(source: offer.source, title: fromLink.title!, price: match?.price ?? offer.lastPrice, currency: offer.currency, url: offer.url, seller: offer.seller);
      }
    }

    return match ?? SearchResult(source: offer.source, title: offer.title, price: offer.lastPrice, currency: offer.currency, url: offer.url, seller: offer.seller);
  }

  double? _extractPriceFromHtml(dynamic doc) {
    for (final sel in [
      'meta[property="product:price:amount"]',
      'meta[property="og:price:amount"]',
      'meta[itemprop="price"]',
      'meta[name="price"]',
    ]) {
      final el = doc.querySelector(sel);
      final p = _toDouble(el?.attributes['content']);
      if (p != null && p > 0) return p;
    }
    for (final s in doc.querySelectorAll('script[type="application/ld+json"]')) {
      try {
        final p = _priceFromJsonLd(json.decode(s.text));
        if (p != null && p > 0) return p;
      } catch (_) {}
    }
    for (final sel in ['.prc-dsc', '.product-price', '[class*=price]', '[class*=price] span']) {
      final p = _toDouble(doc.querySelector(sel)?.text);
      if (p != null && p > 0 && p < 10000000) return p;
    }
    return null;
  }

  Future<double?> _fetchPriceFromProductPage(String url) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null) return null;
      final resp = await http.get(uri, headers: const {
        'User-Agent': 'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
        'Accept-Language': 'tr-TR,tr;q=0.9,en-US;q=0.7,en;q=0.6',
      }).timeout(const Duration(seconds: 15));
      if (resp.statusCode < 200 || resp.statusCode >= 300) return null;
      final body = resp.body;
      final doc = html_parser.parse(body);

      // meta tags
      for (final sel in [
        'meta[property="product:price:amount"]',
        'meta[property="og:price:amount"]',
        'meta[itemprop="price"]',
        'meta[name="price"]',
      ]) {
        final el = doc.querySelector(sel);
        final v = el?.attributes['content'];
        final p = _toDouble(v);
        if (p != null && p > 0) return p;
      }

      // JSON-LD
      for (final s in doc.querySelectorAll('script[type="application/ld+json"]')) {
        try {
          final decoded = json.decode(s.text);
          final p = _priceFromJsonLd(decoded);
          if (p != null && p > 0) return p;
        } catch (_) {}
      }

      // common selectors
      for (final sel in ['.prc-dsc', '.product-price', '[class*=price]']) {
        final t = doc.querySelector(sel)?.text;
        final p = _toDouble(t);
        if (p != null && p > 0 && p < 10000000) return p;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  double? _priceFromJsonLd(dynamic node) {
    if (node is List) {
      for (final e in node) {
        final p = _priceFromJsonLd(e);
        if (p != null) return p;
      }
    } else if (node is Map) {
      final m = node.map((k, v) => MapEntry(k.toString(), v));
      // offers.price / offers.lowPrice
      final offers = m['offers'];
      if (offers != null) {
        final p = _priceFromJsonLd(offers);
        if (p != null) return p;
      }
      for (final k in ['price', 'lowPrice', 'highPrice', 'salePrice']) {
        if (m.containsKey(k)) {
          final p = _toDouble(m[k]);
          if (p != null) return p;
        }
      }
      for (final v in m.values) {
        if (v is Map || v is List) {
          final p = _priceFromJsonLd(v);
          if (p != null) return p;
        }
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

  bool _similar(String a, String b) {
    final aa = a.toLowerCase();
    final bb = b.toLowerCase();
    final ta = aa.split(RegExp(r'\s+')).where((e) => e.length > 2).toSet();
    final tb = bb.split(RegExp(r'\s+')).where((e) => e.length > 2).toSet();
    if (ta.isEmpty || tb.isEmpty) return false;
    final inter = ta.intersection(tb).length;
    final union = ta.union(tb).length;
    return union > 0 && (inter / union) >= 0.35;
  }

  String _normUrl(String url) => url.trim().replaceAll(RegExp(r'#.*$'), '').replaceAll(RegExp(r'/$'), '');

  Offer? _bestOffer(List<Offer> offers) {
    final priced = offers.where((o) => o.active && o.lastPrice != null).toList();
    priced.sort((a, b) => a.lastPrice!.compareTo(b.lastPrice!));
    return priced.isEmpty ? null : priced.first;
  }

  Future<bool> _canSendAlert(int productId, String reason, {int? offerId, required int cooldownHours}) async {
    final last = await db.lastAlertTime(productId: productId, reason: reason, offerId: offerId);
    if (last == null) return true;
    return DateTime.now().difference(last) >= Duration(hours: cooldownHours);
  }

  int _nid(int productId, int offerId, int kind) => (productId * 100000) + (offerId * 10) + kind;

  String _sourceLabel(String id) => SettingsService.sourceLabels[id] ?? id;

  String _fmt(double? v) {
    if (v == null) return '-';
    final s = v.toStringAsFixed(2).replaceAll('.', ',');
    return '$s TL';
  }
}
