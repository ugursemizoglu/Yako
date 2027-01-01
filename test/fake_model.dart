import 'package:yako/ai/local_model.dart';

class FakeModel implements LocalModel {
  ModelStatus now = const ModelStatus(ModelState.none);
  final done = <String>[];
  Future<String> Function() answer = () async => '[talk] yerel';
  final asked = <List<String>>[];

  @override
  Future<ModelStatus> status() async => now;
  @override
  Future<ModelStatus> download() async =>
      now = const ModelStatus(ModelState.ready);
  @override
  Future<ModelStatus> delete() async =>
      now = const ModelStatus(ModelState.none);
  @override
  Future<ModelStatus> use(bool on) async =>
      now = ModelStatus(now.state, use: on);
  @override
  Future<void> warm() async => done.add('warm');
  @override
  Future<String> reply(String system, List<String> messages) {
    asked.add(messages);
    return answer();
  }

  @override
  Future<void> cancel() async => done.add('cancel');
  @override
  Future<void> close() async => done.add('close');
}
