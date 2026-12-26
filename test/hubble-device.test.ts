import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'

const vendor = vi.hoisted(() => ({ get: vi.fn(), options: vi.fn(), os: 'android' }))

vi.mock('@fingerprint/agent', () => ({
  start: (options: unknown) => {
    vendor.options(options)
    return { get: async () => ({ event_id: await vendor.get() }) }
  },
}))
vi.mock('@fingerprint/react-native', () => ({
  start: (options: unknown) => {
    vendor.options(options)
    return { get: async () => ({ event_id: await vendor.get() }) }
  },
}))
vi.mock('@fingerprintjs/fingerprintjs-pro-react-native', () => ({
  FingerprintJsProAgent: class {
    constructor(options: unknown) {
      vendor.options(options)
    }
    getVisitorData = async () => ({ requestId: await vendor.get() })
  },
}))
vi.mock('react-native', () => ({ Platform: { get OS() { return vendor.os } } }))

const packages = {
  web: { load: () => import('../device-web/src/index'), platform: 'WEB', keepsOnReload: true },
  'react native 1.x': { load: () => import('../device-react-native/v1/src/index'), platform: 'ANDROID', keepsOnReload: false },
  'react native 2.x': { load: () => import('../device-react-native/v2/src/index'), platform: 'ANDROID', keepsOnReload: false },
}

const MINUTE = 60_000
const config = { device_token_enabled: true, devicePublicKey: 'key-1', deviceTokenCacheMinutes: 10 }
const answer = (body: unknown, status = 200) => async () => new Response(JSON.stringify(body), { status })

describe.each(Object.entries(packages))('%s', (_, { load, platform, keepsOnReload }) => {
  const fetchMock = vi.fn()
  const warn = vi.fn()
  let HubbleDevice: Awaited<ReturnType<typeof load>>['HubbleDevice']

  beforeEach(async () => {
    vi.useFakeTimers()
    vi.resetModules()
    sessionStorage.clear()
    vendor.os = 'android'
    vendor.options.mockReset()
    let count = 0
    vendor.get.mockReset().mockImplementation(async () => `token-${++count}`)
    fetchMock.mockReset().mockImplementation(answer(config))
    vi.stubGlobal('fetch', fetchMock)
    warn.mockReset()
    vi.spyOn(console, 'warn').mockImplementation(warn)
    HubbleDevice = (await load()).HubbleDevice
  })
  afterEach(() => vi.useRealTimers())

  const expectNoToken = async (reason: string) => {
    expect(await HubbleDevice.getDeviceToken()).toBeNull()
    expect(warn).toHaveBeenLastCalledWith(`[HubbleDevice] no device token: ${reason}`)
  }

  it('1: flag off, or no key: the vendor is not touched', async () => {
    HubbleDevice.init({ clientId: 'zet' })
    fetchMock.mockImplementation(answer({ ...config, device_token_enabled: false }))
    await expectNoToken('the device check is off for this client')
    fetchMock.mockImplementation(answer({ ...config, devicePublicKey: null }))
    await expectNoToken('no key is set for this platform')
    expect(vendor.options).not.toHaveBeenCalled()
  })

  it('2: asks our config, then the vendor on our address', async () => {
    HubbleDevice.init({ clientId: 'zet' })
    expect(fetchMock).not.toHaveBeenCalled()
    expect(await HubbleDevice.getDeviceToken()).toBe('token-1')
    expect(fetchMock.mock.calls[0][1].headers).toEqual({ 'X-CLIENT-ID': 'zet', 'X-PLATFORM': platform })
    const options = vendor.options.mock.calls[0][0]
    expect(options).toMatchObject({ apiKey: 'key-1', region: 'ap' })
    expect(JSON.stringify(options)).toContain('https://metrics.myhubble.money')
    expect(warn).not.toHaveBeenCalled()
  })

  it('3: one vendor call for two calls at once and for a later one', async () => {
    HubbleDevice.init({ clientId: 'zet' })
    const both = await Promise.all([HubbleDevice.getDeviceToken(), HubbleDevice.getDeviceToken()])
    vi.advanceTimersByTime(10 * MINUTE - 1)
    expect([...both, await HubbleDevice.getDeviceToken()]).toEqual(['token-1', 'token-1', 'token-1'])
    expect(fetchMock).toHaveBeenCalledTimes(1)
  })

  it.each([
    [10, config],
    [4, { ...config, deviceTokenCacheMinutes: 4 }],
    [10, { ...config, deviceTokenCacheMinutes: undefined }],
    [10, { ...config, deviceTokenCacheMinutes: 0 }],
  ])('4: a new token after %i minutes, and the config is read again', async (minutes, body) => {
    fetchMock.mockImplementation(answer(body))
    HubbleDevice.init({ clientId: 'zet' })
    await HubbleDevice.getDeviceToken()
    vi.advanceTimersByTime(minutes * MINUTE - 1)
    expect(await HubbleDevice.getDeviceToken()).toBe('token-1')
    vi.advanceTimersByTime(1)
    expect(await HubbleDevice.getDeviceToken()).toBe('token-2')
    expect(fetchMock).toHaveBeenCalledTimes(2)
  })

  it('4: counts the age from before the vendor is called', async () => {
    vendor.get.mockImplementationOnce(() => new Promise((done) => setTimeout(() => done('slow'), 9_000)))
    HubbleDevice.init({ clientId: 'zet' })
    const first = HubbleDevice.getDeviceToken()
    await vi.advanceTimersByTimeAsync(9_000)
    expect(await first).toBe('slow')
    vi.advanceTimersByTime(10 * MINUTE - 9_000)
    expect(await HubbleDevice.getDeviceToken()).toBe('token-1')
  })

  it('4: switching the check off is seen at the next new token', async () => {
    HubbleDevice.init({ clientId: 'zet' })
    await HubbleDevice.getDeviceToken()
    fetchMock.mockImplementation(answer({ ...config, device_token_enabled: false }))
    vi.advanceTimersByTime(10 * MINUTE)
    await expectNoToken('the device check is off for this client')
  })

  it('5: clear, another client id or another environment drops the token', async () => {
    HubbleDevice.init({ clientId: 'zet' })
    await HubbleDevice.getDeviceToken()
    HubbleDevice.init({ clientId: 'zet' })
    expect(await HubbleDevice.getDeviceToken()).toBe('token-1')
    HubbleDevice.clear()
    expect(await HubbleDevice.getDeviceToken()).toBe('token-2')
    HubbleDevice.init({ clientId: 'other' })
    expect(await HubbleDevice.getDeviceToken()).toBe('token-3')
    HubbleDevice.init({ clientId: 'other', environment: 'dev' })
    expect(await HubbleDevice.getDeviceToken()).toBe('token-4')
  })

  it('5: a token still on its way when clear is called is not kept', async () => {
    vendor.get.mockImplementationOnce(() => new Promise((done) => setTimeout(() => done('late'), 1_000)))
    HubbleDevice.init({ clientId: 'zet' })
    const first = HubbleDevice.getDeviceToken()
    await vi.advanceTimersByTimeAsync(500)
    HubbleDevice.clear()
    const second = HubbleDevice.getDeviceToken()
    await vi.advanceTimersByTimeAsync(1_000)
    expect([await first, await second]).toEqual(['late', 'token-1'])
    expect(await HubbleDevice.getDeviceToken()).toBe('token-1')
  })

  it('6: failures give null, say why, and the next call tries again', async () => {
    await expectNoToken('init was not called')
    HubbleDevice.init({ clientId: 'zet' })
    fetchMock.mockImplementationOnce(answer({}, 500))
    await expectNoToken('the client config answered 500')
    fetchMock.mockRejectedValueOnce(new TypeError('offline'))
    await expectNoToken('the client config could not be read')
    vendor.get.mockRejectedValueOnce(Object.assign(new Error('key-1 is wrong'), { code: 'api_key_invalid' }))
    await expectNoToken('the device signal failed (api_key_invalid)')
    vendor.get.mockResolvedValueOnce('')
    await expectNoToken('the device signal came back empty')
    expect(await HubbleDevice.getDeviceToken()).toBe('token-1')
  })

  it('6: gives up on a slow config after 5 seconds and a slow vendor after 10', async () => {
    HubbleDevice.init({ clientId: 'zet' })
    fetchMock.mockImplementationOnce(() => new Promise(() => {}))
    let call = HubbleDevice.getDeviceToken()
    await vi.advanceTimersByTimeAsync(5_000)
    expect(await call).toBeNull()
    expect(warn).toHaveBeenLastCalledWith('[HubbleDevice] no device token: the client config took over 5 seconds')
    vendor.get.mockImplementationOnce(() => new Promise(() => {}))
    call = HubbleDevice.getDeviceToken()
    await vi.advanceTimersByTimeAsync(10_000)
    expect(await call).toBeNull()
    expect(warn).toHaveBeenLastCalledWith('[HubbleDevice] no device token: the device signal took over 10 seconds')
  })

  it('6: a bad init is logged and does not throw', async () => {
    HubbleDevice.init({ clientId: '' })
    HubbleDevice.init({ clientId: 'zet', environment: 'staging' as never })
    HubbleDevice.init(undefined as never)
    expect(warn).toHaveBeenCalledTimes(3)
    await expectNoToken('init was not called')
  })

  it('7: no vendor name in what the package exports or keeps', async () => {
    HubbleDevice.init({ clientId: 'zet' })
    await HubbleDevice.getDeviceToken()
    const names = [...Object.keys(await load()), ...Object.keys(HubbleDevice), ...Object.keys(sessionStorage)]
    expect(names.join()).not.toMatch(/finger|fpjs/i)
  })

  it('9: dev, prod, and prod when left out', async () => {
    for (const [environment, host] of [['dev', 'api.dev'], ['prod', 'api'], [undefined, 'api']] as const) {
      HubbleDevice.init({ clientId: `client-${environment}`, environment })
      await HubbleDevice.getDeviceToken()
      expect(fetchMock).toHaveBeenLastCalledWith(
        `https://${host}.myhubble.money/v1/client/config/minimal`,
        expect.anything()
      )
    }
  })

  it(`a reload ${keepsOnReload ? 'keeps' : 'forgets'} the token`, async () => {
    HubbleDevice.init({ clientId: 'zet' })
    await HubbleDevice.getDeviceToken()
    vi.resetModules()
    HubbleDevice = (await load()).HubbleDevice
    HubbleDevice.init({ clientId: 'zet' })
    expect(await HubbleDevice.getDeviceToken()).toBe(keepsOnReload ? 'token-1' : 'token-2')
  })
})

it('react native sends IOS on an iphone', async () => {
  vendor.os = 'ios'
  const { platform } = await import('../device-react-native/platform')
  expect(platform()).toBe('IOS')
})
