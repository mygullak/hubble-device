# @myhubble/device-web

```sh
npm install @myhubble/device-web
```

```ts
import { HubbleDevice } from '@myhubble/device-web'

// once, when the app starts. use 'dev' while you test
HubbleDevice.init({ clientId: 'your-client-id', environment: 'prod' })

// when the user taps claim
const deviceToken = await HubbleDevice.getDeviceToken()
```

Send `deviceToken` to your server with the claim. If it is `null`, the reason is in the console; send the claim without it.

If your site has a content security policy, allow `https://api.myhubble.money`, `https://metrics.myhubble.money`, `https://ap.api.fpjs.io` and `https://fpjscdn.net`.
