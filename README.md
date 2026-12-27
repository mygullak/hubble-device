# hubble-device

Gives your app a device token to send with a Hubble claim.

| Platform | Folder | Package |
|---|---|---|
| Web | [device-web](device-web) | `@myhubble/device-web` |
| React Native | [device-react-native](device-react-native) | `@myhubble/device-react-native` |
| Flutter | [device-flutter](device-flutter/v2) | `hubble_device` |
| iOS | [device-ios](device-ios) | `HubbleDevice` |
| Android | [device-android](device-android) | `money.myhubble:hubble-device` |

Every package has the same three calls:

| Call | What it does |
|---|---|
| `init` with your client id and environment (`configure` on iOS) | Call once, when the app starts. `environment` is `dev` or `prod`, and `prod` if you leave it out. |
| `getDeviceToken()` | Call when the user taps claim, and send the token to your server as `deviceToken`. |
| `clear()` | Drops the token that is kept, for example on logout. |

`getDeviceToken()` never throws. When there is no token it returns nothing and logs why; send the claim without `deviceToken`.

Call it only when the user taps claim, not on every screen. A token is reused for about 10 minutes and then goes stale, so do not store it yourself.

## Working on this repo

`npm install`, then `npm test`, `npm run typecheck` and `npm run build` cover web and React Native. They share `shared-js`, which is copied into each build.
## Working on iOS and Android

`swift test` at the root runs the iOS tests on a Mac. `./gradlew testReleaseUnitTest` in `device-android` runs the Android ones. `Package.swift` and `jitpack.yml` have to sit at the root, and one version tag releases both.

## Licence

[MIT](LICENSE).
