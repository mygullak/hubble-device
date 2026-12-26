# @myhubble/device-react-native

There are two versions with the same calls. Pick the one that fits your app.

| Your app | Install |
|---|---|
| React Native 0.80 or newer, on the new architecture | `npm install @myhubble/device-react-native@2 @fingerprint/react-native` |
| React Native 0.73 or newer | `npm install @myhubble/device-react-native@1 @fingerprintjs/fingerprintjs-pro-react-native` |

The second package in each line is native code from Fingerprint, which makes the token. Follow its setup steps for iOS and Android: [version 2](https://github.com/fingerprintjs/react-native#how-to-install), [version 1](https://www.npmjs.com/package/@fingerprintjs/fingerprintjs-pro-react-native#how-to-install). On Android both need this repository:

```groovy
maven { url "https://maven.fpregistry.io/releases" }
```

Then:

```ts
import { HubbleDevice } from '@myhubble/device-react-native'

// once, when the app starts. use 'dev' while you test
HubbleDevice.init({ clientId: 'your-client-id', environment: 'prod' })

// when the user taps claim
const deviceToken = await HubbleDevice.getDeviceToken()
```

Send `deviceToken` to your server with the claim. If it is `null`, the reason is in the log; send the claim without it.

- Expo Go does not work, because it cannot load native code. Use a development build.
- The token is kept in memory, so an app restart makes a new one.
- If your app also uses Fingerprint for itself, set up your own client again after `getDeviceToken()`: their plugin holds only one at a time.
