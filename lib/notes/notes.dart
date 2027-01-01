import 'store.dart';

class Note {
  const Note(this.id, this.at, this.text);

  final int id;

  /// Alındığı zaman.
  final DateTime at;
  final String text;
}

/// Kullanıcının notları; yalnızca cihazda saklanır.
class Notes {
  Notes(Store store) : _file = JsonFile(store, 'notlar', 'Not');

  /// Yako'nun kullanıcı hakkında aklında tuttukları; her sohbette kullanılır.
  Notes.memory(Store store) : _file = JsonFile(store, 'hafiza', 'Hafıza');

  final JsonFile _file;

  /// Uygulama açıldığından beri kaç kez bir şey silindi? Sohbet, silineni kendi
  /// geçmişinden de atmak için bakar.
  int removals = 0;

  /// Eskiden yeniye.
  Future<List<Note>> all() async => (await _file.read(
    (item) => Note(
      item['id'] as int,
      DateTime.fromMillisecondsSinceEpoch(item['at'] as int),
      item['text'] as String,
    ),
  ))..sort((a, b) => a.at.compareTo(b.at));

  Future<void> add(DateTime at, String text) => addAll([(at, text)]);

  Future<void> addAll(Iterable<(DateTime, String)> fresh) async {
    final notes = await all();
    var id = notes.fold(0, (max, n) => n.id > max ? n.id : max);
    await _save([
      ...notes,
      for (final (at, text) in fresh) Note(++id, at, text),
    ]);
  }

  Future<void> edit(int id, String text) async => _save([
    for (final n in await all()) n.id == id ? Note(id, n.at, text) : n,
  ]);

  Future<void> remove(int id) async {
    await _save([
      for (final n in await all())
        if (n.id != id) n,
    ]);
    removals++;
  }

  Future<void> clear() async {
    await _save(const []);
    removals++;
  }

  Future<void> _save(List<Note> notes) => _file.write([
    for (final n in notes)
      {'id': n.id, 'at': n.at.millisecondsSinceEpoch, 'text': n.text},
  ]);
}
