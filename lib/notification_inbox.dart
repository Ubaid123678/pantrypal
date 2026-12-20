import 'package:material_ui/material_ui.dart';

import 'models.dart';
import 'pantry_screen.dart';
import 'theme.dart';

List<PantryItem> dueItems(
  List<PantryItem> items,
  DateTime today,
  int leadDays,
) => orderInventory(
  items.where(
    (i) =>
        i.active &&
        i.expiryDate != null &&
        daysUntilExpiry(i.expiryDate, today)! <= leadDays,
  ),
);

class NotificationInbox extends StatefulWidget {
  const NotificationInbox({
    super.key,
    required this.store,
    required this.onShopping,
  });
  final PantryStore store;
  final VoidCallback onShopping;
  @override
  State<NotificationInbox> createState() => _InboxState();
}

class _InboxState extends State<NotificationInbox> {
  late final inventory = widget.store.watchInventory();
  late final preferences = widget.store.watchPreferences();
  late final shopping = widget.store.watchShopping();
  late final events = widget.store.watchActivity(null, limit: 100);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Notifications')),
    body: StreamBuilder(
      stream: preferences,
      builder: (context, p) {
        final prefs = p.data ?? const PantryPreferences();
        final today = pantryTime(prefs.timeZone, DateTime.now());
        return StreamBuilder(
          stream: inventory,
          builder: (context, i) {
            final due = dueItems(i.data ?? [], today, prefs.leadDays);
            return StreamBuilder(
              stream: shopping,
              builder: (context, s) {
                final pending = (s.data ?? <ShoppingItem>[])
                    .where((e) => !e.checked)
                    .toList();
                return StreamBuilder(
                  stream: events,
                  builder: (context, a) {
                    final recent = a.data ?? <ActivityEvent>[];
                    final loading = [
                      i,
                      s,
                      a,
                      p,
                    ].any((v) => !v.hasData && !v.hasError);
                    final failed = [i, s, a, p].any((v) => v.hasError);
                    return PageBody(
                      children: [
                        Card(
                          color: leafColor,
                          child: ListTile(
                            leading: const PantryIcon(
                              Icons.notifications_active_outlined,
                            ),
                            title: Text(
                              '${due.length} expiry alerts · ${pending.length} to buy',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            subtitle: Text(
                              'Past dates and the next ${prefs.leadDays} days · ${dateKey(today)}',
                            ),
                          ),
                        ),
                        if (loading) const LinearProgressIndicator(),
                        if (failed)
                          const Text(
                            'Some updates could not load. Check your connection.',
                          ),
                        if (!loading &&
                            !failed &&
                            due.isEmpty &&
                            pending.isEmpty &&
                            recent.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 36),
                            child: Center(child: Text('You’re all caught up.')),
                          ),
                        if (due.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          const SectionHeading('Expiry alerts'),
                          for (final item in due) _alert(context, item, today),
                        ],
                        if (pending.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          const SectionHeading('Shopping'),
                          Card(
                            child: ListTile(
                              leading: const PantryIcon(
                                Icons.shopping_basket_outlined,
                              ),
                              title: Text(
                                '${pending.length} left on your list',
                              ),
                              subtitle: Text(
                                pending.map((e) => e.name).join(', '),
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () {
                                Navigator.pop(context);
                                widget.onShopping();
                              },
                            ),
                          ),
                        ],
                        if (recent.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          const SectionHeading('Recent activity'),
                          for (final event in recent)
                            Card(
                              child: ListTile(
                                leading: PantryIcon(
                                  event.kind == ActivityKind.used
                                      ? Icons.restaurant_menu
                                      : Icons.delete_outline,
                                ),
                                title: Text(
                                  '${event.kind == ActivityKind.used ? 'Used' : 'Wasted'} · ${event.name}',
                                ),
                                subtitle: Text(
                                  '${amountText(event.amount)} ${event.unit.label} · ${dateKey(pantryTime(prefs.timeZone, event.occurredAt))} · ${TimeOfDay.fromDateTime(pantryTime(prefs.timeZone, event.occurredAt)).format(context)}${event.reason == null ? '' : '\n${event.reason}'}',
                                ),
                              ),
                            ),
                        ],
                      ],
                    );
                  },
                );
              },
            );
          },
        );
      },
    ),
  );
  Widget _alert(BuildContext context, PantryItem item, DateTime today) {
    final n = daysUntilExpiry(item.expiryDate, today)!;
    final label = n < 0
        ? 'Expired'
        : n == 0
        ? 'Expires today'
        : n == 1
        ? 'Expires tomorrow'
        : 'Expires in $n days';
    return Card(
      child: ListTile(
        leading: Icon(
          n < 0 ? Icons.warning_amber_rounded : Icons.schedule,
          color: n < 0 ? Theme.of(context).colorScheme.error : gardenColor,
        ),
        title: Text('${item.name} · $label'),
        subtitle: Text(
          '${item.quantity} · ${item.location}\n${item.expiryDate}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openItem(context, widget.store, item, today),
      ),
    );
  }
}
