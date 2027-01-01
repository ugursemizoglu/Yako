import 'package:yako/tasks/phone.dart';
import 'package:yako/tasks/repeat.dart';

class FakePhone implements PhoneActions {
  final done = <String>[];
  final denied = <Permit>{};
  bool unlocks = true;
  bool isLocked = false;
  List<Entry> people = const [
    Entry('Ayşe Yılmaz', '0532 111 22 33'),
    Entry('Ayşe Kaya', '+90 533 444 55 66'),
    Entry('Anne', '0535 000 00 00'),
  ];
  List<Reminder> waiting = [];

  /// İş sırasında ekranın gizlenmesi gibi yan etkiler.
  void Function()? onRun;

  Future<void> _do(String what) async {
    done.add(what);
    onRun?.call();
  }

  @override
  Future<bool> locked() async => isLocked;
  @override
  Future<bool> unlock() async => unlocks;
  @override
  Future<bool> allow(Permit permit) async => !denied.contains(permit);
  @override
  Future<List<Entry>> contacts() async => people;
  @override
  Future<List<Entry>> apps() async => const [
    Entry('YouTube', 'yt'),
    Entry('YouTube Music', 'ytm'),
    Entry('Google', 'g'),
    Entry('Google Haritalar', 'maps'),
  ];
  @override
  Future<void> setAlarm(int hour, int minute, String note, List<int> days) =>
      _do('alarm $hour:$minute $days');
  @override
  Future<void> addEvent(
    String title,
    DateTime start,
    DateTime end,
    String place,
  ) => _do('takvim $title $start $end');
  @override
  Future<void> call(String number) => _do('ara $number');
  @override
  Future<void> dial(String number) => _do('çevir $number');
  @override
  Future<void> writeSms(String number, String text) => _do('sms $number $text');
  @override
  Future<void> writeWhatsApp(String number, String text) =>
      _do('wa $number $text');
  @override
  Future<void> directions(String place, String mode) => _do('yol $place $mode');
  @override
  Future<void> navigate(String place, String mode, {bool avoidTolls = false}) =>
      _do('git $place $mode${avoidTolls ? ' ücretsiz' : ''}');
  @override
  Future<void> open(String package) => _do('aç $package');
  @override
  Future<void> shareNote(String text) => _do('paylaş $text');
  @override
  Future<void> close() => _do('kapat');
  @override
  Future<void> remind(
    DateTime at,
    String text, {
    Repeat? repeat,
    String? study,
  }) => _do(
    'hatırlat $at $text${repeat == null ? '' : ' ${repeat.spec}'}'
    '${study == null ? '' : ' ders:$study'}',
  );

  /// Bildirimden başlatılan ders.
  Reminder? offer;
  @override
  Future<Reminder?> offered() async {
    final taken = offer;
    offer = null;
    return taken;
  }

  @override
  Future<List<Reminder>> reminders() async => waiting;
  @override
  Future<void> forget(int id) => _do('sil $id');
  @override
  Future<void> finish(int id) => _do('tamam $id');
  @override
  Future<void> snooze(int id) => _do('ertele $id');
  @override
  bool Function(Reminder)? onReminder;
}
