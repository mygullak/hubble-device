/// Gives your app a device token to send with a Hubble claim.
library;

import 'src/device_signal_provider.dart';
import 'src/device_tokens.dart';

export 'src/device_tokens.dart' show HubbleEnvironment;

/// Gives your app a device token to send with a Hubble claim.
abstract final class HubbleDevice {
  static final _tokens = DeviceTokens(getToken: getSignal);

  /// Call once, when the app starts.
  static void init({
    required String clientId,
    HubbleEnvironment environment = HubbleEnvironment.prod,
  }) =>
      _tokens.init(clientId, environment);

  /// Call when the user taps claim. Null when there is no token; the reason is logged.
  static Future<String?> getDeviceToken() => _tokens.getDeviceToken();

  /// Drops the token that is kept.
  static void clear() => _tokens.clear();
}
