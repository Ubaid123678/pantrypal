import 'package:app_settings/app_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import 'models.dart';
import 'local_store.dart';
import 'notifications.dart';
import 'pantry_screen.dart';
import 'theme.dart';
import 'profile_photo.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.store,
    required this.current,
    this.email,
    this.displayName,
    this.local = false,
    this.photo,
    this.notifications,
    this.signOut,
    this.deleteAccount,
  });
  final PantryStore store;
  final PantryPreferences current;
  final String? email;
  final String? displayName;
  final bool local;
  final ProfilePhoto? photo;
  final NotificationSession? notifications;
  final Future<void> Function()? signOut;
  final Future<void> Function(String password)? deleteAccount;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late String _zone = widget.current.timeZone;
  late bool _enabled = widget.current.remindersEnabled;
  late int _lead = widget.current.leadDays;
  late var _permission = widget.notifications?.permissionStatus();
  late final _lifecycle = AppLifecycleListener(onResume: _refreshPermission);
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _refreshPermission() {
    if (mounted) {
      setState(() => _permission = widget.notifications?.permissionStatus());
    }
  }

  Future<void> _chooseZone() async {
    final zone = await showSearch<String?>(
      context: context,
      delegate: ZoneSearch(),
    );
    if (zone != null && mounted) setState(() => _zone = zone);
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() => _busy = true);
    final saved = await saveAction(
      context,
      () => widget.store.updatePreferences(
        PantryPreferences(
          timeZone: _zone,
          remindersEnabled: _enabled,
          leadDays: _lead,
        ),
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (saved) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Settings saved.')));
    }
  }

  Future<void> _toggle(bool enabled) async {
    setState(() => _enabled = enabled);
    if (!enabled || widget.notifications == null) return;
    await saveAction(context, widget.notifications!.requestPermission);
    _refreshPermission();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: PageBody(
      children: [
        const SectionHeading('Profile'),
        if (widget.photo case final photo?)
          PhotoEditor(photo: photo, name: widget.displayName),
        Card(
          child: ListTile(
            leading: const PantryIcon(Icons.person_outline),
            title: Text(widget.displayName ?? widget.email ?? 'Local pantry'),
            subtitle:
                widget.local ||
                    (widget.displayName != null && widget.email != null)
                ? Text(
                    [
                      if (widget.displayName != null && widget.email != null)
                        widget.email!,
                      if (widget.store is SyncedStore)
                        'Firebase sync enabled · Connect to save edits.'
                      else if (widget.local)
                        'Data is stored on this device.',
                    ].join('\n'),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 22),
        const SectionHeading('Pantry preferences'),
        Card(
          child: ListTile(
            leading: const PantryIcon(Icons.public),
            title: const Text('Pantry time zone'),
            subtitle: Text(_zone),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy ? null : _chooseZone,
          ),
        ),
        if (!widget.local && widget.email != null) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Expiry reminders'),
            subtitle: const Text('Around 9 a.m. in your pantry time zone'),
            value: _enabled,
            onChanged: _busy ? null : _toggle,
          ),
          if (_enabled)
            DropdownButtonFormField<int>(
              initialValue: _lead,
              decoration: const InputDecoration(
                labelText: 'Remind me before expiry',
              ),
              items: [
                for (final days in [1, 3, 7])
                  DropdownMenuItem(
                    value: days,
                    child: Text('$days ${days == 1 ? 'day' : 'days'}'),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (days) {
                      if (days != null) setState(() => _lead = days);
                    },
            ),
          if (widget.notifications != null)
            FutureBuilder<String>(
              future: _permission,
              builder: (context, snapshot) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Device notifications'),
                subtitle: Text(snapshot.data ?? 'Checking permission…'),
                trailing: TextButton(
                  onPressed: () => AppSettings.openAppSettings(
                    type: AppSettingsType.notification,
                  ),
                  child: const Text('Device settings'),
                ),
              ),
            ),
        ],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Saving…' : 'Save settings'),
        ),
        if (widget.signOut case final signOut?)
          TextButton(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    final saved = await saveAction(context, signOut);
                    if (!context.mounted) return;
                    if (saved) {
                      Navigator.of(context).popUntil((route) => route.isFirst);
                    } else {
                      setState(() => _busy = false);
                    }
                  },
            child: const Text('Sign out'),
          ),
        if (widget.deleteAccount case final deleteAccount?)
          TextButton(
            onPressed: _busy
                ? null
                : () async {
                    final deleted = await showDialog<bool>(
                      context: context,
                      barrierDismissible: false,
                      builder: (context) =>
                          DeleteAccountDialog(deleteAccount: deleteAccount),
                    );
                    if (deleted == true && context.mounted) {
                      Navigator.of(context).popUntil((route) => route.isFirst);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Account deletion requested.'),
                        ),
                      );
                    }
                  },
            child: Text(
              'Delete account',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    ),
  );
}

class ZoneSearch extends SearchDelegate<String?> {
  ZoneSearch() : super(searchFieldLabel: 'Search time zones');

  @override
  List<Widget> buildActions(BuildContext context) => [
    IconButton(
      tooltip: 'Clear search',
      onPressed: () => query = '',
      icon: const Icon(Icons.clear),
    ),
  ];
  @override
  Widget buildLeading(BuildContext context) =>
      BackButton(onPressed: () => close(context, null));
  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);
  @override
  Widget buildSuggestions(BuildContext context) {
    final term = query.trim().toLowerCase().replaceAll(' ', '_');
    final matches =
        tz.timeZoneDatabase.locations.keys
            .where((zone) => zone.toLowerCase().contains(term))
            .toList()
          ..sort();
    return ListView.builder(
      itemCount: matches.length,
      itemBuilder: (context, index) => ListTile(
        title: Text(matches[index]),
        onTap: () => close(context, matches[index]),
      ),
    );
  }
}

class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key, required this.deleteAccount});
  final Future<void> Function(String password) deleteAccount;

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Delete your account?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Your pantry, shopping list, and activity will be permanently removed. Enter your password to confirm.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password'),
            onChanged: (_) => setState(() {}),
          ),
          if (_error case final error?)
            Semantics(liveRegion: true, child: Text(error)),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _busy || _password.text.isEmpty
            ? null
            : () async {
                setState(() {
                  _busy = true;
                  _error = null;
                });
                try {
                  await widget.deleteAccount(_password.text);
                  if (context.mounted) Navigator.pop(context, true);
                } catch (error) {
                  if (mounted) {
                    setState(() {
                      _busy = false;
                      _error = error is PantryFailure ? error.message : 'Could not verify the password or finish the request.';
                    });
                  }
                }
              },
        child: const Text('Delete account'),
      ),
    ],
  );
}
