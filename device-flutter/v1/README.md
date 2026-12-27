# hubble_device

There are two versions with the same calls. Pick the one that fits your app.

| Your app | In `pubspec.yaml` |
|---|---|
| Flutter 3.44 or newer | `hubble_device: ^2.0.0` |
| Flutter 3.19 or newer | `hubble_device: ^1.0.0` |

```dart
import 'package:hubble_device/hubble_device.dart';

// once, when the app starts. use HubbleEnvironment.dev while you test
WidgetsFlutterBinding.ensureInitialized();
HubbleDevice.init(clientId: 'your-client-id', environment: HubbleEnvironment.prod);

// when the user taps claim
final deviceToken = await HubbleDevice.getDeviceToken();
```

Send `deviceToken` to your server with the claim. If it is `null`, the reason is in the log; send the claim without it. `HubbleDevice.clear()` drops the token that is kept.

**Android:** if your `settings.gradle` sets `repositoriesMode`, add this repository there:

```kotlin
maven("https://maven.fpregistry.io/releases")
```

**iOS with CocoaPods, version 2 only:** add this to the `Runner` target in `ios/Podfile`:

```ruby
pod 'Fingerprint-iOS', :podspec => 'https://raw.githubusercontent.com/fingerprintjs/fingerprint-ios/4.4.0/Fingerprint-iOS.podspec'
```

**Web:** add one line to the `<head>` of `web/index.html`.

```html
<!-- version 2 -->
<script src="assets/packages/fingerprint_flutter/web/index.js" defer></script>
<!-- version 1 -->
<script src="assets/packages/fpjs_pro_plugin/web/index.js" defer></script>
```

The token is kept in memory, so an app restart makes a new one.
