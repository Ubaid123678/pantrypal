import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'activity_screen.dart';
import 'notification_inbox.dart';
import 'grocery_map.dart';
import 'models.dart';
import 'notifications.dart';
import 'settings_screen.dart';
import 'profile_photo.dart';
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
    this.displayName,
    this.local = false,
    this.profileUid,
    this.signOut,
    this.notifications,
    this.deleteAccount,
  });

  final PantryStore store;
  final Future<void> Function()? prepare;
  final String? email;
  final String? displayName;
  final bool local;
  final String? profileUid;
  final Future<void> Function()? signOut;
  final NotificationSession Function()? notifications;
  final Future<void> Function(String password)? deleteAccount;

  @override
  State<PantryShell> createState() => _PantryShellState();
}

class _PantryShellState extends State<PantryShell> {
  int _tab = 0;
  ProfilePhoto? _photo;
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
    if (widget.profileUid case final uid?) _photo = ProfilePhoto(uid);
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
              _inbox();
            },
            foreground: () {
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: const Text('Check what needs using soon.'),
                  action: SnackBarAction(
                    label: 'View alerts',
                    onPressed: () {
                      Navigator.of(context).popUntil((route) => route.isFirst);
                      _inbox();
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
    _photo?.dispose();
    super.dispose();
  }

  void _openSettings(PantryPreferences preferences) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) => SettingsScreen(
          photo: _photo,
          store: widget.store,
          current: preferences,
          email: widget.email,
          displayName: widget.displayName,
          local: widget.local || widget.email == null,
          notifications: _notifications,
          signOut: widget.signOut == null ? null : _signOut,
          deleteAccount: widget.deleteAccount,
        ),
      ),
    );
  }

  void _inbox() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NotificationInbox(
          store: widget.store,
          onShopping: () {
            if (mounted) setState(() => _tab = 3);
          },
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
                Text(
                  ready.error is PantryFailure
                      ? (ready.error as PantryFailure).message
                      : 'Could not open your pantry. Check your connection and retry.',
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
    final due = dueItems(items, today, preferences.leadDays);
    final inStock = items
        .where(
          (item) =>
              expiryStatus(item.expiryDate, today) != ExpiryStatus.expired,
        )
        .length;

    return Scaffold(
      appBar: AppBar(
        title: _tab == 0 ? const PantryBrand() : Text(labels[_tab]),
        actions: [
          if (_tab == 0)
            IconButton(
              tooltip: 'Notifications',
              onPressed: _inbox,
              icon: Badge.count(
                count: due.length,
                isLabelVisible: due.isNotEmpty,
                child: const Icon(Icons.notifications_outlined),
              ),
            ),
          if (_tab == 0)
            IconButton(
              tooltip: 'Settings',
              icon: _photo == null
                  ? const Icon(Icons.account_circle_outlined)
                  : Avatar(photo: _photo!, name: widget.displayName),
              onPressed: () => _openSettings(preferences),
            ),
        ],
      ),
      bottomSheet: inventory.hasData && widget.store.inventoryFromCache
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
                bottomPadding: 92,
                children: [
                  HomeIntro(
                    inStock: inStock,
                    soon: soon.length,
                    displayName: widget.displayName,
                  ),
                  if (due.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Card(
                      color: leafColor,
                      child: ListTile(
                        leading: const Icon(
                          Icons.notifications_active_outlined,
                          color: gardenColor,
                        ),
                        title: Text(
                          '${due.length} expiry ${due.length == 1 ? 'alert' : 'alerts'}',
                        ),
                        subtitle: Text(
                          due.map((e) => e.name).join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _inbox,
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      'Use soon',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    trailing: soon.isEmpty
                        ? null
                        : TextButton(
                            onPressed: () => _showPantry('Use soon'),
                            child: const Text('View all'),
                          ),
                  ),
                  if (soon.isEmpty)
                    Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          backgroundColor: leafColor,
                          foregroundColor: gardenColor,
                          child: Icon(Icons.eco_outlined),
                        ),
                        title: Text(
                          items.isEmpty
                              ? 'Your pantry is empty'
                              : 'You’re all caught up',
                        ),
                        subtitle: Text(
                          items.isEmpty
                              ? 'Add your first grocery item to track its expiry.'
                              : 'No items are due in the next three days.',
                        ),
                      ),
                    ),
                  for (final item in soon.take(4)) ...[
                    const SizedBox(height: 8),
                    PantryRow(
                      item: item,
                      today: today,
                      onTap: () => openItem(context, widget.store, item, today),
                    ),
                  ],
                  const SizedBox(height: 16),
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
              ),
              _ => const SizedBox.shrink(),
            },
      floatingActionButton: _tab == 3
          ? FloatingActionButton.extended(
              tooltip: "Grocery map",
              icon: const Icon(Icons.map_outlined),
              label: const Text("Map"),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const GroceryMap()),
              ),
            )
          : _tab < 2 && inventory.hasData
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
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.inventory_2_outlined),
            selectedIcon: Icon(Icons.inventory_2),
            label: 'Pantry',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_menu),
            label: 'Recipes',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            selectedIcon: Icon(Icons.shopping_basket),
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
  const HomeIntro({
    super.key,
    required this.inStock,
    required this.soon,
    this.displayName,
  });
  final int inStock;
  final int soon;
  final String? displayName;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (displayName case final name? when name.trim().isNotEmpty) ...[
        Text(
          'Hello, $name',
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(color: gardenColor),
        ),
        const SizedBox(height: 6),
      ],
      Semantics(
        header: true,
        child: Text(
          'What needs using?',
          style: Theme.of(context).textTheme.displaySmall,
        ),
      ),
      const SizedBox(height: 16),
      const PantryArtwork(asset: 'assets/pantry-harvest.jpg', height: 156),
      const SizedBox(height: 14),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _HomeCount(
              count: inStock,
              label: 'In stock',
              icon: Icons.inventory_2_outlined,
              background: leafColor,
              foreground: gardenColor,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _HomeCount(
              count: soon,
              label: 'Due soon',
              icon: Icons.schedule_outlined,
              background: const Color(0xffffe9bd),
              foreground: const Color(0xff694200),
            ),
          ),
        ],
      ),
    ],
  );
}

class _HomeCount extends StatelessWidget {
  const _HomeCount({
    required this.count,
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
  });

  final int count;
  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Semantics(
        label: '$count $label',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: foreground, size: 20),
            const SizedBox(height: 7),
            Text(
              '$count',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(color: foreground),
            ),
            Text(label, style: TextStyle(color: foreground)),
          ],
        ),
      ),
    ),
  );
}
