#!/usr/bin/env node
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { parseArgs } from 'node:util';
import { config } from '../config.js';
import { createApp, APP_NAME } from './app.js';

const { values } = parseArgs({
  options: {
    lan: { type: 'boolean' }, // let the phone app connect over Wi-Fi (token protected)
    port: { type: 'string' },
    'new-token': { type: 'boolean' },
  },
});

const lan = values.lan || process.env.STUDIO_LAN === '1';
const port = Number(values.port || process.env.PORT || 4100);
// Local only by default: this server reads and writes your project files.
const host = lan ? '0.0.0.0' : process.env.HOST || '127.0.0.1';

/** Pairing token for the phone app, kept in .studio-token so pairing survives restarts. */
function loadToken() {
  if (process.env.STUDIO_TOKEN) return process.env.STUDIO_TOKEN;
  const file = path.resolve(process.cwd(), '.studio-token');
  if (!values['new-token'] && fs.existsSync(file)) {
    const t = fs.readFileSync(file, 'utf8').trim();
    if (t.length >= 16) return t;
  }
  const t = crypto.randomBytes(18).toString('base64url');
  fs.writeFileSync(file, t + '\n', { mode: 0o600 });
  return t;
}

/** Private IPv4 addresses of this PC (Wi-Fi / Ethernet), best guess first. */
function lanAddresses() {
  const list = [];
  for (const [name, addrs] of Object.entries(os.networkInterfaces())) {
    for (const a of addrs || []) {
      if (a.family !== 'IPv4' || a.internal) continue;
      const score = /^192\.168\./.test(a.address) ? 0 : /^10\./.test(a.address) ? 1 : /^172\.(1[6-9]|2\d|3[01])\./.test(a.address) ? 2 : /^100\./.test(a.address) ? 3 : 4;
      if (/vethernet|virtualbox|vmware|docker|wsl/i.test(name)) continue;
      list.push({ name, address: a.address, score });
    }
  }
  return list.sort((x, y) => x.score - y.score);
}

const token = lan ? loadToken() : null;

const app = createApp({
  config,
  token,
  seriesDir: path.resolve(process.cwd(), process.env.SERIES_DIR || 'series'),
  webDir: path.resolve(process.cwd(), process.env.WEB_DIR || path.join('studio_app', 'build', 'web')),
});

app.listen(port, host, async () => {
  console.log(`${APP_NAME} API on http://localhost:${port}`);
  console.log(`LLM: ${config.provider}${config.model ? ` (${config.model})` : ''} | voices: ${config.ttsProvider} | output: ${config.outputDir}`);
  if (!lan) {
    console.log('\nPhone app: stop this and run "npm run server:lan" (or start-studio.bat) to connect from your phone.');
    return;
  }
  const addrs = lanAddresses();
  if (!addrs.length) {
    console.log('\nNo Wi-Fi / LAN address found. Connect this PC to the same Wi-Fi as your phone.');
    return;
  }
  const url = `http://${addrs[0].address}:${port}`;
  const pairLink = `aishortdrama://connect?url=${encodeURIComponent(url)}&token=${encodeURIComponent(token)}`;
  console.log('\n=== Connect the phone app ===');
  console.log('Open the app > Connect > Scan QR, and scan this code (phone and PC on the same Wi-Fi):\n');
  try {
    const { default: qrcode } = await import('qrcode-terminal');
    qrcode.generate(pairLink, { small: true }, (qr) => console.log(qr));
  } catch {
    console.log('(install qrcode-terminal to show a QR code: npm install)');
  }
  console.log(`Or type it in:  Server  ${url}`);
  for (const a of addrs.slice(1)) console.log(`                (also  http://${a.address}:${port}  on ${a.name})`);
  console.log(`                Token   ${token}`);
  console.log('\nKeep the token private. New token: npm run server:lan -- --new-token');
  console.log('Windows asks once to allow Node.js on "Private networks": click Allow, or the phone cannot connect.');
});
