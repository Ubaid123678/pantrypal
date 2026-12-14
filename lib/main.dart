import 'package:material_ui/material_ui.dart';

import 'shell.dart';
import 'theme.dart';

void main() => runApp(const PantryPalApp());

class PantryPalApp extends StatelessWidget {
  const PantryPalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PantryPal',
      debugShowCheckedModeBanner: false,
      theme: pantryTheme(),
      home: const PantryShell(),
    );
  }
}
