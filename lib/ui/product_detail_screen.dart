import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/database.dart';
import '../models/offer.dart';
import '../models/product.dart';
import '../services/tracking_service.dart';

class ProductDetailScreen extends StatefulWidget {
  final int productId;
  final AppDatabase db;
  final TrackingService tracking;
  const ProductDetailScreen({super.key, required this.productId, required this.db, required this.tracking});

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  Product? _product;
  List<Offer> _offers = [];
  List<Map<String, Object?>> _history = [];
  double? _low7;
  double? _low30;
  bool _loading = true;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final product = await widget.db.getProduct(widget.productId);
    final offers = await widget.db.getOffersForProduct(widget.productId);
    final history = await widget.db.getRecentHistoryForProduct(widget.productId, limit: 40);
    final low7 = await widget.db.minPriceForProduct(widget.productId, days: 7);
    final low30 = await widget.db.minPriceForProduct(widget.productId, days: 30);
    offers.sort((a, b) => (a.lastPrice ?? double.infinity).compareTo(b.lastPrice ?? double.infinity));
    setState(() {
      _product = product;
      _offers = offers;
      _history = history;
      _low7 = low7;
      _low30 = low30;
      _loading = false;
    });
  }

  String _fmt(double? v) {
    if (v == null) return '-';
    return NumberFormat.currency(locale: 'tr_TR', symbol: '₺', decimalDigits: 2).format(v);
  }

  String _sourceLabel(String id) {
    const labels = {'trendyol': 'Trendyol', 'hepsiburada': 'Hepsiburada', 'n11': 'n11', 'amazon': 'Amazon', 'pazarama': 'Pazarama'};
    return labels[id] ?? id;
  }

  Future<void> _checkNow() async {
    final p = _product;
    if (p == null) return;
    setState(() => _checking = true);
    await widget.tracking.checkProduct(p);
    if (!mounted) return;
    setState(() => _checking = false);
    await _load();
  }

  Future<void> _toggleActive() async {
    final p = _product;
    if (p == null || p.id == null) return;
    await widget.db.setProductActive(p.id!, !p.active);
    await _load();
  }

  Future<void> _delete() async {
    final p = _product;
    if (p == null || p.id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Takibi kaldır'),
        content: const Text('Bu ürün ve fiyat geçmişi silinsin mi?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sil')),
        ],
      ),
    );
    if (ok != true) return;
    await widget.db.deleteProduct(p.id!);
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  Future<void> _addManualOffer() async {
    final source = ValueNotifier<String>('trendyol');
    final titleCtrl = TextEditingController(text: _product?.name ?? '');
    final urlCtrl = TextEditingController();
    final priceCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Manuel teklif/link ekle'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ValueListenableBuilder<String>(
                valueListenable: source,
                builder: (_, v, __) => DropdownButtonFormField<String>(
                  value: v,
                  items: const [
                    DropdownMenuItem(value: 'trendyol', child: Text('Trendyol')),
                    DropdownMenuItem(value: 'hepsiburada', child: Text('Hepsiburada')),
                    DropdownMenuItem(value: 'n11', child: Text('n11')),
                    DropdownMenuItem(value: 'amazon', child: Text('Amazon')),
                    DropdownMenuItem(value: 'pazarama', child: Text('Pazarama')),
                  ],
                  onChanged: (nv) => source.value = nv ?? 'trendyol',
                  decoration: const InputDecoration(labelText: 'Kaynak'),
                ),
              ),
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Başlık')),
              TextField(controller: urlCtrl, decoration: const InputDecoration(labelText: 'Ürün linki')),
              TextField(controller: priceCtrl, decoration: const InputDecoration(labelText: 'Fiyat (opsiyonel)'), keyboardType: const TextInputType.numberWithOptions(decimal: true)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Ekle')),
        ],
      ),
    );
    if (ok != true) return;
    final url = urlCtrl.text.trim();
    if (url.isEmpty) return;
    final price = double.tryParse(priceCtrl.text.trim().replaceAll('.', '').replaceAll(',', '.'));
    await widget.tracking.addManualOffer(productId: widget.productId, source: source.value, title: titleCtrl.text.trim().isEmpty ? (_product?.name ?? 'Ürün') : titleCtrl.text.trim(), url: url, price: price);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = _product;
    return Scaffold(
      appBar: AppBar(
        title: Text(p?.name ?? 'Ürün'),
        actions: [
          IconButton(onPressed: _checking ? null : _checkNow, icon: _checking ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.refresh)),
          IconButton(onPressed: _addManualOffer, icon: const Icon(Icons.add_link)),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'toggle') await _toggleActive();
              if (v == 'delete') await _delete();
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'toggle', child: Text(p?.active == true ? 'Takibi duraklat' : 'Takibi sürdür')),
              const PopupMenuItem(value: 'delete', child: Text('Takibi kaldır')),
            ],
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : p == null
              ? const Center(child: Text('Ürün bulunamadı'))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.name, style: Theme.of(context).textTheme.titleMedium),
                              const SizedBox(height: 8),
                              Wrap(spacing: 12, runSpacing: 8, children: [
                                _stat('7 gün en düşük', _fmt(_low7)),
                                _stat('30 gün en düşük', _fmt(_low30)),
                                _stat('Hedef', _fmt(p.targetPrice)),
                                _stat('Durum', p.active ? 'Aktif' : 'Duraklatıldı'),
                              ]),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text('Kaynaklar / teklifler', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      if (_offers.isEmpty)
                        const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('Henüz teklif yok. Üstten link ekleyebilir veya Ayarlar’dan kaynak endpoint yapılandırıp kontrol edebilirsiniz.'))),
                      ..._offers.map((o) => Card(
                            child: ListTile(
                              title: Text('${_sourceLabel(o.source)} • ${_fmt(o.lastPrice)}'),
                              subtitle: Text(
                                '${o.title}\n${o.lastCheckedAt == null ? 'Henüz kontrol edilmedi' : 'Son kontrol: ${DateFormat('dd.MM.yyyy HH:mm', 'tr_TR').format(o.lastCheckedAt!)}'}',
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                              isThreeLine: true,
                              trailing: IconButton(
                                icon: const Icon(Icons.open_in_new),
                                onPressed: () async {
                                  final uri = Uri.tryParse(o.url);
                                  if (uri != null) await launchUrl(uri, mode: LaunchMode.externalApplication);
                                },
                              ),
                            ),
                          )),
                      const SizedBox(height: 12),
                      Text('Fiyat geçmişi (son kayıtlar)', style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      if (_history.isEmpty)
                        const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('Henüz geçmiş yok. Kontrol çalıştıkça burada görünecek.')))
                      else
                        Card(
                          child: Column(
                            children: _history.map((h) {
                              final price = (h['price'] as num).toDouble();
                              final checkedAt = DateTime.parse(h['checked_at'] as String);
                              final source = h['source'] as String;
                              return ListTile(
                                dense: true,
                                title: Text('${_sourceLabel(source)} • ${_fmt(price)}'),
                                subtitle: Text(DateFormat('dd.MM.yyyy HH:mm', 'tr_TR').format(checkedAt)),
                              );
                            }).toList(),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }

  Widget _stat(String label, String value) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)),
      const SizedBox(height: 2),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
    ]);
  }
}
