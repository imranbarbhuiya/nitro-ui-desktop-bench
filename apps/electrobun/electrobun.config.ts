import type { ElectrobunConfig } from 'electrobun'

export default {
  app: {
    name: 'BenchElectrobun',
    identifier: 'dev.bench.electrobun',
    version: '1.0.0',
  },
  build: {
    mainProcess: 'bun',
    bun: {
      entrypoint: 'src/bun/index.ts',
    },
    views: {},
    copy: {
      '../web/dist': 'views/mainview',
    },
    mac: {
      bundleCEF: false,
      defaultRenderer: 'native',
      codesign: false,
      notarize: false,
    },
    linux: {
      bundleCEF: false,
    },
    win: {
      bundleCEF: false,
    },
  },
  runtime: {
    exitOnLastWindowClosed: true,
  },
} satisfies ElectrobunConfig
