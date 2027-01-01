import 'dart:convert';

import 'package:flutter/services.dart';

import '../tasks/phone.dart';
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
  Notes(this._store);

  static const _file = 'notlar';

  final Store _store;

  /// Eskiden yeniye. Dosya okunamıyorsa hata verir; boş sayılsaydı ilk yeni not
  /// eskilerin üzerine yazılırdı.
  Future<List<Note>> all() async {
    try {
      final text = await _store.read(_file);
      if (text == null) return [];
      return [
        for (final item in jsonDecode(text) as List<dynamic>)
          Note(
            item['id'] as int,
            DateTime.fromMillisecondsSinceEpoch(item['at'] as int),
            item['text'] as String,
          ),
      ]..sort((a, b) => a.at.compareTo(b.at));
    } on PlatformException {
      throw const TaskException('Notlarıma ulaşamadım.');
    } on FormatException {
      throw const TaskException('Not dosyam bozulmuş, okuyamıyorum.');
    } on TypeError {
      throw const TaskException('Not dosyam bozulmuş, okuyamıyorum.');
    }
  }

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

  Future<void> remove(int id) async => _save([
    for (final n in await all())
      if (n.id != id) n,
  ]);

  Future<void> _save(List<Note> notes) async {
    try {
      await _store.write(
        _file,
        jsonEncode([
          for (final n in notes)
            {'id': n.id, 'at': n.at.millisecondsSinceEpoch, 'text': n.text},
        ]),
      );
    } on PlatformException {
      throw const TaskException('Notu kaydedemedim. Telefonda yer var mı?');
    }
  }
}
