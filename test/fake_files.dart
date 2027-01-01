import 'package:yako/backup/files.dart';

class FakeFiles implements UserFiles {
  String? name;

  /// Kaydedilen veya açılacak dosyanın içi; null ise kullanıcı vazgeçer.
  String? saved = '';
  void Function()? onPick;

  @override
  Future<bool> save(String name, String text) async {
    onPick?.call();
    if (saved == null) return false;
    this.name = name;
    saved = text;
    return true;
  }

  @override
  Future<String?> open() async {
    onPick?.call();
    return saved;
  }
}
