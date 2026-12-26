// The same file is in 1.x and 2.x. test/same_code_test.dart checks that they do not drift apart.
import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Which Hubble to talk to.
enum HubbleEnvironment {
  /// For testing.
  dev('https://api.dev.myhubble.money'),

  /// For your live app.
  prod('https://api.myhubble.money');

  const HubbleEnvironment(this._baseUrl);

  final String _baseUrl;
}

/// Asks the vendor for a new token.
typedef DeviceSignalProvider = Future<String> Function(String publicKey, Duration timeout);

const _configTimeout = Duration(seconds: 5);
const _signalTimeout = Duration(seconds: 10);
const _defaultCacheMinutes = 10;

/// Keeps a token while it is young enough, and gets a new one when it is not.
class DeviceTokens {
  DeviceTokens({required this.getToken, http.Client Function()? httpClient, this.log = _print})
      : _httpClient = httpClient ?? http.Client.new;

  final DeviceSignalProvider getToken;
  final void Function(String message) log;
  final http.Client Function() _httpClient;

  ({String clientId, HubbleEnvironment environment})? _client;
  ({String token, DateTime createdAt, DateTime expiresAt})? _kept;
  Future<String?>? _running;

  void init(String clientId, HubbleEnvironment environment) {
    if (clientId.trim().isEmpty) return log('init was called without a client id');
    final next = (clientId: clientId, environment: environment);
    if (next != _client) clear();
    _client = next;
  }

  void clear() {
    _kept = null;
    // a request already on its way no longer counts as the current one, so its token is not kept
    _running = null;
  }

  Future<String?> getDeviceToken() {
    final client = _client;
    if (client == null) return Future.value(_noToken('init was not called'));
    final kept = _kept;
    final now = clock.now();
    // a clock that was moved back must not make an old token look new
    if (kept != null && !now.isBefore(kept.createdAt) && now.isBefore(kept.expiresAt)) {
      return Future.value(kept.token);
    }
    return _running ??= _request(client.clientId, client.environment);
  }

  Future<String?> _request(String clientId, HubbleEnvironment environment) {
    late final Future<String?> current;
    // Future() starts later, so `current` is set before it is compared
    current = Future(() async {
      try {
        final config = await _fetchConfig(clientId, environment);
        if (!config.enabled) return _noToken('the device check is off for this client');
        final key = config.publicKey;
        if (key == null || key.isEmpty) return _noToken('no key is set for this platform');

        final createdAt = clock.now();
        final token = await getToken(key, _signalTimeout).timeout(
          _signalTimeout,
          onTimeout: () => throw const _Reason('the device signal took over 10 seconds'),
        );
        if (token.isEmpty) return _noToken('the device signal came back empty');
        if (identical(_running, current)) {
          final expiresAt = createdAt.add(Duration(minutes: config.cacheMinutes));
          _kept = (token: token, createdAt: createdAt, expiresAt: expiresAt);
        }
        return token;
      } on _Reason catch (reason) {
        return _noToken(reason.text);
      } catch (error) {
        // only the kind of error: its text can carry the address, and with it the key
        return _noToken('the device signal failed (${error.runtimeType})');
      } finally {
        if (identical(_running, current)) _running = null;
      }
    });
    return current;
  }

  Future<({bool enabled, String? publicKey, int cacheMinutes})> _fetchConfig(
    String clientId,
    HubbleEnvironment environment,
  ) async {
    final headers = {'X-CLIENT-ID': clientId, 'X-PLATFORM': _platform()};
    final client = _httpClient();
    try {
      final answer = await client
          .get(Uri.parse('${environment._baseUrl}/v1/client/config/minimal'), headers: headers)
          .timeout(
            _configTimeout,
            onTimeout: () => throw const _Reason('the client config took over 5 seconds'),
          );
      if (answer.statusCode != 200) {
        throw _Reason('the client config answered ${answer.statusCode}');
      }
      final body = jsonDecode(answer.body) as Map<String, dynamic>;
      final minutes = body['deviceTokenCacheMinutes'];
      return (
        enabled: body['device_token_enabled'] == true,
        publicKey: body['devicePublicKey'] as String?,
        cacheMinutes: minutes is int && minutes > 0 ? minutes : _defaultCacheMinutes,
      );
    } on _Reason {
      rethrow;
    } catch (_) {
      throw const _Reason('the client config could not be read');
    } finally {
      client.close();
    }
  }

  String _platform() {
    if (kIsWeb) return 'WEB';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'ANDROID',
      TargetPlatform.iOS => 'IOS',
      _ => throw const _Reason('device tokens are only made on Android, iOS and the web'),
    };
  }

  String? _noToken(String reason) {
    log('no device token: $reason');
    return null;
  }
}

/// A failure whose text is ours, so it is safe to log as it is.
class _Reason implements Exception {
  const _Reason(this.text);

  final String text;
}

void _print(String message) => debugPrint('[HubbleDevice] $message');
