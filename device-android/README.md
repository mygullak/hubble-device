# hubble-device for Android

Android 6 (API 23) or newer, Kotlin 2.2.20 or newer.

Add two repositories in `settings.gradle.kts`:

```kotlin
dependencyResolutionManagement {
    repositories {
        google()
        mavenCentral()
        maven("https://jitpack.io")
        maven("https://maven.fpregistry.io/releases")
    }
}
```

and the package in your app's `build.gradle.kts`:

```kotlin
implementation("money.myhubble:hubble-device:1.0.0")
```

```kotlin
import money.myhubble.device.HubbleDevice

// once, when the app starts. use Environment.DEV while you test
HubbleDevice.init(context, "your-client-id", HubbleDevice.Environment.PROD)

// when the user taps claim, in a coroutine
val deviceToken = HubbleDevice.getDeviceToken()
```

Send `deviceToken` to your server with the claim. If it is `null`, the reason is in the log; send the claim without it. `HubbleDevice.clear()` drops the token that is kept.
