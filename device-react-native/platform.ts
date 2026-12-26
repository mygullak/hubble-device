import { Platform } from 'react-native'
import type { Platform as HubblePlatform } from '../shared-js/DeviceConfigClient'

export const platform = (): HubblePlatform =>
  Platform.OS === 'ios' ? 'IOS' : Platform.OS === 'android' ? 'ANDROID' : 'WEB'
