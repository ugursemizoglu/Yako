import 'package:material_ui/material_ui.dart';

import 'ai/chat_provider.dart';
import 'ai/gemini_provider.dart';
import 'ai/local_model.dart';
import 'backup/backup.dart';
import 'backup/files.dart';
import 'lesson/lesson.dart';
import 'lesson/lesson_store.dart';
import 'lesson/producer.dart';
import 'library/files.dart';
import 'library/library.dart';
import 'lists/lists.dart';
import 'notes/notes.dart';
import 'notes/store.dart';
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
  final PhoneActions _phone = AndroidPhone();
  final _notes = Notes(AndroidStore());
  final _lists = Lists(AndroidStore());
  final _memory = Notes.memory(AndroidStore());
  final _words = LessonStore(AndroidStore());
  final _voice = AndroidVoice();
  final LocalModel _model = AndroidLocalModel();
  late final _planner = TaskPlanner(
    _phone,
    notes: _notes,
    lists: _lists,
    memory: _memory,
  );
  late final _lessons = Lessons(
    voice: _voice,
    planner: _planner,
    store: _words,
    library: Library(AndroidLibraryFiles(), AndroidStore()),
    openChat: () async {
      final gemini = await _openGemini();
      final status = await _model.status();
      return status.state == ModelState.ready && status.use
          ? LocalProvider(_model, gemini)
          : gemini;
    },
    closeChat: _model.close,
    producer: Producer(() async {
      final key = await _keyStore.read();
      // Otuz cümlelik cevap sohbetten uzun sürer.
      return key == null
          ? null
          : GeminiProvider(
              apiKey: key,
              timeout: const Duration(seconds: 40),
              maxTokens: 6000,
            );
    }),
  );
  Future<ChatProvider?> _openGemini() async {
    final key = await _keyStore.read();
    return key == null ? null : GeminiProvider(apiKey: key);
  }

  late final _backup = Backup(
    phone: _phone,
    notes: _notes,
    lists: _lists,
    memory: _memory,
    words: _words,
    files: AndroidFiles(),
  );
  late final _controller = TalkController(
    voice: AndroidVoice(),
    planner: TaskPlanner(_phone, notes: _notes, lists: _lists, memory: _memory),
    openProvider: _openGemini,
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
        backup: _backup,
        lessons: _lessons,
        model: _model,
      ),
    );
  }
}
