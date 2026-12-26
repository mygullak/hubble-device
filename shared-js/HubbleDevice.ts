import { fetchDeviceConfig, type Environment, type Platform } from './DeviceConfigClient'
import { ReasonError, withTimeout } from './withTimeout'

export interface HubbleDeviceApi {
  /** Call once, when the app starts. `environment` is `prod` when left out. */
  init(options: { clientId: string; environment?: Environment }): void
  /** Call when the user taps claim. Null when there is no token; the reason is logged. */
  getDeviceToken(): Promise<string | null>
  /** Drops the token that is kept. */
  clear(): void
}

/** Asks the vendor for a new token. One per platform. */
export type DeviceSignalProvider = (publicKey: string, timeoutMs: number) => Promise<string>

/** Where a token outlives the page. Left out where memory is enough. */
export interface TokenStorage {
  read(): string | null
  write(value: string): void
  remove(): void
}

interface KeptToken {
  clientId: string
  environment: Environment
  token: string
  createdAtMs: number
  expiresAtMs: number
}

const SIGNAL_TIMEOUT_MS = 10_000

export function createHubbleDevice(options: {
  platform: () => Platform
  getToken: DeviceSignalProvider
  storage?: TokenStorage
}): HubbleDeviceApi {
  const { platform, getToken, storage } = options
  let client: { clientId: string; environment: Environment } | null = null
  let kept: KeptToken | null = null
  let running: Promise<string | null> | null = null

  function drop() {
    kept = null
    // a request already on its way no longer counts as the current one, so its token is not kept
    running = null
    ignoreErrors(() => storage?.remove())
  }

  function usable(entry: KeptToken | null): entry is KeptToken {
    const now = Date.now()
    return (
      entry !== null &&
      entry.clientId === client?.clientId &&
      entry.environment === client.environment &&
      typeof entry.token === 'string' &&
      // a clock that was moved back must not make an old token look new
      now >= entry.createdAtMs &&
      now < entry.expiresAtMs
    )
  }

  function readKept(): KeptToken | null {
    if (usable(kept)) return kept
    const stored = ignoreErrors(() => JSON.parse(storage?.read() ?? 'null') as KeptToken | null)
    return usable(stored ?? null) ? (kept = stored!) : null
  }

  function request(clientId: string, environment: Environment): Promise<string | null> {
    const isCurrent = () => running === current
    const current: Promise<string | null> = Promise.resolve().then(async () => {
      try {
        const config = await fetchDeviceConfig(clientId, environment, platform())
        if (!config.enabled) return noToken('the device check is off for this client')
        if (!config.publicKey) return noToken('no key is set for this platform')

        const createdAtMs = Date.now()
        const token = await withTimeout(
          getToken(config.publicKey, SIGNAL_TIMEOUT_MS),
          SIGNAL_TIMEOUT_MS,
          'the device signal'
        )
        if (!token) return noToken('the device signal came back empty')
        if (isCurrent()) {
          const expiresAtMs = createdAtMs + config.cacheMinutes * 60_000
          const entry = { clientId, environment, token, createdAtMs, expiresAtMs }
          kept = entry
          ignoreErrors(() => storage?.write(JSON.stringify(entry)))
        }
        return token
      } catch (error) {
        return noToken(reasonOf(error))
      } finally {
        if (isCurrent()) running = null
      }
    })
    return current
  }

  return {
    init(options) {
      const { clientId, environment = 'prod' } = options ?? {}
      if (typeof clientId !== 'string' || !clientId.trim()) {
        return log('init was called without a client id')
      }
      if (environment !== 'dev' && environment !== 'prod') {
        return log("init needs 'dev' or 'prod' as the environment")
      }
      if (client && (client.clientId !== clientId || client.environment !== environment)) drop()
      client = { clientId, environment }
    },

    async getDeviceToken() {
      if (!client) return noToken('init was not called')
      const entry = readKept()
      if (entry) return entry.token
      running ??= request(client.clientId, client.environment)
      return running
    },

    clear: drop,
  }
}

function log(message: string) {
  console.warn(`[HubbleDevice] ${message}`)
}

function noToken(reason: string): null {
  log(`no device token: ${reason}`)
  return null
}

/** The vendor's error code when it has one. Its message can carry the key, so it is left out. */
function reasonOf(error: unknown): string {
  if (error instanceof ReasonError) return error.message
  const { code, name } = (error ?? {}) as { code?: unknown; name?: unknown }
  return `the device signal failed (${String(code ?? name ?? 'unknown')})`
}

function ignoreErrors<T>(action: () => T): T | undefined {
  try {
    return action()
  } catch {
    return undefined
  }
}
