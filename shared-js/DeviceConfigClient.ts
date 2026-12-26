import { ReasonError, withTimeout } from './withTimeout'

export type Environment = 'dev' | 'prod'
export type Platform = 'WEB' | 'ANDROID' | 'IOS'

export interface DeviceConfig {
  enabled: boolean
  publicKey: string | null
  cacheMinutes: number
}

const BASE_URLS: Record<Environment, string> = {
  dev: 'https://api.dev.myhubble.money',
  prod: 'https://api.myhubble.money',
}
const CONFIG_TIMEOUT_MS = 5_000
const DEFAULT_CACHE_MINUTES = 10

export function fetchDeviceConfig(
  clientId: string,
  environment: Environment,
  platform: Platform
): Promise<DeviceConfig> {
  return withTimeout(read(clientId, environment, platform), CONFIG_TIMEOUT_MS, 'the client config')
}

async function read(
  clientId: string,
  environment: Environment,
  platform: Platform
): Promise<DeviceConfig> {
  let status: number
  let body: any
  try {
    const response = await fetch(`${BASE_URLS[environment]}/v1/client/config/minimal`, {
      headers: { 'X-CLIENT-ID': clientId, 'X-PLATFORM': platform },
    })
    status = response.status
    body = response.ok ? await response.json() : null
  } catch {
    throw new ReasonError('the client config could not be read')
  }
  if (!body) throw new ReasonError(`the client config answered ${status}`)

  const minutes = body.deviceTokenCacheMinutes
  return {
    enabled: body.device_token_enabled === true,
    publicKey: body.devicePublicKey || null,
    cacheMinutes: typeof minutes === 'number' && minutes > 0 ? minutes : DEFAULT_CACHE_MINUTES,
  }
}
