import 'package:material_ui/material_ui.dart';

import '../tasks/phone.dart';
import 'files.dart';
import 'language.dart';
import 'library.dart';

/// Kullanıcının çalışma dosyaları.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.library});

  final Library library;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  Library get library => widget.library;

  /// null: henüz bilinmiyor.
  bool? _ready;
  Language _language = Language.english;
  Map<Shelf, List<LibraryItem>> _shelves = const {};
  bool _busy = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _run(() async {});
  }

  /// İşi yapar, sonra listeyi yeniler. Sorunu ekranda gösterir.
  Future<void> _run(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      await work();
    } on TaskException catch (e) {
      problem = e.message;
    }
    try {
      await _refresh();
    } on TaskException catch (e) {
      problem ??= e.message;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  Future<void> _refresh() async {
    final ready = await library.files.ready();
    if (!mounted) return;
    setState(() => _ready = ready);
    if (!ready) return;
    final language = _language;
    final shelves = await library.scan(language);
    if (!mounted || language != _language) return;
    setState(() => _shelves = shelves);
  }

  void _choose(Language language) {
    setState(() {
      _language = language;
      _shelves = const {};
    });
    _run(() async {});
  }

  Future<bool> _sure(String title, String body, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Vazgeç'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _addFiles(Shelf shelf) => _run(() async {
    final language = _language;
    final refused = <String>[];
    for (final picked in await library.files.choose()) {
      final file = Picked(
        picked.uri,
        picked.name.replaceAll(RegExp(r'[/\\]'), '_').trim(),
      );
      if (!Library.accepts(shelf, file.name)) {
        refused.add(file.name);
        continue;
      }
      var replace = false;
      if (await library.has(language, shelf, file.name)) {
        if (!mounted) return;
        replace = await _sure(
          'Üzerine yazayım mı?',
          '"${file.name}" zaten var. Evet dersen eski dosya silinir, yerine '
              'yenisi gelir.',
          'Üzerine yaz',
        );
        if (!replace) continue;
      }
      await library.add(language, shelf, file, replace: replace);
    }
    if (refused.isNotEmpty) {
      throw TaskException(
        'Bu türü kullanamıyorum: ${refused.join(', ')}. '
        '${shelf == Shelf.material ? 'srt, pdf, txt, md, ses veya video' : 'pdf, txt veya md'} '
        'ekleyebilirsin.',
      );
    }
  });

  Future<void> _addLink() async {
    final link = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _LinkDialog(),
    );
    if (link == null) return;
    await _run(() => library.addLink(_language, link.$1, link.$2));
  }

  Future<void> _delete(Shelf shelf, LibraryItem item) async {
    final sure = await _sure(
      'Silinsin mi?',
      item.url == null
          ? '"${item.name}" yalnızca listeden değil, telefonundaki klasörden de '
                'silinir. Geri alınamaz.'
          : '"${item.name}" linki linkler.txt dosyasından silinir. Videonun '
                'kendisine bir şey olmaz.',
      'Sil',
    );
    if (sure) await _run(() => library.delete(_language, shelf, item));
  }

  Future<void> _open(LibraryItem item) async {
    if (item.url case final url?) {
      return _run(() => library.files.openLink(url));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kütüphane'),
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
        children: [
          Text(
            'Yalnızca kullanma hakkın olan dosyaları ekle. Dosyaların '
            'telefonunda kalır.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (_problem case final problem?) ...[
            const SizedBox(height: 12),
            Semantics(
              container: true,
              liveRegion: true,
              child: Text(
                problem,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (_ready == false)
            ..._setup(theme)
          else if (_ready == true) ...[
            SegmentedButton<Language>(
              showSelectedIcon: false,
              segments: [
                for (final l in Language.values)
                  ButtonSegment(value: l, label: Text(l.title)),
              ],
              selected: {_language},
              onSelectionChanged: _busy ? null : (s) => _choose(s.single),
            ),
            for (final shelf in Shelf.values) ..._shelf(theme, shelf),
            const SizedBox(height: 24),
            TextButton(
              onPressed: _busy ? null : () => _run(library.files.pick),
              child: const Text('Başka klasör seç'),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _setup(ThemeData theme) => [
    Text('Önce klasörünü seç', style: theme.textTheme.titleLarge),
    const SizedBox(height: 8),
    const Text(
      'Çalışma dosyaların telefonunda "ogrenme" adlı bir klasörde durur. '
      'Açılan ekranda Documents içindeki "ogrenme" klasöründeyken "Bu klasörü '
      'kullan" düğmesine bas. Klasör görünmüyorsa Documents\'ı seç, içine ben '
      'açarım. Yako yalnızca seçtiğin klasöre ulaşabilir.',
    ),
    const SizedBox(height: 16),
    FilledButton(
      onPressed: _busy ? null : () => _run(library.files.pick),
      child: const Text('Klasörü seç'),
    ),
  ];

  List<Widget> _shelf(ThemeData theme, Shelf shelf) {
    final items = _shelves[shelf];
    return [
      const SizedBox(height: 24),
      Text(shelf.title, style: theme.textTheme.titleLarge),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          FilledButton.tonalIcon(
            onPressed: _busy ? null : () => _addFiles(shelf),
            icon: const Icon(Icons.add),
            label: const Text('Dosya ekle'),
          ),
          if (shelf == Shelf.material)
            FilledButton.tonalIcon(
              onPressed: _busy ? null : _addLink,
              icon: const Icon(Icons.link),
              label: const Text('Link ekle'),
            ),
        ],
      ),
      if (items != null && items.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            shelf == Shelf.material
                ? 'Henüz dosya yok. Bir altyazı (srt) ile başlayabilirsin.'
                : 'Henüz dosya yok. Çalışma yöntemini anlatan bir yazı '
                      'koyabilirsin.',
          ),
        ),
      for (final item in items ?? const <LibraryItem>[])
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(_icon(item)),
          title: Text(item.name),
          subtitle: Text(
            [
              item.state.label,
              if (item.count > 0) '${item.count} cümle',
            ].join(' · '),
          ),
          onTap: _busy || item.url == null ? null : () => _open(item),
          trailing: IconButton(
            tooltip: 'Sil',
            icon: const Icon(Icons.delete_outline),
            onPressed: _busy ? null : () => _delete(shelf, item),
          ),
        ),
    ];
  }

  static IconData _icon(LibraryItem item) => item.url != null
      ? Icons.link
      : switch (item.state) {
          FileState.unreadable => Icons.error_outline,
          FileState.noSubtitle => Icons.subtitles_off_outlined,
          FileState.later => Icons.description_outlined,
          _ => item.media == null ? Icons.subtitles : Icons.play_circle_outline,
        };
}

class _LinkDialog extends StatefulWidget {
  const _LinkDialog();

  @override
  State<_LinkDialog> createState() => _LinkDialogState();
}

class _LinkDialogState extends State<_LinkDialog> {
  final _name = TextEditingController();
  final _url = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _url.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Link ekle'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Link'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Ad',
              helperText:
                  'Altyazı dosyan "film.srt" ise buraya "film" yaz. Video '
                  'indirilmez.',
              helperMaxLines: 3,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Vazgeç'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, (_name.text, _url.text)),
        child: const Text('Ekle'),
      ),
    ],
  );
}
