import 'package:flutter/material.dart';

import '../models/search_result.dart';
import '../services/tracking_service.dart';

class AddProductScreen extends StatefulWidget {
  final TrackingService tracking;
  const AddProductScreen({super.key, required this.tracking});

  @override
  State<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends State<AddProductScreen> {
  int _mode = 0; // 0 = link, 1 = name search
  final _urlCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _targetCtrl = TextEditingController();
  bool _fetching = false;
  bool _searching = false;
  bool _saving = false;
  List<SearchResult> _results = [];
  final Set<int> _selected = {};
  String? _info;
  String? _detectedSource;
  double? _foundPrice;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _nameCtrl.dispose();
    _targetCtrl.dispose();
    super.dispose();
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
      'diger': 'Diğer site',
    };
    return labels[id] ?? id;
  }

  Future<void> _fetchFromLink() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      setState(() => _info = 'Geçerli bir ürün linki girin (https://...)');
      return;
    }
    setState(() {
      _fetching = true;
      _info = 'Link okunuyor...';
      _foundPrice = null;
      _detectedSource = widget.tracking.detectSource(url);
    });
    final r = await widget.tracking.fetchFromLink(url);
    if (!mounted) return;
    setState(() {
      _fetching = false;
      _foundPrice = r.price;
      if (r.title != null && r.title!.isNotEmpty && _nameCtrl.text.trim().isEmpty) {
        _nameCtrl.text = r.title!;
      }
      if (r.price != null && _targetCtrl.text.trim().isEmpty) {
        // don't force target; leave blank
      }
      _info = r.price == null
          ? 'Site fiyatı vermedi (engel olabilir). Yine de kaydedebilirsiniz; uygulama her kontrol sırasında tekrar deneyecek. İsterseniz fiyatı elle girin.'
          : 'Fiyat bulundu: ${_fmtPrice(r.price)} • Kaynak: ${_sourceLabel(_detectedSource!)}';
    });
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
          ? 'Doğrudan aramada sonuç bulunamadı (siteler bot koruması koyabilir). Link ile ekleme yöntemini deneyin.'
          : 'Eşleşmeleri seçip kaydedin.';
      final seenSources = <String>{};
      for (var i = 0; i < results.length; i++) {
        if (seenSources.add(results[i].source)) _selected.add(i);
      }
    });
  }

  Future<void> _save() async {
    final url = _urlCtrl.text.trim();
    final name = _nameCtrl.text.trim();
    final target = _parsePrice(_targetCtrl.text);

    if (_mode == 0) {
      if (url.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lütfen ürün linkini girin')));
        return;
      }
      setState(() => _saving = true);
      await widget.tracking.addProductFromLink(
        name: name.isEmpty ? _sourceLabel(widget.tracking.detectSource(url)) : name,
        url: url,
        targetPrice: target,
        initialPrice: _foundPrice,
        source: widget.tracking.detectSource(url),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_foundPrice == null ? 'Ürün takibe alındı. Fiyat bulunamadı; sonraki kontrollerde tekrar denenecek.' : 'Ürün takibe alındı • Başlangıç fiyatı ${_fmtPrice(_foundPrice)}')));
      Navigator.of(context).pop(true);
      return;
    }

    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lütfen ürün adını girin')));
      return;
    }
    setState(() => _saving = true);
    final product = await widget.tracking.addProduct(name, targetPrice: target);
    final selected = _selected.toList()..sort();
    final picked = selected.map((i) => _results[i]).toList();
    if (picked.isNotEmpty && product.id != null) {
      await widget.tracking.addOffersFromResults(product.id!, picked);
    }
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ürün ekle')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('Link ile ekle'), icon: Icon(Icons.link)),
              ButtonSegment(value: 1, label: Text('Ad ile ara'), icon: Icon(Icons.search)),
            ],
            selected: {_mode},
            onSelectionChanged: (v) => setState(() {
              _mode = v.first;
              _info = null;
              _results = [];
              _selected.clear();
            }),
          ),
          const SizedBox(height: 16),
          if (_mode == 0) ...[
            TextField(
              controller: _urlCtrl,
              decoration: const InputDecoration(
                labelText: 'Ürün linki',
                hintText: 'https://www.trendyol.com/...',
                border: OutlineInputBorder(),
              ),
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: _fetching ? null : _fetchFromLink,
                icon: _fetching
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.price_change),
                label: const Text('Linkten fiyat oku'),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Ürün adı (opsiyonel)',
                hintText: 'Boş bırakırsanız linkten okunur',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _targetCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Hedef fiyat (opsiyonel)', border: OutlineInputBorder()),
            ),
          ] else ...[
            TextField(
              controller: _nameCtrl,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(labelText: 'Ürün adı', hintText: 'Örn. Sony WH-1000XM5', border: OutlineInputBorder()),
              onSubmitted: (_) => _search(),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _targetCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Hedef fiyat (opsiyonel)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _searching ? null : _search,
              icon: _searching
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.search),
              label: const Text('Kaynaklarda ara'),
            ),
            if (_results.isNotEmpty) ...[
              const SizedBox(height: 12),
              ...List.generate(_results.length, (i) {
                final r = _results[i];
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: CheckboxListTile(
                    value: _selected.contains(i),
                    onChanged: (v) => setState(() => v == true ? _selected.add(i) : _selected.remove(i)),
                    title: Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: Text('${_sourceLabel(r.source)} • ${_fmtPrice(r.price)}', maxLines: 2, overflow: TextOverflow.ellipsis),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                );
              }),
            ],
          ],
          if (_info != null) ...[
            const SizedBox(height: 12),
            Card(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Padding(padding: const EdgeInsets.all(12), child: Text(_info!)),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Takibe al'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Link ile ekleme önerilen yöntemdir: ürün sayfasını uygulama açar, fiyatı okumaya çalışır ve düzenli kontrol eder. Site engellerse fiyat elle girilebilir veya Ayarlar’dan izinli endpoint tanımlanabilir.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}
