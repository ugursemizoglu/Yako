import '../notes/store.dart';
import '../tasks/turkish.dart';

enum ListKind {
  shopping('alisveris', 'Alışveriş'),
  todo('is', 'İş');

  const ListKind(this.id, this.title);

  /// Dosyada, yedekte ve yapay zekada kullanılan ad.
  final String id;
  final String title;

  static ListKind? of(Object? id) =>
      values.where((k) => k.id == id).firstOrNull;
}

class ListItem {
  const ListItem(this.kind, this.text, {this.doneAt});

  final ListKind kind;
  final String text;

  /// Alındığı veya yapıldığı zaman; duruyorsa null.
  final DateTime? doneAt;

  bool get open => doneAt == null;

  bool sameAs(ListItem other) =>
      kind == other.kind && fold(text) == fold(other.text);
}

/// Alışveriş ve iş listesi; yalnızca cihazda saklanır.
class Lists {
  Lists(Store store) : _file = JsonFile(store, 'listeler', 'Liste');

  /// Bitenler akşam özeti için bir süre durur, sonra silinir.
  static const keepDone = Duration(days: 30);

  final JsonFile _file;

  Future<List<ListItem>> all() => _file.read(
    (item) => ListItem(
      ListKind.of(item['list'])!,
      item['text'] as String,
      doneAt: switch (item['done']) {
        null => null,
        final Object ms => DateTime.fromMillisecondsSinceEpoch(ms as int),
      },
    ),
  );

  Future<List<ListItem>> open([ListKind? kind]) async => [
    for (final i in await all())
      if (i.open && (kind == null || i.kind == kind)) i,
  ];

  /// Listede duran aynı öğe çoğalmaz, biten öğe yeniden açılır. Eklenenleri
  /// döndürür.
  Future<List<ListItem>> add(Iterable<ListItem> wanted) async {
    final items = await all();
    final added = <ListItem>[];
    for (final item in wanted) {
      if (items.any((i) => i.open && i.sameAs(item))) continue;
      items
        ..removeWhere(item.sameAs)
        ..add(item);
      added.add(item);
    }
    if (added.isNotEmpty) await _save(items);
    return added;
  }

  Future<void> finish(List<ListItem> done, DateTime at) async => _save([
    for (final i in await all())
      if (i.open && done.any(i.sameAs))
        ListItem(i.kind, i.text, doneAt: at)
      else if (i.open || at.difference(i.doneAt!) < keepDone)
        i,
  ]);

  Future<void> remove(List<ListItem> gone) async => _save([
    for (final i in await all())
      if (!i.open || !gone.any(i.sameAs)) i,
  ]);

  Future<void> _save(List<ListItem> items) => _file.write([
    for (final i in items)
      {
        'list': i.kind.id,
        'text': i.text,
        'done': ?i.doneAt?.millisecondsSinceEpoch,
      },
  ]);
}
