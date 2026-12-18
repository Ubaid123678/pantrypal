import 'package:material_ui/material_ui.dart';

const canvasColor = Color(0xfffaf7ef);
const inkColor = Color(0xff19271f);
const gardenColor = Color(0xff235b3d);
const leafColor = Color(0xffe4eedf);
const lineColor = Color(0xffdce3d8);
const mutedInkColor = Color(0xff4f6055);

ThemeData pantryTheme() {
  final colors = ColorScheme.fromSeed(
    seedColor: gardenColor,
  ).copyWith(primary: gardenColor, surface: canvasColor, onSurface: inkColor);

  final theme = ThemeData(
    useMaterial3: true,
    colorScheme: colors,
    scaffoldBackgroundColor: canvasColor,
    appBarTheme: const AppBarTheme(
      backgroundColor: canvasColor,
      foregroundColor: inkColor,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(
        color: inkColor,
        fontSize: 23,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: leafColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 72,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        side: const BorderSide(color: gardenColor),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: canvasColor,
      showDragHandle: true,
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: gardenColor,
      foregroundColor: Colors.white,
    ),
    cardTheme: const CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
        side: BorderSide(color: lineColor),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: lineColor),
      ),
      prefixIconColor: mutedInkColor,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
  );
  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      displaySmall: theme.textTheme.displaySmall?.copyWith(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.4,
      ),
      headlineSmall: theme.textTheme.headlineSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      titleLarge: theme.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
    ),
  );
}

class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.children,
    this.bottomPadding = 28,
    this.maxWidth = 640,
  });

  final List<Widget> children;
  final double bottomPadding;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(20, 12, 20, bottomPadding),
            children: children,
          ),
        ),
      ),
    );
  }
}

class PantryBrand extends StatelessWidget {
  const PantryBrand({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.asset(
          'assets/pantrypal-mark.png',
          width: 34,
          height: 34,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
        ),
      ),
      const SizedBox(width: 10),
      const Flexible(child: Text('PantryPal', overflow: TextOverflow.ellipsis)),
    ],
  );
}

class PantryArtwork extends StatelessWidget {
  const PantryArtwork({super.key, required this.asset, required this.height});

  final String asset;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(24),
    child: Image.asset(
      asset,
      height: height,
      width: double.infinity,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
    ),
  );
}

class PantryIcon extends StatelessWidget {
  const PantryIcon(this.icon, {super.key, this.size = 42});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: leafColor,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(icon, color: gardenColor, size: size * .49),
    ),
  );
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {super.key, this.description});

  final String title;
  final String? description;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (description case final text?) ...[
          const SizedBox(height: 5),
          Text(text, style: const TextStyle(color: mutedInkColor)),
        ],
      ],
    ),
  );
}
