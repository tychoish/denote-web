import { defineConfig } from '@playwright/test';
export default defineConfig({testDir:'test/browser',testMatch:'**/*.pw.mjs',workers:1,timeout:20000,use:{launchOptions:{executablePath:process.env.CHROMIUM_PATH || '/usr/bin/chromium',args:['--no-sandbox']}}});
