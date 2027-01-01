import 'package:flutter/services.dart';

import 'repeat.dart';

/// Rehberdeki bir kişi ([id] numarası) veya uygulama ([id] paket adı).
class Entry {
  const Entry(this.name, this.id);
  final String name;
  final String id;
}

class Reminder {
  const Reminder(this.id, this.at, this.text, {this.repeat, this.study});
  final int id;
  final DateTime at;
  final String text;

  /// Yineleniyorsa; [at] o zaman sıradaki seferdir.
  final Repeat? repeat;

  /// Ders teklifiyse dilin [Language.id] değeri.
  final String? study;
}

/// Kullanıcıya olduğu gibi söylenebilecek Türkçe bir hata.
class TaskException implements Exception {
  const TaskException(this.message);
  final String message;

  @override
  String toString() => message;
}

enum Permit { contacts, call, notify }

/// Telefonda yapılabilen işler (bkz. PhoneBridge.kt).
abstract interface class PhoneActions {
  Future<bool> locked();

  /// Kilit ekranı açıksa kullanıcıdan kilidi açmasını ister.
  Future<bool> unlock();
  Future<bool> allow(Permit permit);
  Future<List<Entry>> contacts();
  Future<List<Entry>> apps();

  /// [days] [DateTime.weekday] değerleridir; boşsa alarm bir kez çalar.
  Future<void> setAlarm(int hour, int minute, String note, List<int> days);
  Future<void> addEvent(
    String title,
    DateTime start,
    DateTime end,
    String place,
  );
  Future<void> call(String number);

  /// Acil numarayı çevirme ekranına yazar, aramayı kullanıcı başlatır. Telefon
  /// kilitliyse kilidin üstündeki acil arama ekranı açılır; o ekranda
  /// numara yazılı gelmeyebilir.
  Future<void> dial(String number);

  /// Mesajı uygulamasında hazırlar, gönderme tuşuna kullanıcı basar.
  Future<void> writeSms(String number, String text);
  Future<void> writeWhatsApp(String number, String text);
  Future<void> directions(String place, String mode);

  /// Navigasyonu dokunmadan başlatır. [mode]: driving, walking, bicycling.
  Future<void> navigate(String place, String mode, {bool avoidTolls = false});
  Future<void> open(String package);

  /// Yazıyı Samsung Notes'ta yeni not olarak açar.
  Future<void> shareNote(String text);

  /// Çalan medyayı durdurur ve ana ekrana döner.
  Future<void> close();

  /// [repeat] varsa [at] geçmişte olabilir; telefon ilk uygun zamanı bulur.
  /// [study] varsa hatırlatma o dilin ders teklifidir.
  Future<void> remind(
    DateTime at,
    String text, {
    Repeat? repeat,
    String? study,
  });

  /// Bildirimden "Başla" denen ders teklifi; bir kez döner, yoksa null.
  Future<Reminder?> offered();
  Future<List<Reminder>> reminders();
  Future<void> forget(int id);

  /// Çalan hatırlatma yapıldı: siler, yineleniyorsa sıradakine geçer.
  Future<void> finish(int id);

  /// Çalan hatırlatmayı 10 dakika erteler.
  Future<void> snooze(int id);

  /// Uygulama ekrandayken bir hatırlatmanın zamanı gelince çağrılır. Sohbet
  /// hatırlatmayı üstlenirse true döner; yoksa telefon kendisi söyler.
  set onReminder(bool Function(Reminder reminder)? callback);
}

class AndroidPhone implements PhoneActions {
  static const _channel = MethodChannel('yako/phone');

  Future<T?> _call<T>(String method, [Object? argument]) async {
    try {
      return await _channel.invokeMethod<T>(method, argument);
    } on PlatformException catch (e) {
      throw TaskException(switch (e.code) {
        'no_app' => 'Bunu yapacak uygulamayı telefonunda bulamadım.',
        'denied' => 'Bunun için telefon bana izin vermedi.',
        _ => 'Bunu yaparken bir sorun çıktı.',
      });
    }
  }

  Future<List<Entry>> _entries(String method) async => [
    for (final item in await _call<List<Object?>>(method) ?? const [])
      if (item case {'name': final String name, 'id': final String id})
        Entry(name, id),
  ];

  @override
  Future<bool> locked() async => await _call<bool>('locked') ?? false;
  @override
  Future<bool> unlock() async => await _call<bool>('unlock') ?? false;
  @override
  Future<bool> allow(Permit permit) async =>
      await _call<bool>('allow', permit.name) ?? false;
  @override
  Future<List<Entry>> contacts() => _entries('contacts');
  @override
  Future<List<Entry>> apps() => _entries('apps');

  @override
  Future<void> setAlarm(int hour, int minute, String note, List<int> days) =>
      _call<void>('alarm', {
        'hour': hour,
        'minute': minute,
        'note': note,
        // Android haftayı pazardan (1) başlatır.
        'days': [for (final d in days) d % 7 + 1],
      });

  @override
  Future<void> addEvent(
    String title,
    DateTime start,
    DateTime end,
    String place,
  ) => _call<void>('event', {
    'title': title,
    'start': start.millisecondsSinceEpoch,
    'end': end.millisecondsSinceEpoch,
    'place': place,
  });

  @override
  Future<void> call(String number) => _call<void>('call', number);
  @override
  Future<void> dial(String number) => _call<void>('dial', number);
  @override
  Future<void> writeSms(String number, String text) =>
      _call<void>('sms', {'number': number, 'text': text});
  @override
  Future<void> writeWhatsApp(String number, String text) =>
      _call<void>('whatsapp', {'number': number, 'text': text});
  @override
  Future<void> directions(String place, String mode) =>
      _call<void>('directions', {'place': place, 'mode': mode});
  @override
  Future<void> navigate(String place, String mode, {bool avoidTolls = false}) =>
      _call<void>('navigate', {
        'place': place,
        'mode': mode,
        'avoidTolls': avoidTolls,
      });
  @override
  Future<void> open(String package) => _call<void>('open', package);
  @override
  Future<void> shareNote(String text) => _call<void>('shareNote', text);
  @override
  Future<void> close() => _call<void>('close');
  @override
  Future<void> remind(
    DateTime at,
    String text, {
    Repeat? repeat,
    String? study,
  }) => _call<void>('remind', {
    'at': at.millisecondsSinceEpoch,
    'text': text,
    'repeat': repeat?.spec,
    'study': study,
  });

  @override
  Future<Reminder?> offered() async =>
      _reminder(await _call<Object?>('offered'));

  @override
  Future<List<Reminder>> reminders() async => [
    for (final item in await _call<List<Object?>>('reminders') ?? const [])
      ?_reminder(item),
  ];

  static Reminder? _reminder(Object? item) => switch (item) {
    {'id': final int id, 'at': final int at, 'text': final String text} =>
      Reminder(
        id,
        DateTime.fromMillisecondsSinceEpoch(at),
        text,
        repeat: switch (item) {
          {'repeat': final String spec} => Repeat.parse(spec),
          _ => null,
        },
        study: switch (item) {
          {'study': final String id} => id,
          _ => null,
        },
      ),
    _ => null,
  };

  @override
  Future<void> forget(int id) => _call<void>('forget', id);
  @override
  Future<void> finish(int id) => _call<void>('done', id);
  @override
  Future<void> snooze(int id) => _call<void>('snooze', id);

  @override
  set onReminder(bool Function(Reminder)? callback) =>
      _channel.setMethodCallHandler(
        callback == null
            ? null
            : (call) async {
                final reminder = _reminder(call.arguments);
                return reminder != null && callback(reminder);
              },
      );
}
