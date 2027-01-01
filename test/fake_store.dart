import 'package:yako/notes/store.dart';

class FakeStore implements Store {
  final files = <String, String>{};

  @override
  Future<String?> read(String name) async => files[name];
  @override
  Future<void> write(String name, String text) async => files[name] = text;
}
