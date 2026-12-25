/**
 * backend/app.js
 * Express application configuration and route registration.
 */

import express from 'express';
import cors from 'cors';
import metadataRoutes from './routes/metadataRoutes.js';
import downloadRoutes from './routes/downloadRoutes.js';
import settingsRoutes from './routes/settingsRoutes.js';
import { errorHandler } from './middleware/errorHandler.js';

export function isAllowedLocalOrigin(origin) {
  if (!origin || origin === 'null') return true;
  return (
    origin.startsWith('http://127.0.0.1') ||
    origin.startsWith('http://localhost') ||
    origin.startsWith('file://') ||
    origin.startsWith('chrome-extension://') ||
    origin.startsWith('moz-extension://') ||
    origin.startsWith('extension://')
  );
}

export function createApp() {
  const app = express();

  // Permissive local CORS allowing Electron, localhost, and browser extensions
  app.use(cors({
    origin: (origin, callback) => {
      if (isAllowedLocalOrigin(origin)) {
        return callback(null, true);
      }
      return callback(null, false);
    },
    credentials: true,
    methods: ['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS'],
    allowedHeaders: ['Content-Type', 'x-session-token', 'Authorization'],
  }));

  app.use(express.json({ limit: '2mb' }));
  app.use(express.urlencoded({ extended: true, limit: '2mb' }));

  // Unauthenticated health check endpoint
  app.get('/api/health', (req, res) => {
    res.json({
      status: 'ok',
      service: 'YT-Downloader-Backend',
      pid: process.pid,
      uptime: process.uptime(),
      timestamp: new Date().toISOString(),
    });
  });

  // Main application routes
  app.use('/api/metadata', metadataRoutes);
  app.use('/api/downloads', downloadRoutes);
  app.use('/api/settings', settingsRoutes);

  // Centralized error handler
  app.use(errorHandler);

  return app;
}
