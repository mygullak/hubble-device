import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hubble_device/hubble_device.dart';
import 'package:hubble_device/src/device_tokens.dart';

void main() {
  const on = {
    'device_token_enabled': true,
    'devicePublicKey': 'key-1',
    'deviceTokenCacheMinutes': 10,
  };
  late Future<http.Response> Function() answer;
  late Future<String> Function(int count) vendor;
  late List<http.Request> configCalls;
  late List<String> vendorKeys;
  late List<String> logs;
  late DeviceTokens device;

  Future<http.Response> Function() body(Object? json, [int status = 200]) =>
      () async => http.Response(jsonEncode(json), status);

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    answer = body(on);
    vendor = (count) async => 'token-$count';
    configCalls = [];
    vendorKeys = [];
    logs = [];
    device = DeviceTokens(
      httpClient: () => MockClient((request) {
        configCalls.add(request);
        return answer();
      }),
      getToken: (key, _) {
        vendorKeys.add(key);
        return vendor(vendorKeys.length);
      },
      log: logs.add,
    );
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  /// Runs one call to its end on the fake clock.
  String? get(FakeAsync time, [Duration wait = const Duration(milliseconds: 1)]) {
    String? token;
    var done = false;
    device.getDeviceToken().then((value) {
      token = value;
      done = true;
    });
    time.elapse(wait);
    expect(done, isTrue, reason: 'the call did not end');
    return token;
  }

  void expectNoToken(FakeAsync time, String reason, [Duration wait = const Duration(seconds: 1)]) {
    expect(get(time, wait), isNull);
    expect(logs.last, 'no device token: $reason');
  }

  void onFakeClock(String name, void Function(FakeAsync time) run) =>
      test(name, () => fakeAsync(run));

  onFakeClock('1: flag off, or no key: the vendor is not called', (time) {
    device.init('zet', HubbleEnvironment.prod);
    answer = body({...on, 'device_token_enabled': false});
    expectNoToken(time, 'the device check is off for this client');
    answer = body({...on, 'devicePublicKey': null});
    expectNoToken(time, 'no key is set for this platform');
    expect(vendorKeys, isEmpty);
  });

  onFakeClock('2: asks our config, then the vendor', (time) {
    device.init('zet', HubbleEnvironment.prod);
    time.elapse(const Duration(seconds: 1));
    expect(configCalls, isEmpty);
    expect(get(time), 'token-1');
    expect(configCalls.single.headers['X-CLIENT-ID'], 'zet');
    expect(configCalls.single.headers['X-PLATFORM'], 'ANDROID');
    expect(vendorKeys, ['key-1']);
    expect(logs, isEmpty);

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    device.clear();
    get(time);
    expect(configCalls.last.headers['X-PLATFORM'], 'IOS');

    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    device.clear();
    expectNoToken(time, 'device tokens are only made on Android, iOS and the web');
  });

  onFakeClock('3: one vendor call for calls at once and for a later one', (time) {
    device.init('zet', HubbleEnvironment.prod);
    final tokens = <String?>[];
    device.getDeviceToken().then(tokens.add);
    device.getDeviceToken().then(tokens.add);
    time.elapse(const Duration(minutes: 10) - const Duration(milliseconds: 1));
    expect(tokens, ['token-1', 'token-1']);
    expect(get(time, Duration.zero), 'token-1');
    expect(configCalls, hasLength(1));
  });

  for (final (minutes, sent) in [(10, 10), (4, 4), (10, null), (10, 0)]) {
    onFakeClock('4: a new token after $minutes minutes when the config says $sent', (time) {
      answer = body({...on, 'deviceTokenCacheMinutes': sent});
      device.init('zet', HubbleEnvironment.prod);
      expect(get(time, Duration.zero), 'token-1');
      time.elapse(Duration(minutes: minutes) - const Duration(milliseconds: 1));
      expect(get(time, Duration.zero), 'token-1');
      time.elapse(const Duration(milliseconds: 1));
      expect(get(time, Duration.zero), 'token-2');
      expect(configCalls, hasLength(2));
    });
  }

  onFakeClock('4: the age counts from before the vendor is called', (time) {
    vendor = (count) => Future.delayed(const Duration(seconds: 9), () => 'token-$count');
    device.init('zet', HubbleEnvironment.prod);
    expect(get(time, const Duration(seconds: 9)), 'token-1');
    time.elapse(const Duration(minutes: 10) - const Duration(seconds: 9));
    expect(get(time, const Duration(seconds: 9)), 'token-2');
  });

  test('4: a clock moved back drops the token', () async {
    device.init('zet', HubbleEnvironment.prod);
    expect(await device.getDeviceToken(), 'token-1');
    await withClock(Clock.fixed(DateTime(2000)), () async {
      expect(await device.getDeviceToken(), 'token-2');
    });
  });

  onFakeClock('5: clear, another client or another environment drops the token', (time) {
    device.init('zet', HubbleEnvironment.prod);
    expect(get(time), 'token-1');
    device.init('zet', HubbleEnvironment.prod);
    expect(get(time), 'token-1');
    device.clear();
    expect(get(time), 'token-2');
    device.init('other', HubbleEnvironment.prod);
    expect(get(time), 'token-3');
    device.init('other', HubbleEnvironment.dev);
    expect(get(time), 'token-4');
  });

  onFakeClock('5: a token on its way when clear is called is not kept', (time) {
    vendor = (count) => Future.delayed(const Duration(seconds: 1), () => 'token-$count');
    device.init('zet', HubbleEnvironment.prod);
    String? late;
    device.getDeviceToken().then((token) => late = token);
    time.elapse(const Duration(milliseconds: 500));
    device.clear();
    expect(get(time, const Duration(seconds: 1)), 'token-2');
    expect(late, 'token-1');
    expect(get(time, Duration.zero), 'token-2');
  });

  onFakeClock('6: failures give null, say why, and the next call tries again', (time) {
    expectNoToken(time, 'init was not called');
    device.init(' ', HubbleEnvironment.prod);
    expect(logs.last, 'init was called without a client id');
    device.init('zet', HubbleEnvironment.prod);
    answer = body({}, 500);
    expectNoToken(time, 'the client config answered 500');
    answer = () async => throw http.ClientException('offline');
    expectNoToken(time, 'the client config could not be read');
    answer = () => Completer<http.Response>().future;
    expectNoToken(
      time,
      'the client config took over 5 seconds',
      const Duration(seconds: 5),
    );
    answer = body(on);
    vendor = (_) async => throw const FormatException('key-1 is wrong');
    expectNoToken(time, 'the device signal failed (FormatException)');
    vendor = (_) => Completer<String>().future;
    expectNoToken(
      time,
      'the device signal took over 10 seconds',
      const Duration(seconds: 10),
    );
    vendor = (_) async => '';
    expectNoToken(time, 'the device signal came back empty');
    vendor = (count) async => 'token-$count';
    expect(get(time), 'token-4');
  });

  onFakeClock('9: dev and prod', (time) {
    for (final (environment, host) in [
      (HubbleEnvironment.dev, 'api.dev.myhubble.money'),
      (HubbleEnvironment.prod, 'api.myhubble.money'),
    ]) {
      device.init('zet', environment);
      get(time);
      expect('${configCalls.last.url}', 'https://$host/v1/client/config/minimal');
    }
  });

  test('the public calls answer null before init', () async {
    HubbleDevice.clear();
    expect(await HubbleDevice.getDeviceToken(), isNull);
  });
}
