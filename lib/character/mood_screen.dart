import 'package:material_ui/material_ui.dart';

import 'yako_mood.dart';
import 'yako_view.dart';

/// Yako'nun bütün hallerini tek tek gösterir.
class MoodScreen extends StatefulWidget {
  const MoodScreen({super.key});

  @override
  State<MoodScreen> createState() => _MoodScreenState();
}

class _MoodScreenState extends State<MoodScreen> {
  YakoMood _mood = YakoMood.idle;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Yako\'nun halleri')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: YakoView(mood: _mood, talking: _mood == YakoMood.speaking),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final mood in YakoMood.values)
                  ChoiceChip(
                    label: Text(mood.label),
                    selected: mood == _mood,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _mood = mood),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
