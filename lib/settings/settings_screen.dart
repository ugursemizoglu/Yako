import 'package:material_ui/material_ui.dart';

import '../ai/local_model.dart';
import '../ai/model_section.dart';
import '../backup/backup.dart';
import '../backup/backup_section.dart';
import '../character/mood_screen.dart';
import '../lesson/lesson_store.dart';
import '../lesson/tease_section.dart';
import '../memory/memory_section.dart';
import '../notes/notes.dart';
import '../wake/wake.dart';
import '../wake/wake_section.dart';
import 'key_store.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.keyStore,
    required this.wake,
    required this.backup,
    required this.memory,
    required this.lessons,
    required this.model,
  });

  final KeyStore keyStore;
  final Wake wake;
  final Backup backup;
  final Notes memory;
  final LessonStore lessons;
  final LocalModel model;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _field = TextEditingController();
  bool _hasKey = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  // Kayıtlı anahtar ekrana hiç getirilmez, yalnızca var olup olmadığı gösterilir.
  Future<void> _refresh() async {
    final key = await widget.keyStore.read();
    if (mounted) setState(() => _hasKey = key != null);
  }

  Future<void> _save() async {
    final key = _field.text.trim();
    if (key.isEmpty) return _say('Önce anahtarı kutuya yapıştır.');
    // Başlıkta yalnızca görünür ASCII gönderilebilir.
    if (!RegExp(r'^[\x21-\x7E]+$').hasMatch(key)) {
      return _say('Bu bir anahtara benzemiyor. Boşluk veya Türkçe harf var.');
    }
    try {
      await widget.keyStore.write(key);
    } on Exception {
      return _say('Anahtar kaydedilemedi. Bir daha dener misin?');
    }
    _field.clear();
    await _refresh();
    if (mounted) FocusScope.of(context).unfocus();
    _say('Anahtar kaydedildi.');
  }

  Future<void> _delete() async {
    try {
      await widget.keyStore.delete();
    } on Exception {
      return _say('Anahtar silinemedi. Bir daha dener misin?');
    }
    await _refresh();
    _say('Anahtar silindi.');
  }

  void _say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('Gemini anahtarı', style: text.titleLarge),
          const SizedBox(height: 8),
          Text(_hasKey ? 'Kayıtlı bir anahtar var.' : 'Henüz anahtar yok.'),
          const SizedBox(height: 16),
          TextField(
            controller: _field,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: _hasKey ? 'Yeni anahtar' : 'Anahtarı buraya yapıştır',
            ),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _save, child: const Text('Kaydet')),
          if (_hasKey)
            TextButton(onPressed: _delete, child: const Text('Anahtarı sil')),
          const SizedBox(height: 32),
          WakeSection(wake: widget.wake),
          const SizedBox(height: 32),
          MemorySection(memory: widget.memory),
          const SizedBox(height: 32),
          TeaseSection(store: widget.lessons),
          const SizedBox(height: 32),
          ModelSection(model: widget.model),
          const SizedBox(height: 32),
          BackupSection(backup: widget.backup),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Yako\'nun halleri'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const MoodScreen())),
          ),
          const SizedBox(height: 16),
          Text('Anahtar nasıl alınır?', style: text.titleMedium),
          const SizedBox(height: 8),
          const SelectableText(
            '1. Tarayıcıda aistudio.google.com/apikey adresini aç.\n'
            '2. Google hesabınla gir ve ücretsiz bir anahtar oluştur.\n'
            '3. Anahtarı kopyalayıp yukarıya yapıştır.',
          ),
          const SizedBox(height: 24),
          Text('Bilmen iyi olur', style: text.titleMedium),
          const SizedBox(height: 8),
          const Text(
            'Anahtar yalnızca bu telefonda, şifreli saklanır. Söylediklerin '
            'cevap için Google\'a gönderilir. Ücretsiz kullanımda Google bu '
            'konuşmaları ürünlerini geliştirmek için kullanabilir; çok özel '
            'bilgileri söylememeni öneririm.',
          ),
        ],
      ),
    );
  }
}
