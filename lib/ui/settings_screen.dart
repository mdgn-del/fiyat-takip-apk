import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/background_service.dart';
import '../services/settings_service.dart';

class SettingsScreen extends StatefulWidget {
  final SharedPreferences prefs;
  const SettingsScreen({super.key, required this.prefs});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final SettingsService settings;
  late final TextEditingController _intervalCtrl;
  final Map<String, TextEditingController> _endpointCtrls = {};
  final Map<String, TextEditingController> _apiKeyCtrls = {};

  @override
  void initState() {
    super.initState();
    settings = SettingsService(widget.prefs);
    _intervalCtrl = TextEditingController(text: settings.intervalMinutes.toString());
    for (final s in SettingsService.supportedSources) {
      _endpointCtrls[s] = TextEditingController(text: settings.sourceEndpoint(s));
      _apiKeyCtrls[s] = TextEditingController(text: settings.sourceApiKey(s));
    }
  }

  @override
  void dispose() {
    _intervalCtrl.dispose();
    for (final c in _endpointCtrls.values) {
      c.dispose();
    }
    for (final c in _apiKeyCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _saveInterval() async {
    final v = int.tryParse(_intervalCtrl.text.trim());
    if (v == null) return;
    final clamped = v.clamp(15, 24 * 60);
    await settings.setIntervalMinutes(clamped);
    _intervalCtrl.text = clamped.toString();
    await BackgroundService.registerPeriodicTask(widget.prefs);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kontrol sıklığı kaydedildi')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Genel', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _intervalCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Kontrol sıklığı (dakika, min 15)',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _saveInterval(),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(onPressed: _saveInterval, child: const Text('Sıklığı kaydet')),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            value: settings.notificationsEnabled,
            onChanged: (v) async { await settings.setNotificationsEnabled(v); setState(() {}); },
            title: const Text('Bildirimler açık'),
          ),
          SwitchListTile(
            value: settings.notifyOnTarget,
            onChanged: (v) async { await settings.setNotifyOnTarget(v); setState(() {}); },
            title: const Text('Hedef fiyat altına düşünce bildir'),
          ),
          SwitchListTile(
            value: settings.notifyOnDrop,
            onChanged: (v) async { await settings.setNotifyOnDrop(v); setState(() {}); },
            title: const Text('Fiyat düşünce bildir'),
          ),
          SwitchListTile(
            value: settings.notifyOnNewLow,
            onChanged: (v) async { await settings.setNotifyOnNewLow(v); setState(() {}); },
            title: const Text('7/30 gün en düşük yenilenince bildir'),
          ),
          SwitchListTile(
            value: settings.notifyOnBestSourceChange,
            onChanged: (v) async { await settings.setNotifyOnBestSourceChange(v); setState(() {}); },
            title: const Text('En ucuz kaynak değişince bildir'),
          ),
          const Divider(height: 32),
          Text('Kaynaklar (izinli API / endpoint)', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'Varsayılan modda uygulama kaynağı doğrudan aramayı dener (API anahtarı zorunlu değil). Eğer bir kaynak engellerse veya daha stabil olsun isterseniz buraya izinli endpoint/API key girebilirsiniz. Endpoint boşsa doğrudan deneme modu kullanılır.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 8),
          ...SettingsService.supportedSources.map((s) => _sourceCard(s)),
          const SizedBox(height: 16),
          const Text(
            'Not: Android pil optimizasyonu arka plan kontrollerini geciktirebilir. Güvenilir bildirim için pil optimizasyonundan muaf tutmayı düşünebilirsiniz.',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _sourceCard(String source) {
    final label = SettingsService.sourceLabels[source] ?? source;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
                Switch(
                  value: settings.isSourceEnabled(source),
                  onChanged: (v) async { await settings.setSourceEnabled(source, v); setState(() {}); },
                ),
              ],
            ),
            TextField(
              controller: _endpointCtrls[source],
              decoration: const InputDecoration(labelText: 'Arama endpoint URL (opsiyonel)', hintText: 'https://.../search'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _apiKeyCtrls[source],
              decoration: const InputDecoration(labelText: 'API key / token (opsiyonel)'),
              obscureText: true,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: () async {
                  await settings.setSourceEndpoint(source, _endpointCtrls[source]!.text);
                  await settings.setSourceApiKey(source, _apiKeyCtrls[source]!.text);
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$label kaynağı kaydedildi')));
                },
                child: const Text('Kaynağı kaydet'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
