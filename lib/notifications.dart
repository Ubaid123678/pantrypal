import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'cloud_store.dart';

class NotificationSession {
  NotificationSession(this._store, this._preferences);

  final CloudStore _store;
  final SharedPreferencesAsync _preferences;
  final _messaging = FirebaseMessaging.instance;
  static const _installationKey = 'pantrypal.installation';
  late final Future<String> _installation = _installationId();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  bool _disposed = false;
  bool _signingOut = false;
  Future<void> _queue = Future.value();

  Future<String> _installationId() async {
    final existing = await _preferences.getString(_installationKey);
    if (existing != null) return existing;
    final id = const Uuid().v4();
    await _preferences.setString(_installationKey, id);
    return id;
  }

  Future<void> start({
    required VoidCallback open,
    required VoidCallback foreground,
  }) async {
    _subscriptions.add(
      FirebaseMessaging.onMessageOpenedApp.listen((message) {
        if (!_disposed && message.data['route'] == 'use-soon') open();
      }),
    );
    _subscriptions.add(
      FirebaseMessaging.onMessage.listen((message) {
        if (!_disposed && message.data['route'] == 'use-soon') foreground();
      }),
    );
    _subscriptions.add(
      // The Node Admin SDK currently sends to registration tokens.
      // ignore: deprecated_member_use
      _messaging.onTokenRefresh.listen((_) => unawaited(refresh())),
    );
    await refresh();
    final message = await _messaging.getInitialMessage();
    if (!_disposed && message?.data['route'] == 'use-soon') open();
  }

  Future<void> refresh() {
    final result = _queue.then((_) async {
      if (_disposed || _signingOut) return;
      final id = await _installation;
      final settings = await _messaging.getNotificationSettings();
      switch (settings.authorizationStatus) {
        case AuthorizationStatus.authorized:
        case AuthorizationStatus.provisional:
          if (defaultTargetPlatform == TargetPlatform.iOS &&
              await _messaging.getAPNSToken() == null) {
            return;
          }
          // ignore: deprecated_member_use
          final token = await _messaging.getToken();
          if (token == null || _disposed || _signingOut) return;
          await _store.call('registerDevice', {
            'installationId': id,
            'token': token,
            'platform': defaultTargetPlatform == TargetPlatform.iOS
                ? 'ios'
                : 'android',
          });
        case AuthorizationStatus.denied:
        case AuthorizationStatus.deniedPermanently:
        case AuthorizationStatus.notDetermined:
          if (_disposed || _signingOut) return;
          await _store.call('unregisterDevice', {'installationId': id});
      }
    });
    _queue = result.catchError((Object error) {
      debugPrint(
        'PantryPal notification registration failed: ${error.runtimeType}',
      );
    });
    return _queue;
  }

  Future<void> requestPermission() async {
    await _messaging.requestPermission();
    await refresh();
  }

  Future<String> permissionStatus() async {
    try {
      final settings = await _messaging.getNotificationSettings();
      return switch (settings.authorizationStatus) {
        AuthorizationStatus.authorized ||
        AuthorizationStatus.provisional => 'Allowed',
        AuthorizationStatus.denied ||
        AuthorizationStatus.deniedPermanently => 'Disabled in device settings',
        AuthorizationStatus.notDetermined =>
          'Permission has not been requested',
      };
    } catch (_) {
      return 'Permission status unavailable';
    }
  }

  Future<void> unregister() async {
    _signingOut = true;
    await _queue;
    final id = await _installation;
    await _store
        .call('unregisterDevice', {'installationId': id})
        .timeout(const Duration(seconds: 3));
  }

  void dispose() {
    _disposed = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
  }
}
