import { cpSync } from 'node:fs'
import { defineConfig } from 'tsup'

// every package carries its own copy of shared-js; the vendor's packages stay outside
export default defineConfig(
  ['device-web', 'device-react-native/v1', 'device-react-native/v2'].map((folder) => ({
    entry: { index: `${folder}/src/index.ts` },
    outDir: `${folder}/dist`,
    format: ['esm', 'cjs'],
    dts: true,
    clean: true,
    external: [/^@fingerprint/, 'react-native'],
    onSuccess: async () => {
      // both react native versions show the one readme on npm
      if (folder !== 'device-web') cpSync('device-react-native/README.md', `${folder}/README.md`)
    },
  }))
)
