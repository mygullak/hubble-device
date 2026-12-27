import { start } from '@fingerprint/agent'
import { createHubbleDevice, type TokenStorage } from '../../shared-js/HubbleDevice'
import { SIGNAL_ENDPOINT } from '../../shared-js/endpoints'

export type { Environment } from '../../shared-js/DeviceConfigClient'
export type { HubbleDeviceApi } from '../../shared-js/HubbleDevice'

const STORAGE_KEY = 'hubble_device_token_v1'

const storage: TokenStorage = {
  read: () => sessionStorage.getItem(STORAGE_KEY),
  write: (value) => sessionStorage.setItem(STORAGE_KEY, value),
  remove: () => sessionStorage.removeItem(STORAGE_KEY),
}

let agent: { publicKey: string; client: ReturnType<typeof start> } | null = null

async function getToken(publicKey: string, timeout: number): Promise<string> {
  if (agent?.publicKey !== publicKey) {
    // the agent adds the vendor's own address as the fallback by itself
    agent = { publicKey, client: start({ apiKey: publicKey, region: 'ap', endpoints: SIGNAL_ENDPOINT }) }
  }
  return (await agent.client.get({ timeout })).event_id
}

export const HubbleDevice = createHubbleDevice({ platform: () => 'WEB', getToken, storage })
