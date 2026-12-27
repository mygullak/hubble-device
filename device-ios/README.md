# HubbleDevice for iOS

iOS 14 or newer, Xcode 16 or newer.

In Xcode choose **File, Add Package Dependencies** and enter `https://github.com/mygullak/hubble-device`, or in `Package.swift`:

```swift
.package(url: "https://github.com/mygullak/hubble-device", from: "1.0.0")
```

```swift
import HubbleDevice

// once, when the app starts. use .dev while you test
HubbleDevice.configure(clientId: "your-client-id", environment: .prod)

// when the user taps claim
let deviceToken = await HubbleDevice.getDeviceToken()
```

Send `deviceToken` to your server with the claim. If it is `nil`, the reason is in the log; send the claim without it. `HubbleDevice.clear()` drops the token that is kept.
