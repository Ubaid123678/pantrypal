import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import 'activity_screen.dart';
import 'kitchen_ai.dart';
import 'local_store.dart';
import 'models.dart';
import 'pantry_screen.dart';
import 'recipes_screen.dart';
import 'recipe_models.dart';
import 'theme.dart';

Future<void> openKitchen(
  BuildContext context,
  PantryStore store, {
  Set<String>? selection,
  bool generate = false,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) =>
        KitchenChat(store: store, selection: selection, generate: generate),
  ),
);

class KitchenChat extends StatefulWidget {
  const KitchenChat({
    super.key,
    required this.store,
    this.selection,
    this.generate = false,
  });
  final PantryStore store;
  final Set<String>? selection;
  final bool generate;
  @override
  State<KitchenChat> createState() => _KitchenChatState();
}

class _KitchenChatState extends State<KitchenChat> {
  late final inventory = widget.store.watchInventory();
  List<PantryItem> visibleStock = const [];
  String? retry;
  final scroll = ScrollController();
  final input = TextEditingController();
  final messages = <({String role, KitchenReply reply})>[];
  final history = <String>[];
  late Set<String>? selected = widget.selection?.toSet();
  bool busy = false, consent = false;
  int servings = 2, minutes = 30;
  String threadId = const Uuid().v4();
  bool restored = false;
  LocalStore? get archive =>
      widget.store is LocalStore ? widget.store as LocalStore : null;

  Future<void> _saveChat() async {
    final store = archive;
    if (store == null) return;
    final record = <String, dynamic>{
      'id': threadId,
      'date': DateTime.now().toIso8601String(),
      'context': history.toList(),
      'messages': [
        for (final m in messages.take(40))
          if (m.role != 'You' || safeKitchenText(m.reply.text))
            {
              'role': m.role,
              'text': m.reply.text,
              'recipes': [
                for (final recipe in m.reply.recipes) recipe.toJson(),
              ],
            },
      ],
    };
    try {
      final saved = await store.readChats();
      saved.removeWhere((c) => c['id'] == record['id']);
      await store.writeChats([record, ...saved]);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save chat on this device.')),
        );
      }
    }
  }

  void _newChat() {
    input.clear();
    setState(() {
      threadId = const Uuid().v4();
      restored = false;
      messages.clear();
      history.clear();
      retry = null;
    });
  }

  Future<void> _openHistory() async {
    final store = archive;
    if (store == null) return;
    try {
      final chats = await store.readChats();
      if (!mounted) return;
      final chosen = await showModalBottomSheet<Json>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(ctx).height * .64,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    'Chat history',
                    style: Theme.of(ctx).textTheme.headlineSmall,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 6, 20, 12),
                  child: Text('Your 15 most recent chats on this device.'),
                ),
                Expanded(
                  child: chats.isEmpty
                      ? const Center(
                          child: Text('Your conversations will appear here.'),
                        )
                      : ListView.builder(
                          itemCount: chats.length,
                          itemBuilder: (ctx, index) {
                            final chat = chats[index];
                            final turns = (chat['messages'] as List)
                                .cast<Json>();
                            final prompt = turns.reversed
                                .where((t) => t['role'] == 'You')
                                .firstOrNull;
                            final date = DateTime.parse(chat['date'] as String);
                            return ListTile(
                              leading: const PantryIcon(
                                Icons.chat_bubble_outline,
                              ),
                              title: Text(
                                prompt?['text'] as String? ??
                                    'Pantry conversation',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${dateKey(date)} · ${TimeOfDay.fromDateTime(date).format(ctx)}',
                              ),
                              trailing: IconButton(
                                tooltip: 'Delete chat',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () =>
                                    Navigator.pop(ctx, {'delete': chat['id']}),
                              ),
                              onTap: () => Navigator.pop(ctx, chat),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      );
      if (!mounted || chosen == null) return;
      if (chosen['delete'] != null) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Delete this chat?'),
            content: const Text(
              'The conversation and its recipe cards will be removed from this device.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (yes != true || !mounted) return;
        await store.writeChats(
          chats.where((c) => c['id'] != chosen['delete']).toList(),
        );
        if (mounted && chosen['delete'] == threadId) _newChat();
        return;
      }
      final turns = [
        for (final m in (chosen['messages'] as List).cast<Json>())
          (
            role: m['role'] as String,
            reply: KitchenReply(
              m['text'] as String,
              recipes: [
                for (final r in (m['recipes'] as List).cast<Json>())
                  Recipe.fromJson(r),
              ],
            ),
          ),
      ];
      input.clear();
      setState(() {
        restored = true;
        retry = null;
        threadId = chosen['id'] as String;
        history
          ..clear()
          ..addAll((chosen['context'] as List).cast<String>());
        messages
          ..clear()
          ..addAll(turns);
      });
      if (scroll.hasClients) scroll.jumpTo(0);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open saved chats.')),
        );
      }
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    input.dispose();
    super.dispose();
  }

  Future<bool> _consent() async {
    if (consent) return true;
    consent =
        await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Use PantryPal AI?'),
            content: const SingleChildScrollView(
              child: Text(
                'PantryPal AI uses Google’s AI service. Your question, recent chat and selected ingredients, quantities and expiry status go to Google. Google may review requests to improve its services. Leave out private or health information. Local pantry commands stay on your device. Chat history is saved on this device.',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Stay local'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('I’m 18+ · Continue'),
              ),
            ],
          ),
        ) ??
        false;
    return consent;
  }

  void _show(String role, KitchenReply reply) {
    if (!mounted) return;
    setState(() => messages.insert(0, (role: role, reply: reply)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && scroll.hasClients) scroll.jumpTo(0);
    });
  }

  Future<void> _send(List<PantryItem> contextItems, {String? prompt}) async {
    final q = (prompt ?? input.text).trim();
    if (q.isEmpty || busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      retry = null;
    });
    input.clear();
    _show('You', KitchenReply(q));
    try {
      final local = localAnswer(q, visibleStock);
      if (local != null) {
        _show(
          widget.store.inventoryFromCache ? 'Cached pantry' : 'Your pantry',
          local,
        );
        if (local.kind != null) {
          final saved = await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            builder: (_) => StockForm(
              store: widget.store,
              items: local.changes.map((e) => e.item).toList(),
              kind: local.kind!,
              initialAmounts: local.changes.map((e) => e.amount).toList(),
            ),
          );
          _show(
            'Your pantry',
            KitchenReply(
              saved == true
                  ? 'Saved to Pantry and Insights.'
                  : 'No changes saved.',
            ),
          );
        }
        await _saveChat();
        return;
      }
      if (widget.store is! SyncedStore || !KitchenAI.enabled) {
        throw const PantryFailure(
          'Sign in with a verified account to use PantryPal AI. Local commands still work.',
        );
      }
      if (!await _consent() || !mounted) {
        _show(
          'PantryPal',
          const KitchenReply('Nothing sent. Try “What do I have?”'),
        );
        return;
      }
      final fresh = await (widget.store as SyncedStore).currentKitchen();
      final items = fresh.items;
      final prefs = fresh.prefs;
      final today = pantryTime(prefs.timeZone, DateTime.now());
      final all = items
          .where(
            (i) => expiryStatus(i.expiryDate, today) != ExpiryStatus.expired,
          )
          .toList();
      final chosen = all
          .where(
            (i) =>
                contextItems.any((e) => e.id == i.id && e.version == i.version),
          )
          .toList();
      if (contextItems.any(
        (e) => !items.any((i) => e.id == i.id && e.version == i.version),
      )) {
        throw const PantryFailure(
          'Ingredients changed. Review your selection and try again.',
        );
      }
      if (chosen.isEmpty &&
          (contextItems.isNotEmpty || q.startsWith("Generate recipes"))) {
        throw const PantryFailure(
          'Choose an available, unexpired ingredient before generating recipes.',
        );
      }
      if (!mounted) return;
      final result = await KitchenAI.ask(
        q,
        chosen,
        all,
        today,
        history.toList(),
      );
      if (!mounted) return;
      if (q.startsWith('Generate recipes') && result.recipes.isEmpty) {
        throw const PantryFailure(
          'No matching dish came back. Try changing the ingredients or time.',
        );
      }
      history.add('User · $q');
      final summary = [
        result.text,
        ...result.recipes.map((r) => r.title),
      ].join(' ');
      if (safeKitchenText(summary)) history.add('Assistant · $summary');
      while (history.length > 6) {
        history.removeAt(0);
      }
      _show('PantryPal AI', result);
      await _saveChat();
      if (!mounted) return;
      if (result.shopping.isNotEmpty) {
        final yes = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Add to shopping?'),
            content: SingleChildScrollView(
              child: Text(result.shopping.join('\n')),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Confirm'),
              ),
            ],
          ),
        );
        if (yes == true &&
            mounted &&
            await saveAction(
              context,
              () => widget.store.addRecipeShopping(
                const Uuid().v4(),
                result.shopping,
              ),
            )) {
          _show('Shopping', const KitchenReply('Shopping list updated.'));
        }
      }
    } catch (e) {
      retry = q;
      _show(
        'PantryPal',
        KitchenReply(
          e is PantryFailure
              ? e.message
              : 'Unable to load pantry. Check your connection.',
        ),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      actions: [
        if (archive != null)
          IconButton(
            tooltip: 'Chat history',
            onPressed: busy ? null : _openHistory,
            icon: const Icon(Icons.history),
          ),
        IconButton(
          tooltip: 'New chat',
          onPressed: busy ? null : _newChat,
          icon: const Icon(Icons.add_comment_outlined),
        ),
      ],
      titleSpacing: 0,
      title: const Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: gardenColor,
            child: Icon(Icons.auto_awesome, color: Colors.white, size: 20),
          ),
          SizedBox(width: 10),
          Flexible(child: Text('PantryPal AI')),
        ],
      ),
    ),
    body: SafeArea(
      child: StreamBuilder(
        stream: inventory,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Unable to load pantry.'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final stock = snapshot.data!;
          visibleStock = stock;
          final available = stock
              .where(
                (i) =>
                    i.active &&
                    expiryStatus(i.expiryDate, DateTime.now()) !=
                        ExpiryStatus.expired,
              )
              .toList();
          selected ??= available.take(12).map((i) => i.id).toSet();
          final chosen = available
              .where((i) => selected!.contains(i.id))
              .toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Row(
                  children: [
                    const Icon(Icons.kitchen_outlined, color: gardenColor),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        chosen.isEmpty
                            ? 'No food selected'
                            : chosen.map((i) => i.name).join(', '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () async {
                              final draft = chosen.map((i) => i.id).toSet();
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => StatefulBuilder(
                                  builder: (ctx, refresh) => AlertDialog(
                                    title: Text(
                                      'Ingredients · ${draft.length}/12',
                                    ),
                                    content: SizedBox(
                                      width: 350,
                                      child: ListView(
                                        shrinkWrap: true,
                                        children: [
                                          for (final i in available)
                                            CheckboxListTile(
                                              title: Text(i.name),
                                              subtitle: Text(
                                                '${i.quantity} · ${i.expiryDate ?? "Unknown date"}',
                                              ),
                                              value: draft.contains(i.id),
                                              onChanged: (v) => refresh(() {
                                                if (v == false) {
                                                  draft.remove(i.id);
                                                } else if (draft.length < 12) {
                                                  draft.add(i.id);
                                                }
                                              }),
                                            ),
                                        ],
                                      ),
                                    ),
                                    actions: [
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, true),
                                        child: const Text('Done'),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                              if (mounted && ok == true) {
                                setState(() => selected = draft);
                              }
                            },
                      child: Text('Edit (${chosen.length})'),
                    ),
                  ],
                ),
              ),
              if (restored)
                const Text(
                  'Saved chat · New requests use current stock',
                  style: TextStyle(color: mutedInkColor, fontSize: 12),
                ),
              Expanded(
                child: messages.isEmpty
                    ? ListView(
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
                        children: [
                          const PantryArtwork(
                            asset: 'assets/recipe-table.jpg',
                            height: 120,
                          ),
                          const SizedBox(height: 18),
                          Text(
                            widget.generate ? 'Plan a meal' : 'What’s cooking?',
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Plan a meal or ask about your pantry. You’ll review any changes before saving.',
                          ),
                          if (widget.store is SyncedStore &&
                              KitchenAI.enabled) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 20,
                              children: [
                                DropdownButton<int>(
                                  value: servings,
                                  items: [
                                    for (final n in [1, 2, 3, 4, 6])
                                      DropdownMenuItem(
                                        value: n,
                                        child: Text('$n servings'),
                                      ),
                                  ],
                                  onChanged: (n) =>
                                      setState(() => servings = n!),
                                ),
                                DropdownButton<int>(
                                  value: minutes,
                                  items: [
                                    for (final n in [15, 20, 30, 45, 60])
                                      DropdownMenuItem(
                                        value: n,
                                        child: Text('$n minutes'),
                                      ),
                                  ],
                                  onChanged: (n) =>
                                      setState(() => minutes = n!),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            FilledButton.icon(
                              icon: const Icon(Icons.auto_awesome),
                              onPressed: chosen.isEmpty
                                  ? null
                                  : () => _send(
                                      chosen,
                                      prompt:
                                          'Generate recipes for $servings people in $minutes minutes using my selected ingredients.',
                                    ),
                              label: const Text('Generate recipes'),
                            ),
                          ],
                          const SizedBox(height: 20),
                          Text(
                            'Quick questions',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              for (final option in [
                                (Icons.kitchen_outlined, 'What do I have?'),
                                if (widget.store is SyncedStore &&
                                    KitchenAI.enabled) ...[
                                  (Icons.schedule, 'What should I use first?'),
                                  (
                                    Icons.restaurant_menu,
                                    'Suggest a quick lunch',
                                  ),
                                ],
                              ])
                                ActionChip(
                                  avatar: Icon(
                                    option.$1,
                                    size: 18,
                                    color: gardenColor,
                                  ),
                                  label: Text(option.$2),
                                  onPressed: () =>
                                      _send(chosen, prompt: option.$2),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'To log ingredients, type “I used 2 eggs”.',
                            style: TextStyle(color: mutedInkColor),
                          ),
                        ],
                      )
                    : ListView.builder(
                        controller: scroll,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        reverse: true,
                        padding: const EdgeInsets.all(14),
                        itemCount: messages.length,
                        itemBuilder: (ctx, index) {
                          final m = messages[index];
                          final mine = m.role == 'You';
                          return Padding(
                            padding: EdgeInsets.only(
                              left: mine ? 46 : 0,
                              right: mine ? 0 : 22,
                              bottom: 12,
                            ),
                            child: Align(
                              alignment: mine
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: mine ? gardenColor : Colors.white,
                                  border: mine
                                      ? null
                                      : Border.all(color: lineColor),
                                  borderRadius: BorderRadius.only(
                                    topLeft: const Radius.circular(20),
                                    topRight: const Radius.circular(20),
                                    bottomLeft: Radius.circular(mine ? 20 : 4),
                                    bottomRight: Radius.circular(mine ? 4 : 20),
                                  ),
                                ),

                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (!mine) ...[
                                        Text(
                                          m.role,
                                          style: const TextStyle(
                                            color: gardenColor,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                      ],
                                      SelectableText(
                                        m.reply.text,
                                        style: TextStyle(
                                          color: mine ? Colors.white : inkColor,
                                          fontSize: 16,
                                          height: 1.4,
                                        ),
                                      ),
                                      if (index == 0 && retry != null && !busy)
                                        TextButton.icon(
                                          onPressed: () =>
                                              _send(chosen, prompt: retry),
                                          icon: const Icon(Icons.refresh),
                                          label: const Text('Try again'),
                                        ),
                                      for (final recipe in m.reply.recipes)
                                        ListTile(
                                          contentPadding: EdgeInsets.zero,
                                          leading: const CircleAvatar(
                                            backgroundColor: leafColor,
                                            child: Icon(
                                              Icons.restaurant_menu,
                                              color: gardenColor,
                                            ),
                                          ),
                                          title: Text(
                                            recipe.title,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          subtitle: Text(
                                            '${recipe.minutes} min · ${recipe.servings} servings',
                                          ),
                                          trailing: const Icon(
                                            Icons.chevron_right,
                                          ),
                                          onTap: () => Navigator.push<void>(
                                            ctx,
                                            MaterialPageRoute(
                                              builder: (_) => RecipeDetail(
                                                store: widget.store,
                                                recipe: recipe,
                                                inventory: stock,
                                                today: DateTime.now(),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 10),
                      Expanded(child: Text('Working on your request…')),
                    ],
                  ),
                ),
              const Divider(height: 1, color: lineColor),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: input,
                        maxLength: 400,
                        minLines: 1,
                        maxLines: 3,
                        textInputAction: TextInputAction.send,
                        textCapitalization: TextCapitalization.sentences,
                        enabled: !busy,
                        decoration: const InputDecoration(
                          hintText: 'Ask about food or recipes…',
                          counterText: '',
                        ),
                        onSubmitted: (_) => _send(chosen),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'Send',
                      onPressed: busy ? null : () => _send(chosen),
                      icon: const Icon(Icons.arrow_upward_rounded),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
