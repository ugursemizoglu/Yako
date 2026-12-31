import 'package:material_ui/material_ui.dart';

import 'ai/gemini_provider.dart';
import 'settings/key_store.dart';
import 'talk/talk_controller.dart';
import 'talk/talk_screen.dart';
import 'tasks/phone.dart';
import 'tasks/task_planner.dart';
import 'voice/voice.dart';
import 'wake/wake.dart';

void main() => runApp(const YakoApp());

class YakoApp extends StatefulWidget {
  const YakoApp({super.key});

  @override
  State<YakoApp> createState() => _YakoAppState();
}

class _YakoAppState extends State<YakoApp> {
  final KeyStore _keyStore = SecureKeyStore();
  late final _controller = TalkController(
    voice: AndroidVoice(),
    planner: TaskPlanner(AndroidPhone()),
    openProvider: () async {
      final key = await _keyStore.read();
      return key == null ? null : GeminiProvider(apiKey: key);
    },
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const sea = Color(0xFF061A2E);
    return MaterialApp(
      title: 'Yako',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1FA3BF),
          brightness: Brightness.dark,
          surface: sea,
        ),
        scaffoldBackgroundColor: sea,
      ),
      home: TalkScreen(
        controller: _controller,
        keyStore: _keyStore,
        wake: AndroidWake(),
      ),
    );
  }
}
