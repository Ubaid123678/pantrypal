import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'activity_screen.dart';
import 'models.dart';
import 'notifications.dart';
import 'settings_screen.dart';
import 'recipes_screen.dart';
import 'pantry_screen.dart';
import 'theme.dart';
import 'shopping_screen.dart';

class PantryShell extends StatefulWidget {
  const PantryShell({
    super.key,
    required this.store,
    this.prepare,
    this.email,
    this.local = false,
    this.signOut,
    this.notifications,
    this.deleteAccount,
  });

  final PantryStore store;
  final Future<void> Function()? prepare;
  final String? email;
  final bool local;
  final Future<void> Function()? signOut;
  final NotificationSession Function()? notifications;
  final Future<void> Function(String password)? deleteAccount;

  @override
  State<PantryShell> createState() => _PantryShellState();
}

class _PantryShellState extends State<PantryShell> {
  int _tab = 0;
  int _recipeVersion = 0;
  Set<String> _recipeSelection = {};
  String _pantryFilter = 'All';
  int _filterVersion = 0;
  late Future<void> _ready = _prepare();
  late final _inventory = widget.store.watchInventory();
  late final _shopping = widget.store.watchShopping();
  late final _preferences = widget.store.watchPreferences();
  late final _notifications = widget.notifications?.call();
  late final _lifecycle = AppLifecycleListener(onResume: _resume);
  Timer? _clock;
  bool _notificationsStarted = false;

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _resume() {
    if (mounted) setState(() {});
    if (_notificationsStarted) unawaited(_notifications?.refresh());
  }

  Future<void> _prepare() async {
    await widget.prepare?.call();
    if (_notificationsStarted || !mounted || _notifications == null) return;
    _notificationsStarted = true;
    unawaited(
      _notifications
          .start(
            open: () {
              if (!mounted) return;
              Navigator.of(context).popUntil((route) => route.isFirst);
              _showPantry('Reminder window');
            },
            foreground: () {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Text('Check what needs using soon.'),
                  action: SnackBarAction(
                    label: 'View pantry',
                    onPressed: () {
                      Navigator.of(context).popUntil((route) => route.isFirst);
                      _showPantry('Reminder window');
                    },
                  ),
                ),
              );
            },
          )
          .catchError((Object error) {
            debugPrint(
              'PantryPal notification startup failed: ${error.runtimeType}',
            );
          }),
    );
  }

  Future<void> _signOut() async {
    try {
      await _notifications?.unregister();
    } catch (_) {
      // The next verified sign-in replaces any stale device binding.
    }
    await widget.signOut?.call();
  }

  @override
  void dispose() {
    _clock?.cancel();
    _lifecycle.dispose();
    _notifications?.dispose();
    super.dispose();
  }

  void _openSettings(PantryPreferences preferences) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => SettingsScreen(
          store: widget.store,
          current: preferences,
          email: widget.email,
          local: widget.local || widget.email == null,
          notifications: _notifications,
          signOut: widget.signOut == null ? null : _signOut,
          deleteAccount: widget.deleteAccount,
        ),
      ),
    );
  }

  void _showPantry([String filter = 'All']) {
    setState(() {
      _pantryFilter = filter;
      _filterVersion++;
      _tab = 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _ready,
      builder: (context, ready) {
        if (ready.hasError) {
          return Scaffold(
            appBar: AppBar(title: const Text('PantryPal')),
            body: PageBody(
              children: [
                const Text(
                  'Could not open your pantry. Check your connection and retry.',
                ),
                FilledButton(
                  onPressed: () => setState(() {
                    _ready = _prepare();
                  }),
                  child: const Text('Retry'),
                ),
                if (widget.signOut != null)
                  TextButton(
                    onPressed: _signOut,
                    child: const Text('Sign out'),
                  ),
              ],
            ),
          );
        }
        if (ready.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return StreamBuilder<List<PantryItem>>(
          stream: _inventory,
          builder: (context, inventory) => StreamBuilder(
            stream: _preferences,
            builder: (context, preferences) => _buildShell(
              context,
              inventory,
              preferences.data ?? const PantryPreferences(),
            ),
          ),
        );
      },
    );
  }

  Widget _buildShell(
    BuildContext context,
    AsyncSnapshot<List<PantryItem>> inventory,
    PantryPreferences preferences,
  ) {
    const labels = ['Home', 'Pantry', 'Recipes', 'Shopping', 'Insights'];
    final items = inventory.data ?? const <PantryItem>[];
    DateTime localize(DateTime date) => pantryTime(preferences.timeZone, date);
    final today = localize(DateTime.now());
    final soon = items.where((item) {
      final status = expiryStatus(item.expiryDate, today);
      return status == ExpiryStatus.soon || status == ExpiryStatus.today;
    }).toList();
    final inStock = items
        .where(
          (item) =>
              expiryStatus(item.expiryDate, today) != ExpiryStatus.expired,
        )
        .length;

    return Scaffold(
      appBar: AppBar(
        title: Text(_tab == 0 ? 'PantryPal' : labels[_tab]),
        actions: [
          if (_tab == 0)
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.account_circle_outlined),
              onPressed: () => _openSettings(preferences),
            ),
        ],
      ),
      bottomSheet:
          _tab < 2 && inventory.hasData && widget.store.inventoryFromCache
          ? const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Showing saved pantry data while syncing.'),
            )
          : null,
      body: _tab < 2 && inventory.hasError
          ? const PageBody(
              children: [Text('Pantry could not load. Check your connection.')],
            )
          : _tab < 2 && !inventory.hasData
          ? const Center(child: CircularProgressIndicator())
          : switch (_tab) {
              0 => PageBody(
                children: [
                  HomeIntro(inStock: inStock, soon: soon.length),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _recipeSelection = soon
                          .take(12)
                          .map((item) => item.id)
                          .toSet();
                      _recipeVersion++;
                      _tab = 2;
                    }),
                    icon: const Icon(Icons.restaurant_menu),
                    label: const Text('Find recipes'),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Use soon',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (soon.isNotEmpty)
                        TextButton(
                          onPressed: () => _showPantry('Use soon'),
                          child: const Text('View all'),
                        ),
                    ],
                  ),
                  if (items.isEmpty)
                    const Text(
                      'Add your first grocery item to start tracking your pantry.',
                    ),
                  if (items.isNotEmpty && soon.isEmpty)
                    const Text('No items are due in the next three days.'),
                  for (final item in soon.take(4)) ...[
                    const SizedBox(height: 8),
                    PantryRow(
                      item: item,
                      today: today,
                      onTap: () => openItem(context, widget.store, item, today),
                    ),
                  ],
                ],
              ),
              1 => PantryScreen(
                key: ValueKey(_filterVersion),
                items: items,
                store: widget.store,
                today: today,
                initialFilter: _pantryFilter,
                reminderDays: preferences.leadDays,
              ),
              3 => ShoppingScreen(store: widget.store, stream: _shopping),
              4 => InsightsScreen(store: widget.store, localize: localize),
              2 => RecipesScreen(
                key: ValueKey(_recipeVersion),
                store: widget.store,
                items: items,
                today: today,
                preselect: _recipeSelection,
                local: widget.local || widget.email == null,
              ),
              _ => const SizedBox.shrink(),
            },
      floatingActionButton: _tab < 2 && inventory.hasData
          ? FloatingActionButton.extended(
              onPressed: () => openItemForm(context, widget.store),
              icon: const Icon(Icons.add),
              label: const Text('Add item'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) =>
            index == 1 ? _showPantry() : setState(() => _tab = index),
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
  const HomeIntro({super.key, required this.inStock, required this.soon});
  final int inStock;
  final int soon;

  @override
  Widget build(BuildContext context) => DecoratedBox(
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
          const SizedBox(height: 12),
          Text(
            '$inStock in stock  ·  $soon use soon',
            style: const TextStyle(color: Color(0xffd3edcc)),
          ),
        ],
      ),
    ),
  );
}
