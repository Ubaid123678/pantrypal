import 'package:material_ui/material_ui.dart';

import 'theme.dart';

class PantryShell extends StatefulWidget {
  const PantryShell({super.key});

  @override
  State<PantryShell> createState() => _PantryShellState();
}

class _PantryShellState extends State<PantryShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    const labels = ['Home', 'Pantry', 'Recipes', 'Shopping', 'Insights'];
    return Scaffold(
      appBar: AppBar(title: Text(_tab == 0 ? 'PantryPal' : labels[_tab])),
      body: _tab == 0
          ? const PageBody(children: [HomeIntro()])
          : const SizedBox.shrink(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            label: 'Pantry',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_menu),
            label: 'Recipes',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            label: 'Shopping',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            label: 'Insights',
          ),
        ],
      ),
    );
  }
}

class HomeIntro extends StatelessWidget {
  const HomeIntro({super.key});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: gardenColor,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.eco_outlined, color: Color(0xffd3edcc), size: 30),
            const SizedBox(height: 16),
            Text(
              'What needs using?',
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}
