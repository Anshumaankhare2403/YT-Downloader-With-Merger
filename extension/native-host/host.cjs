/**
 * extension/native-host/host.cjs
 * Chrome/Edge Native Messaging host that verifies or launches the
 * YT Downloader Node.js backend (yt-dlp + FFmpeg) silently on demand.
 */

const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const crypto = require('crypto');
const { spawn } = require('child_process');

const DISCOVERY_PORT = 48921;
const TEMP_DIR = path.join(os.tmpdir(), 'yt-downloader-temp');
const RUNTIME_INFO_PATH = path.join(TEMP_DIR, 'backend-runtime.json');
const BACKEND_LOG_PATH = path.join(TEMP_DIR, 'native-backend.log');

function sendNativeMessage(obj) {
  const json = Buffer.from(JSON.stringify(obj), 'utf8');
  const header = Buffer.alloc(4);
  header.writeUInt32LE(json.length, 0);
  process.stdout.write(Buffer.concat([header, json]));
}

function readNativeMessages(onMessage) {
  let buf = Buffer.alloc(0);
  process.stdin.on('data', (chunk) => {
    buf = Buffer.concat([buf, chunk]);
    while (buf.length >= 4) {
      const msgLen = buf.readUInt32LE(0);
      if (buf.length < 4 + msgLen) break;
      const body = buf.subarray(4, 4 + msgLen).toString('utf8');
      buf = buf.subarray(4 + msgLen);
      try {
        onMessage(JSON.parse(body));
      } catch (err) {
        sendNativeMessage({ ok: false, error: `Invalid native request JSON: ${err.message}` });
      }
    }
  });
}

function httpGetJson(url, headers = {}, timeoutMs = 1500) {
  return new Promise((resolve, reject) => {
    const req = http.get(url, { headers, timeout: timeoutMs }, (res) => {
      let data = '';
      res.on('data', (c) => { data += c; });
      res.on('end', () => {
        if (res.statusCode < 200 || res.statusCode >= 300) {
          return reject(new Error(`HTTP ${res.statusCode}`));
        }
        try {
          resolve(JSON.parse(data));
        } catch (err) {
          reject(err);
        }
      });
    });
    req.on('error', reject);
    req.on('timeout', () => {
      req.destroy(new Error('Request timeout'));
    });
  });
}

async function checkRunningBackend() {
  // 1. Check discovery endpoint first
  try {
    const disc = await httpGetJson(
      `http://127.0.0.1:${DISCOVERY_PORT}/discover`,
      { Origin: 'chrome-extension://hmafldmkheicfepbdkfmpnbecbpjiahk' },
      1000
    );
    if (disc && disc.port) {
      const health = await httpGetJson(`http://127.0.0.1:${disc.port}/api/health`, {}, 1000);
      if (health && health.status === 'ok') {
        return { port: disc.port, sessionToken: disc.sessionToken || '' };
      }
    }
  } catch (_) {}

  // 2. Check runtime file fallback
  try {
    if (fs.existsSync(RUNTIME_INFO_PATH)) {
      const runtime = JSON.parse(fs.readFileSync(RUNTIME_INFO_PATH, 'utf8'));
      if (runtime && runtime.port) {
        const health = await httpGetJson(`http://127.0.0.1:${runtime.port}/api/health`, {}, 1000);
        if (health && health.status === 'ok') {
          return { port: runtime.port, sessionToken: runtime.sessionToken || '' };
        }
      }
    }
  } catch (_) {}

  // 3. Check standalone default port 5000
  try {
    const health = await httpGetJson('http://127.0.0.1:5000/api/health', {}, 1000);
    if (health && health.status === 'ok') {
      return { port: 5000, sessionToken: '' };
    }
  } catch (_) {}

  return null;
}

function resolveBackendTarget() {
  if (process.env.YT_BACKEND_SERVER && fs.existsSync(process.env.YT_BACKEND_SERVER)) {
    return {
      serverScript: process.env.YT_BACKEND_SERVER,
      isPackaged: process.env.YT_IS_PACKAGED === 'true',
      execBinary: process.env.YT_EXEC_BINARY || process.execPath,
    };
  }

  const devServer = path.resolve(__dirname, '..', '..', 'backend', 'server.js');
  if (fs.existsSync(devServer)) {
    return {
      serverScript: devServer,
      isPackaged: false,
      execBinary: process.execPath,
    };
  }

  // Packaged Electron layout: resources/native-host/host.cjs -> resources/app.asar/backend/server.js
  const asarServer = path.resolve(__dirname, '..', 'app.asar', 'backend', 'server.js');
  const packagedExe = path.resolve(__dirname, '..', '..', 'YT-Downloader.exe');
  if (fs.existsSync(asarServer)) {
    return {
      serverScript: asarServer,
      isPackaged: true,
      execBinary: fs.existsSync(packagedExe) ? packagedExe : process.execPath,
    };
  }

  throw new Error('Could not locate YT Downloader backend server script.');
}

async function ensureBackendRunning() {
  const existing = await checkRunningBackend();
  if (existing) {
    return { ok: true, ...existing, reused: true };
  }

  const { serverScript, isPackaged, execBinary } = resolveBackendTarget();
  const sessionToken = crypto.randomBytes(32).toString('hex');

  if (!fs.existsSync(TEMP_DIR)) {
    fs.mkdirSync(TEMP_DIR, { recursive: true });
  }

  const logFd = fs.openSync(BACKEND_LOG_PATH, 'a');
  const child = spawn(execBinary, [serverScript], {
    detached: true,
    stdio: ['ignore', logFd, logFd],
    windowsHide: true,
    env: {
      ...process.env,
      PORT: '0',
      SESSION_TOKEN: sessionToken,
      IS_PACKAGED: isPackaged ? 'true' : 'false',
      ELECTRON_RUN_AS_NODE: '1',
    },
  });
  child.unref();
  try { fs.closeSync(logFd); } catch (_) {}

  const deadline = Date.now() + 10000;
  while (Date.now() < deadline) {
    await new Promise((r) => setTimeout(r, 200));
    const ready = await checkRunningBackend();
    if (ready) {
      return { ok: true, ...ready, reused: false };
    }
  }

  throw new Error('Backend process started, but readiness check timed out.');
}

readNativeMessages(async (msg) => {
  try {
    const action = msg && msg.action ? msg.action : 'ensure_backend';
    if (action === 'ping') {
      const existing = await checkRunningBackend();
      sendNativeMessage({ ok: true, running: Boolean(existing), ...(existing || {}) });
      return;
    }

    if (action === 'ensure_backend') {
      const result = await ensureBackendRunning();
      sendNativeMessage(result);
      return;
    }

    sendNativeMessage({ ok: false, error: `Unknown action: ${action}` });
  } catch (err) {
    sendNativeMessage({ ok: false, error: err.message || 'Native host failed.' });
  }
});
