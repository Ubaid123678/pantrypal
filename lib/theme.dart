import 'package:material_ui/material_ui.dart';

const canvasColor = Color(0xfffaf7ef);
const inkColor = Color(0xff19271f);
const gardenColor = Color(0xff235b3d);

ThemeData pantryTheme() {
  final colors = ColorScheme.fromSeed(
    seedColor: gardenColor,
  ).copyWith(primary: gardenColor, surface: canvasColor, onSurface: inkColor);

  return ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: canvasColor,
    appBarTheme: const AppBarTheme(backgroundColor: canvasColor),
    cardTheme: const CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}

class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: children,
      ),
    );
  }
}
