import 'package:material_ui/material_ui.dart';

import '../lesson/lesson.dart';
import '../lesson/lesson_screen.dart';
import '../lesson/lesson_store.dart';
import '../lesson/method.dart' as method;
import '../lesson/producer.dart';
import '../tasks/phone.dart';
import '../tasks/repeat.dart';
import '../tasks/turkish.dart';
import 'files.dart';
import 'language.dart';
import 'library.dart';
import 'phrases.dart';

/// Kullanıcının çalışma dosyaları.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.lessons, this.study});

  final Lessons lessons;

  /// "İngilizce çalışalım" denerek açıldıysa; ders kendiliğinden başlar.
  final Language? study;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  Library get library => widget.lessons.library;

  /// null: henüz bilinmiyor.
  bool? _ready;
  late Language _language = widget.study ?? Language.english;
  int _due = 0;
  Map<Shelf, List<LibraryItem>> _shelves = const {};

  /// Çalışılmayı bekleyen üretilmiş cümle.
  int _made = 0;
  List<Phrases> _phrases = const [];
  Level _level = Level.a2;

  /// Onaylanmış ders akışı; hiç seçilmediyse null.
  List<method.Step>? _steps;

  /// Bu dilin günlük ders teklifi; kapalıysa null.
  Reminder? _offer;
  List<LessonSummary> _summaries = const [];
  bool _busy = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _run(() async {}).then((_) {
      if (widget.study != null && mounted) _studyToday(autoStart: true);
    });
  }

  /// Günün dersi: en son çalışılan, yoksa ilk uygun materyalle.
  Future<void> _studyToday({bool autoStart = false}) async {
    if (_ready != true) return;
    final ready = [
      for (final i in _shelves[Shelf.material] ?? const <LibraryItem>[])
        if (i.text != null) i,
    ];
    final last = await widget.lessons.store.lastFile(_language);
    final same = ready.where((i) => i.text == last);
    final item =
        same.where((i) => i.media != null).firstOrNull ??
        same.firstOrNull ??
        ready.firstOrNull;
    await _run(
      () async =>
          _show(await widget.lessons.openDaily(_language, item), autoStart),
    );
  }

  Future<void> _chat() => _run(
    () async => _show(await widget.lessons.openDaily(_language, null), true),
  );

  Future<void> _study(LibraryItem? item) => _run(() async {
    // Yöntem dosyası ilk derste bir kez sorulur.
    final file = _shelves[Shelf.method]
        ?.where((i) => i.state == FileState.ready)
        .firstOrNull;
    if (item != null && _steps == null && file != null) {
      if (!await _askMethod(file)) {
        await widget.lessons.store.setSteps(_language, const [
          method.Step.shadow,
        ]);
      }
    }
    await _show(await widget.lessons.open(_language, item), false);
  });

  /// Günlük teklifin saati; teklif bir hatırlatma olarak telefonda durur.
  Future<void> _setOffer() async {
    final old = _offer;
    final time = await showTimePicker(
      context: context,
      initialTime: old == null
          ? const TimeOfDay(hour: 20, minute: 0)
          : TimeOfDay.fromDateTime(old.at),
      helpText: 'Ders saati',
      cancelText: 'Vazgeç',
      confirmText: 'Tamam',
    );
    if (time == null) return;
    await _run(() async {
      final phone = widget.lessons.planner.phone;
      if (!await phone.allow(Permit.notify)) {
        throw const TaskException(
          'Dersi teklif edebilmem için bildirim izni gerekiyor. Telefonun '
          'ayarlarından Yako uygulamasına izin verebilirsin.',
        );
      }
      final now = widget.lessons.planner.now();
      await phone.remind(
        DateTime(now.year, now.month, now.day, time.hour, time.minute),
        '${_language.title} dersi',
        repeat: const Repeat.daily(),
        study: _language.id,
      );
      if (old != null) await phone.forget(old.id);
    });
  }

  Future<void> _stopOffer(Reminder offer) =>
      _run(() => widget.lessons.planner.phone.forget(offer.id));

  Future<void> _studyMade() =>
      _run(() async => _show(await widget.lessons.openMade(_language), false));

  Future<void> _show(Lesson lesson, bool autoStart) async {
    setState(() => _busy = false);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LessonScreen(lesson: lesson, autoStart: autoStart),
      ),
    );
  }

  static String _flow(List<method.Step> steps) =>
      steps.map((s) => s.title).join(' → ');

  /// Yazıdan anlaşılan akışı onaylatır. Yazı telefonda okunur.
  Future<bool> _askMethod(LibraryItem item) async {
    final steps = method.readMethod(
      await library.text(_language, Shelf.method, item.name),
    );
    if (!mounted) return false;
    if (steps.isEmpty) {
      await _ask<void>(
        (context) => AlertDialog(
          title: const Text('Bu yöntemi çıkaramadım'),
          content: Text(
            '"${item.name}" içinde uygulayabildiğim bir adım bulamadım. '
            'Dinleme, gölgeleme, kalıp ve dinle-anlat yapabiliyorum.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Tamam'),
            ),
          ],
        ),
      );
      return false;
    }
    return _approve('"${item.name}" dosyasından anladığım:', steps);
  }

  Future<bool> _approve(String intro, List<method.Step> steps) async {
    final yes = await _sure(
      'Böyle çalışalım mı?',
      [
        intro,
        '',
        for (final (i, s) in steps.indexed) '${i + 1}. ${s.title}: ${s.about}',
        '',
        'Yöntemin diğer ayrıntılarını henüz uygulayamıyorum.',
      ].join('\n'),
      'Onayla',
    );
    if (yes) await widget.lessons.store.setSteps(_language, steps);
    return yes;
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
    final store = widget.lessons.store;
    final due = await store.due(language, DateTime.now());
    final made = (await store.made(language)).where((m) => !m.used).length;
    final phrases = await library.phrases(language);
    final level = await store.level(language);
    final steps = await store.steps(language);
    final summaries = await store.summaries();
    final offers = await widget.lessons.planner.phone.reminders();
    if (!mounted || language != _language) return;
    setState(() {
      _offer = offers.where((r) => r.study == language.id).firstOrNull;
      _summaries = [
        for (final s in summaries.reversed)
          if (s.language == language) s,
      ];
      _shelves = shelves;
      _due = due.length;
      _made = made;
      _phrases = phrases;
      _level = level;
      _steps = steps;
    });
  }

  void _choose(Language language) {
    setState(() {
      _language = language;
      _shelves = const {};
      _due = 0;
      _made = 0;
      _phrases = const [];
      _steps = null;
      _offer = null;
      _summaries = const [];
    });
    _run(() async {});
  }

  /// Soru açıkken iş sürmüyor; ilerleme çubuğu dönmesin.
  Future<T?> _ask<T>(WidgetBuilder builder) async {
    final busy = _busy;
    setState(() => _busy = false);
    final answer = await showDialog<T>(context: context, builder: builder);
    if (mounted) setState(() => _busy = busy);
    return answer;
  }

  Future<bool> _sure(String title, String body, String yes) async =>
      await _ask<bool>(
        (context) => AlertDialog(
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
    await _study(item);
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
            ..._today(theme),
            if (_due > 0) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _busy ? null : () => _study(null),
                icon: const Icon(Icons.replay),
                label: Text('$_due kelimenin tekrar zamanı geldi'),
              ),
            ],
            if (_phrases.any((p) => p.chunks.isNotEmpty)) ..._newOnes(theme),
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

  /// Günün dersi, günlük teklif ve özetler.
  List<Widget> _today(ThemeData theme) => [
    const SizedBox(height: 24),
    Text('Günün dersi', style: theme.textTheme.titleLarge),
    const SizedBox(height: 8),
    const Text(
      '10 dakika: 3 dinleme, 4 tekrar, 3 sohbet. Sohbette söylediklerin ve '
      'günün kalıpları Gemini\'ye gider, dosyaların gitmez.',
    ),
    const SizedBox(height: 12),
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: _busy ? null : _studyToday,
          icon: const Icon(Icons.play_arrow),
          label: const Text('Dersi başlat'),
        ),
        FilledButton.tonalIcon(
          onPressed: _busy ? null : _chat,
          icon: const Icon(Icons.forum_outlined),
          label: const Text('Yalnızca sohbet'),
        ),
      ],
    ),
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.schedule),
      title: Text(
        _offer == null
            ? 'Her gün ders teklif edeyim mi?'
            : 'Her gün ${clock(_offer!.at)} gibi teklif ediyorum',
      ),
      subtitle: Text(_offer == null ? 'Saat seçmek için dokun' : 'Değiştir'),
      onTap: _busy ? null : _setOffer,
      trailing: _offer == null
          ? null
          : IconButton(
              tooltip: 'Teklif etme',
              icon: const Icon(Icons.close),
              onPressed: _busy ? null : () => _stopOffer(_offer!),
            ),
    ),
    if (_summaries.isNotEmpty)
      ExpansionTile(
        key: ValueKey(('özet', _language)),
        tilePadding: EdgeInsets.zero,
        title: const Text('Sohbet özetlerin'),
        children: [
          for (final s in _summaries.take(30))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.lines.map((l) => l.$1).join(' ')),
              subtitle: Text(
                '${describeDate(s.at)}\n${s.lines.map((l) => l.$2).join(' ')}',
              ),
              trailing: IconButton(
                tooltip: 'Özeti sil',
                icon: const Icon(Icons.delete_outline),
                onPressed: _busy
                    ? null
                    : () => _run(() => widget.lessons.store.removeSummary(s)),
              ),
            ),
        ],
      ),
  ];

  /// Dosyalardaki kalıplarla yeni cümleler.
  List<Widget> _newOnes(ThemeData theme) => [
    const SizedBox(height: 24),
    Text('Yeni cümleler', style: theme.textTheme.titleLarge),
    const SizedBox(height: 8),
    Text(
      '${_made > 0 ? '$_made cümle hazır. ' : ''}'
      'Dosyalarındaki kalıplardan yeni cümleler kurdururum. Gemini\'ye '
      'yalnızca seçilen kalıplar ve kelimeler gider, dosyaların gitmez.',
    ),
    const SizedBox(height: 12),
    SegmentedButton<Level>(
      showSelectedIcon: false,
      segments: [
        for (final l in Level.values)
          ButtonSegment(value: l, label: Text(l.title)),
      ],
      selected: {_level},
      onSelectionChanged: _busy
          ? null
          : (s) =>
                _run(() => widget.lessons.store.setLevel(_language, s.single)),
    ),
    const SizedBox(height: 12),
    FilledButton.icon(
      onPressed: _busy ? null : _studyMade,
      icon: const Icon(Icons.auto_awesome),
      label: const Text('Yeni cümlelerle çalış'),
    ),
    ExpansionTile(
      key: ValueKey(_language),
      tilePadding: EdgeInsets.zero,
      title: const Text('Bulduğum kalıplar'),
      children: [
        for (final p in _phrases)
          if (p.chunks.isNotEmpty)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(p.file),
              subtitle: Text(p.chunks.take(20).join(' · ')),
            ),
      ],
    ),
  ];

  /// Ders akışı ve hazır yöntemler.
  List<Widget> _methods(ThemeData theme) => [
    Text(
      _steps == null
          ? 'Ders akışı seçilmedi. Hazır bir yöntem seç ya da kendi dosyana '
                'dokun.'
          : 'Ders akışın: ${_flow(_steps!)}',
    ),
    const SizedBox(height: 8),
    Wrap(
      spacing: 8,
      children: [
        for (final MapEntry(key: name, value: steps)
            in method.readyMethods.entries)
          ActionChip(
            label: Text(name),
            onPressed: _busy
                ? null
                : () => _run(() => _approve('Hazır yöntem: $name', steps)),
          ),
      ],
    ),
    const SizedBox(height: 8),
  ];

  List<Widget> _shelf(ThemeData theme, Shelf shelf) {
    final items = _shelves[shelf];
    return [
      const SizedBox(height: 24),
      Text(shelf.title, style: theme.textTheme.titleLarge),
      const SizedBox(height: 8),
      if (shelf == Shelf.method) ..._methods(theme),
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
              if (item.count > 0)
                '${item.count} ${item.state == FileState.phrases ? 'kalıp ve kelime' : 'cümle'}',
            ].join(' · '),
          ),
          onTap: _busy
              ? null
              : shelf == Shelf.method
              ? (item.state == FileState.ready
                    ? () => _run(() => _askMethod(item))
                    : null)
              : item.url == null && item.text == null
              ? null
              : () => _open(item),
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
          FileState.phrases => Icons.description_outlined,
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
