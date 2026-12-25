/**
 * backend/server.js
 * Local HTTP & Socket.IO server initialization, dynamic port binding,
 * and lifecycle management.
 */

import http from 'http';
import fs from 'fs';
import path from 'path';
import { Server as SocketIOServer } from 'socket.io';
import { createApp } from './app.js';
import { setSessionToken, getSessionToken } from './middleware/validation.js';
import { downloadService } from './services/downloadService.js';
import { processManager } from './utils/processManager.js';
import { getTempDirectory, safeUnlink } from './utils/fileManager.js';

const PORT = parseInt(process.env.PORT || '0', 10);
const HOST = process.env.ALLOW_LAN === 'true' ? '0.0.0.0' : (process.env.HOST || '127.0.0.1');

if (process.env.SESSION_TOKEN) {
  setSessionToken(process.env.SESSION_TOKEN);
}

const app = createApp();
const server = http.createServer(app);

// Socket.IO for real-time progress events
const io = new SocketIOServer(server, {
  cors: {
    origin: '*',
    methods: ['GET', 'POST'],
  },
});

// Authenticate socket connections
io.use((socket, next) => {
  const token = socket.handshake.auth?.token || socket.handshake.query?.token;
  const expectedToken = getSessionToken();

  if (expectedToken && token !== expectedToken) {
    return next(new Error('Unauthorized socket connection'));
  }
  next();
});

io.on('connection', socket => {
  console.log(`[Socket.IO] Client connected: ${socket.id}`);

  // Send current tasks snapshot on connect
  socket.emit('download:snapshot', downloadService.getAllTasks());

  socket.on('disconnect', () => {
    console.log(`[Socket.IO] Client disconnected: ${socket.id}`);
  });
});

// Relay downloadService progress events to all connected clients
downloadService.on('progress', progressData => {
  io.emit('download:progress', progressData);
});

const runtimeInfoPath = path.join(getTempDirectory(), 'backend-runtime.json');
const EXTENSION_DISCOVERY_PORT = parseInt(process.env.EXTENSION_DISCOVERY_PORT || '48921', 10);
let discoveryServer = null;

function isExtensionOrigin(origin) {
  if (!origin || typeof origin !== 'string') return false;
  return /^(chrome-extension|moz-extension|extension):\/\/[a-z0-9._-]+$/i.test(origin.trim());
}

function startExtensionDiscoveryServer(actualPort, token) {
  if (!EXTENSION_DISCOVERY_PORT || EXTENSION_DISCOVERY_PORT <= 0) return;

  discoveryServer = http.createServer((req, res) => {
    const origin = req.headers.origin;
    if (!isExtensionOrigin(origin)) {
      res.writeHead(403, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({ error: 'Forbidden: Browser extension origin required.' }));
      return;
    }

    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
    res.setHeader('Vary', 'Origin');

    if (req.method === 'OPTIONS') {
      res.writeHead(204);
      res.end();
      return;
    }

    if (req.method === 'GET' && req.url === '/discover') {
      res.writeHead(200, { 'Content-Type': 'application/json' });
      res.end(JSON.stringify({
        service: 'YT-Downloader-Backend',
        port: actualPort,
        sessionToken: token,
      }));
      return;
    }

    res.writeHead(404, { 'Content-Type': 'application/json' });
    res.end(JSON.stringify({ error: 'Not found' }));
  });

  discoveryServer.on('error', err => {
    // Non-fatal if another instance already holds discovery port
    console.warn(`[Backend] Extension discovery port ${EXTENSION_DISCOVERY_PORT} unavailable: ${err.message}`);
  });

  discoveryServer.listen(EXTENSION_DISCOVERY_PORT, '127.0.0.1', () => {
    console.log(`[Backend] Extension discovery listening on http://127.0.0.1:${EXTENSION_DISCOVERY_PORT}/discover`);
  });
}

// Start listening strictly on 127.0.0.1
server.listen(PORT, HOST, () => {
  const address = server.address();
  const actualPort = typeof address === 'string' ? address : address.port;
  const token = getSessionToken() || '';

  // Write runtime info for auto-discovery
  try {
    fs.writeFileSync(
      runtimeInfoPath,
      JSON.stringify({ port: actualPort, sessionToken: token, timestamp: Date.now() }, null, 2),
      'utf-8'
    );
  } catch (err) {
    console.warn('[Backend] Could not write runtime info file:', err.message);
  }

  startExtensionDiscoveryServer(actualPort, token);

  console.log(`[Backend] Express server listening on http://${HOST}:${actualPort}`);
  // Structured stdout line for Electron process supervisor to parse
  console.log(`BACKEND_READY:PORT=${actualPort}:TOKEN=${token}`);
});

// Graceful shutdown logic
async function gracefulShutdown(signal) {
  console.log(`[Backend] Received ${signal}. Commencing clean shutdown...`);

  // Remove runtime discovery file
  safeUnlink(runtimeInfoPath);

  // Stop accepting new connections
  server.close(() => {
    console.log('[Backend] HTTP server closed.');
  });

  // Terminate any active media subprocesses
  processManager.shutdownAll();

  // Close discovery and socket connections
  if (discoveryServer) {
    try { discoveryServer.close(); } catch (_) {}
  }
  io.close();

  setTimeout(() => {
    console.log('[Backend] Shutdown complete. Exiting.');
    process.exit(0);
  }, 500);
}

process.on('SIGTERM', () => gracefulShutdown('SIGTERM'));
process.on('SIGINT', () => gracefulShutdown('SIGINT'));
process.on('message', msg => {
  if (msg === 'shutdown') {
    gracefulShutdown('IPC_SHUTDOWN');
  }
});
