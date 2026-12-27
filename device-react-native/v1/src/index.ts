import { FingerprintJsProAgent } from '@fingerprintjs/fingerprintjs-pro-react-native'
import { platform } from '../../platform'
import { createHubbleDevice } from '../../../shared-js/HubbleDevice'
import { SIGNAL_ENDPOINT, SIGNAL_FALLBACK } from '../../../shared-js/endpoints'

export type { Environment } from '../../../shared-js/DeviceConfigClient'
export type { HubbleDeviceApi } from '../../../shared-js/HubbleDevice'

async function getToken(publicKey: string, timeout: number): Promise<string> {
  // made on every request: the plugin holds one native client, and the app may have set its own
  const agent = new FingerprintJsProAgent({
    apiKey: publicKey,
    region: 'ap',
    endpointUrl: SIGNAL_ENDPOINT,
    fallbackEndpointUrls: [SIGNAL_FALLBACK],
  })
  return (await agent.getVisitorData(undefined, undefined, { timeout })).requestId
}

export const HubbleDevice = createHubbleDevice({ platform, getToken })
