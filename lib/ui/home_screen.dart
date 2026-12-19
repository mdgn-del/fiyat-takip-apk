import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/database.dart';
import '../models/offer.dart';
import '../models/product.dart';
import '../services/notification_service.dart';
import '../services/tracking_service.dart';
import 'add_product_screen.dart';
import 'product_detail_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final AppDatabase db;
  final SharedPreferences prefs;
  final NotificationService notifications;
  final TrackingService tracking;
  const HomeScreen({super.key, required this.db, required this.prefs, required this.notifications, required this.tracking});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _loading = true;
  bool _checking = false;
  List<Product> _products = [];
  final Map<int, Offer?> _best = {};
  final Map<int, double?> _low7 = {};
  final Map<int, double?> _low30 = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final products = await widget.db.getProducts();
    _best.clear();
    _low7.clear();
    _low30.clear();
    for (final p in products) {
      if (p.id == null) continue;
      final offers = await widget.db.getOffersForProduct(p.id!, activeOnly: true);
      offers.sort((a, b) => (a.lastPrice ?? double.infinity).compareTo(b.lastPrice ?? double.infinity));
      _best[p.id!] = offers.isEmpty ? null : offers.first;
      _low7[p.id!] = await widget.db.minPriceForProduct(p.id!, days: 7);
      _low30[p.id!] = await widget.db.minPriceForProduct(p.id!, days: 30);
    }
    setState(() {
      _products = products;
      _loading = false;
    });
  }

  Future<void> _manualCheck() async {
    setState(() => _checking = true);
    final summary = await widget.tracking.checkAllActiveProducts();
    if (!mounted) return;
    setState(() => _checking = false);
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Kontrol tamamlandı: ${summary.checkedOffers} teklif, ${summary.notificationsSent} bildirim')));
  }

  String _fmt(double? v) {
    if (v == null) return '-';
    final f = NumberFormat.currency(locale: 'tr_TR', symbol: '₺', decimalDigits: 2);
    return f.format(v);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Fiyat Takip'),
        actions: [
          IconButton(
            tooltip: 'Şimdi kontrol et',
            onPressed: _checking ? null : _manualCheck,
            icon: _checking ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Ayarlar',
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(prefs: widget.prefs)));
              await _load();
            },
            icon: const Icon(Icons.settings),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final changed = await Navigator.of(context).push<bool>(
            MaterialPageRoute(builder: (_) => AddProductScreen(db: widget.db, tracking: widget.tracking)),
          );
          if (changed == true) await _load();
        },
        icon: const Icon(Icons.add),
        label: const Text('Ürün ekle'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _products.isEmpty
              ? _emptyState(context)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
                    itemCount: _products.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final p = _products[i];
                      final best = _best[p.id];
                      final low7 = _low7[p.id];
                      final low30 = _low30[p.id];
                      return Card(
                        child: ListTile(
                          title: Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(best == null
                                    ? 'Henüz fiyat yok (kaynak/endpoint ayarlarını kontrol edin)'
                                    : 'En uygun: ${_sourceLabel(best.source)} • ${_fmt(best.lastPrice)}'),
                                const SizedBox(height: 2),
                                Text('7g en düşük: ${_fmt(low7)}   •   30g en düşük: ${_fmt(low30)}', style: Theme.of(context).textTheme.bodySmall),
                                if (p.targetPrice != null)
                                  Text('Hedef: ${_fmt(p.targetPrice)}', style: Theme.of(context).textTheme.bodySmall),
                                if (!p.active)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text('Takip duraklatıldı', style: TextStyle(color: Theme.of(context).colorScheme.error)),
                                  ),
                              ],
                            ),
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () async {
                            final changed = await Navigator.of(context).push<bool>(
                              MaterialPageRoute(builder: (_) => ProductDetailScreen(productId: p.id!, db: widget.db, tracking: widget.tracking)),
                            );
                            if (changed == true) await _load();
                          },
                        ),
                      );
                    },
                  ),
                ),
    );
  }

  Widget _emptyState(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.shopping_bag_outlined, size: 64, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            const Text('Henüz takip edilen ürün yok', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            const Text(
              'Ürün adını ekleyin. Uygulama desteklenen kaynaklarda arar, fiyat geçmişini tutar ve indirim olunca bildirim gönderir.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  String _sourceLabel(String id) {
    const labels = {
      'trendyol': 'Trendyol',
      'hepsiburada': 'Hepsiburada',
      'n11': 'n11',
      'amazon': 'Amazon',
      'pazarama': 'Pazarama',
    };
    return labels[id] ?? id;
  }
}
