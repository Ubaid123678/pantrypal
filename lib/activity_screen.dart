import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'models.dart';
import 'pantry_screen.dart';
import 'theme.dart';

Future<bool?> recordStock(
  BuildContext context,
  PantryStore store,
  List<PantryItem> items,
  ActivityKind kind,
) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  builder: (context) => StockForm(store: store, items: items, kind: kind),
);

class StockForm extends StatefulWidget {
  const StockForm({
    super.key,
    required this.store,
    required this.items,
    required this.kind,
    this.initialAmounts,
  });
  final List<int>? initialAmounts;
  final PantryStore store;
  final List<PantryItem> items;
  final ActivityKind kind;

  @override
  State<StockForm> createState() => _StockFormState();
}

class _StockFormState extends State<StockForm> {
  final _form = GlobalKey<FormState>();
  late final _quantities = [
    for (final (index, item) in widget.items.indexed)
      TextEditingController(
        text: widget.initialAmounts != null
            ? amountText(widget.initialAmounts![index])
            : widget.items.length == 1
            ? amountText(item.amount)
            : '',
      ),
  ];
  String? _reason;
  String? _fingerprint;
  String? _operationId;
  bool _busy = false;

  @override
  void dispose() {
    for (final controller in _quantities) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !(_form.currentState?.validate() ?? false)) return;
    final changes = [
      for (final (index, item) in widget.items.indexed)
        if (parseAmount(_quantities[index].text, item.unit) case final amount?)
          StockChange(item, amount),
    ];
    if (changes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a quantity to record.')),
      );
      return;
    }
    final fingerprint =
        '$_reason/${changes.map((change) => '${change.item.id}:${change.amount}').join(',')}';
    if (_fingerprint != fingerprint) {
      _fingerprint = fingerprint;
      _operationId = const Uuid().v4();
    }
    setState(() => _busy = true);
    final saved = await saveAction(
      context,
      () => widget.store.recordActivity(
        _operationId!,
        changes,
        widget.kind,
        _reason,
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (saved) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final waste = widget.kind == ActivityKind.wasted;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  waste ? 'Record waste' : 'Record use',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                for (final (index, item) in widget.items.indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: TextFormField(
                      controller: _quantities[index],
                      onChanged: (_) => setState(() {}),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        helperMaxLines: 3,
                        labelText: '${item.name} · ${item.unit.label}',
                        helperText:
                            '${item.location} · ${item.expiryDate ?? "No date"} · ${item.quantity} → ${amountText(item.amount - (parseAmount(_quantities[index].text, item.unit) ?? 0).clamp(0, item.amount))} ${item.unit.label} remaining',
                      ),
                      validator: (value) {
                        if ((value ?? '').trim().isEmpty &&
                            widget.items.length > 1) {
                          return null;
                        }
                        final amount = parseAmount(value ?? '', item.unit);
                        return amount == null || amount > item.amount
                            ? 'Enter an amount up to ${item.quantity}.'
                            : null;
                      },
                    ),
                  ),
                if (waste) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _reason,
                    decoration: const InputDecoration(
                      labelText: 'Reason (optional)',
                    ),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('No reason')),
                      DropdownMenuItem(
                        value: 'Spoiled',
                        child: Text('Spoiled'),
                      ),
                      DropdownMenuItem(
                        value: 'Past date',
                        child: Text('Past date'),
                      ),
                      DropdownMenuItem(value: 'Other', child: Text('Other')),
                    ],
                    onChanged: (value) => setState(() => _reason = value),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _save,
                  child: Text(_busy ? 'Saving…' : 'Confirm'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({
    super.key,
    required this.store,
    required this.localize,
  });
  final PantryStore store;
  final DateTime Function(DateTime) localize;

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  int _days = 7;
  late var _stream = _period();

  Stream<List<ActivityEvent>> _period() {
    final today = widget.localize(DateTime.now());
    final startDay = DateTime.utc(
      today.year,
      today.month,
      today.day - _days + 1,
    );
    // Include all possible local-midnight offsets before filtering by local day.
    return widget.store.watchActivity(
      startDay.subtract(const Duration(days: 1)),
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _stream,
    builder: (context, snapshot) {
      final today = widget.localize(DateTime.now());
      final first = dateKey(
        DateTime.utc(today.year, today.month, today.day - _days + 1),
      );
      final todayKey = dateKey(today);
      final events = (snapshot.data ?? const <ActivityEvent>[]).where((entry) {
        final day = dateKey(widget.localize(entry.occurredAt));
        return day.compareTo(first) >= 0 && day.compareTo(todayKey) <= 0;
      }).toList();
      final wasted = events
          .where((event) => event.kind == ActivityKind.wasted)
          .length;
      final used = events.length - wasted;
      final categories = <String, int>{};
      final totals = <ActivityKind, Map<FoodUnit, int>>{
        ActivityKind.used: {},
        ActivityKind.wasted: {},
      };
      for (final entry in events) {
        if (entry.kind == ActivityKind.wasted) {
          categories.update(
            entry.category,
            (count) => count + 1,
            ifAbsent: () => 1,
          );
        }
        final group = switch (entry.unit) {
          FoodUnit.kilograms => FoodUnit.grams,
          FoodUnit.liters => FoodUnit.milliliters,
          _ => entry.unit,
        };
        final amount = entry.amount * (group == entry.unit ? 1 : 1000);
        totals[entry.kind]!.update(
          group,
          (total) => total + amount,
          ifAbsent: () => amount,
        );
      }
      final ranked = categories.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      return PageBody(
        children: [
          const SectionHeading('Food use and waste'),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 7, label: Text('7 days')),
              ButtonSegment(value: 30, label: Text('30 days')),
            ],
            selected: {_days},
            onSelectionChanged: (value) => setState(() {
              _days = value.single;
              _stream = _period();
            }),
          ),
          const SizedBox(height: 16),
          if (snapshot.hasError)
            const Text('Could not load activity.')
          else if (snapshot.connectionState == ConnectionState.waiting)
            const LinearProgressIndicator()
          else if (events.isEmpty)
            const Card(
              child: ListTile(
                leading: PantryIcon(Icons.insights_outlined),
                title: Text('No activity for this period'),
                subtitle: Text('Record use or waste to see trends here.'),
              ),
            )
          else ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '$used used · $wasted wasted',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: wasted / events.length,
                      minHeight: 8,
                      borderRadius: BorderRadius.circular(8),
                      color: const Color(0xff9c482b),
                      backgroundColor: leafColor,
                      semanticsLabel:
                          '$wasted waste logs out of ${events.length} activity logs',
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '${(100 * wasted / events.length).round()}% of recorded use and waste events were waste.',
                    ),
                  ],
                ),
              ),
            ),
            for (final entry in totals.entries)
              if (entry.value.isNotEmpty)
                ListTile(
                  title: Text(
                    entry.key == ActivityKind.used
                        ? 'Used by unit'
                        : 'Wasted by unit',
                  ),
                  subtitle: Text(
                    entry.value.entries
                        .map(
                          (unit) =>
                              '${amountText(unit.value)} ${unit.key.label}',
                        )
                        .join(' · '),
                  ),
                ),
            if (ranked.isNotEmpty)
              ListTile(
                title: const Text('Most recorded waste'),
                subtitle: Text(
                  ranked
                      .take(3)
                      .map((entry) => '${entry.key} (${entry.value})')
                      .join(' · '),
                ),
              ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (context) => HistoryScreen(
                  store: widget.store,
                  localize: widget.localize,
                ),
              ),
            ),
            icon: const Icon(Icons.history),
            label: const Text('View activity history'),
          ),
        ],
      );
    },
  );
}

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, required this.store, required this.localize});
  final PantryStore store;
  final DateTime Function(DateTime) localize;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  int _limit = 100;
  late var _activity = widget.store.watchActivity(null, limit: _limit);
  ActivityKind? _kind;
  DateTimeRange? _range;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Activity history')),
    body: StreamBuilder(
      stream: _activity,
      builder: (context, snapshot) {
        final rows = <Widget>[];
        String? previous;
        for (final event in snapshot.data ?? const <ActivityEvent>[]) {
          if (_kind != null && event.kind != _kind) continue;
          final date = dateKey(widget.localize(event.occurredAt));
          final range = _range;
          if (range != null &&
              (date.compareTo(dateKey(range.start)) < 0 ||
                  date.compareTo(dateKey(range.end)) > 0)) {
            continue;
          }
          if (previous != date) {
            rows.add(
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  date,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            );
            previous = date;
          }
          rows.add(
            Card(
              child: ListTile(
                leading: PantryIcon(
                  event.kind == ActivityKind.used
                      ? Icons.restaurant_outlined
                      : Icons.delete_outline,
                ),
                title: Text(event.name),
                subtitle: Text(
                  '${event.kind == ActivityKind.used ? 'Used' : 'Wasted'} · ${amountText(event.amount)} ${event.unit.label}${event.reason == null ? '' : ' · ${event.reason}'}',
                ),
              ),
            ),
          );
        }
        return PageBody(
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final kind in [null, ...ActivityKind.values])
                  FilterChip(
                    label: Text(
                      kind == null
                          ? 'All'
                          : (kind == ActivityKind.used ? 'Used' : 'Wasted'),
                    ),
                    selected: _kind == kind,
                    onSelected: (_) => setState(() => _kind = kind),
                  ),
              ],
            ),
            OutlinedButton(
              onPressed: () async {
                final range = await showDateRangePicker(
                  context: context,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                  initialDateRange: _range,
                );
                if (mounted && range != null) setState(() => _range = range);
              },
              child: Text(
                _range == null
                    ? 'Filter by date'
                    : '${dateKey(_range!.start)} – ${dateKey(_range!.end)}',
              ),
            ),
            if (_range != null)
              TextButton(
                onPressed: () => setState(() => _range = null),
                child: const Text('Clear dates'),
              ),
            if (snapshot.hasError)
              const Text('Could not load history.')
            else if (!snapshot.hasData)
              const LinearProgressIndicator()
            else if (rows.isEmpty)
              const Text('No activity matches these filters.')
            else
              ...rows,
            if ((snapshot.data?.length ?? 0) >= _limit)
              OutlinedButton(
                onPressed: () => setState(() {
                  _limit += 100;
                  _activity = widget.store.watchActivity(null, limit: _limit);
                }),
                child: const Text('Load older activity'),
              ),
          ],
        );
      },
    ),
  );
}
