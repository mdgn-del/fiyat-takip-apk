import 'package:collection/collection.dart';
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
    if (adapter == null) {
      return SearchResult(source: offer.source, title: offer.title, price: offer.lastPrice, currency: offer.currency, url: offer.url, seller: offer.seller);
    }
    if (!settings.isSourceEnabled(adapter.id)) {
      return SearchResult(source: offer.source, title: offer.title, price: offer.lastPrice, currency: offer.currency, url: offer.url, seller: offer.seller);
    }
    try {
      final results = await adapter.search(productName, settings);
      if (results.isEmpty) {
        return SearchResult(source: offer.source, title: offer.title, price: offer.lastPrice, currency: offer.currency, url: offer.url, seller: offer.seller);
      }
      SearchResult? match = results.firstWhereOrNull((r) => _normUrl(r.url) == _normUrl(offer.url));
      match ??= results.firstWhereOrNull((r) => _similar(r.title, offer.title));
      match ??= results.first;
      return match;
    } catch (_) {
      return SearchResult(source: offer.source, title: offer.title, price: offer.lastPrice, currency: offer.currency, url: offer.url, seller: offer.seller);
    }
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
