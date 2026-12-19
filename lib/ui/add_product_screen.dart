import 'package:flutter/material.dart';

import '../data/database.dart';
import '../models/search_result.dart';
import '../services/tracking_service.dart';

class AddProductScreen extends StatefulWidget {
  final AppDatabase db;
  final TrackingService tracking;
  const AddProductScreen({super.key, required this.db, required this.tracking});

  @override
  State<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends State<AddProductScreen> {
  final _nameCtrl = TextEditingController();
  final _targetCtrl = TextEditingController();
  bool _searching = false;
  bool _saving = false;
  List<SearchResult> _results = [];
  final Set<int> _selected = {};
  String? _info;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _targetCtrl.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _nameCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _searching = true;
      _info = null;
      _results = [];
      _selected.clear();
    });
    final results = await widget.tracking.searchAll(q);
    if (!mounted) return;
    setState(() {
      _results = results;
      _searching = false;
      _info = results.isEmpty
          ? 'Sonuç bulunamadı. Ayarlar > Kaynaklar bölümünden izinli API/endpoint girin. Yine de ürünü ekleyip endpointleri sonra yapılandırabilirsiniz.'
          : 'Takibe almak istediğiniz eşleşmeleri seçin (yanlış ürünleri işaretlemeyin).';
      // preselect cheapest per source
      final seenSources = <String>{};
      for (var i = 0; i < results.length; i++) {
        if (seenSources.add(results[i].source)) _selected.add(i);
      }
    });
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() => _saving = true);
    final target = _parsePrice(_targetCtrl.text);
    final product = await widget.tracking.addProduct(name, targetPrice: target);
    final selectedResults = _selected.toList()..sort();
    final picked = selectedResults.map((i) => _results[i]).toList();
    if (picked.isNotEmpty && product.id != null) {
      await widget.tracking.addOffersFromResults(product.id!, picked);
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  double? _parsePrice(String s) {
    var t = s.trim();
    if (t.isEmpty) return null;
    t = t.replaceAll('.', '').replaceAll(',', '.').replaceAll(RegExp(r'[^0-9\.]'), '');
    return double.tryParse(t);
  }

  String _fmtPrice(double? v) {
    if (v == null) return 'Fiyat yok';
    return '${v.toStringAsFixed(2).replaceAll('.', ',')} TL';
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ürün ekle')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _nameCtrl,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              labelText: 'Ürün adı',
              hintText: 'Örn. Sony WH-1000XM5',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _search(),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _targetCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Hedef fiyat (opsiyonel)',
              hintText: 'Örn. 8500',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _searching ? null : _search,
                  icon: _searching ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.search),
                  label: const Text('Kaynaklarda ara'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: _saving ? null : _save,
                child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Kaydet'),
              ),
            ],
          ),
          if (_info != null) ...[
            const SizedBox(height: 12),
            Text(_info!),
          ],
          const SizedBox(height: 8),
          if (_results.isNotEmpty)
            ...List.generate(_results.length, (i) {
              final r = _results[i];
              final selected = _selected.contains(i);
              return Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: CheckboxListTile(
                  value: selected,
                  onChanged: (v) => setState(() => v == true ? _selected.add(i) : _selected.remove(i)),
                  title: Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${_sourceLabel(r.source)} • ${_fmtPrice(r.price)}${r.seller != null ? ' • ${r.seller}' : ''}\n${r.url}', maxLines: 2, overflow: TextOverflow.ellipsis),
                  isThreeLine: true,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              );
            }),
          const SizedBox(height: 16),
          const Text(
            'Not: Gerçek arama sonuçları için Ayarlar ekranından kaynaklara izinli endpoint/API bilgisi girmeniz gerekir. Endpoint yoksa ürün yine de kaydedilir; daha sonra kaynak yapılandırıp "Şimdi kontrol et" ile fiyatlar çekilir.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
