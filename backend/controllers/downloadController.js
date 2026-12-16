/**
 * backend/controllers/downloadController.js
 * Controls download creation, progress queries, cancellation, and history.
 */

import fs from 'fs';
import path from 'path';
import { spawn } from 'child_process';
import { downloadService } from '../services/downloadService.js';

function isPathInsideDir(targetPath, baseDir) {
  if (!baseDir) return false;
  const resolvedBase = path.resolve(baseDir);
  const rel = path.relative(resolvedBase, targetPath);
  return rel !== '' && !rel.startsWith('..') && !path.isAbsolute(rel);
}

function resolveAllowedOutputPath(filePath) {
  if (!filePath || typeof filePath !== 'string') return null;
  const resolved = path.resolve(filePath);
  const settingsDir = downloadService.getSettings()?.downloadDirectory;

  if (isPathInsideDir(resolved, settingsDir)) {
    return resolved;
  }

  const knownTasks = downloadService.getAllTasks();
  if (knownTasks.some(t => t.outputPath && path.resolve(t.outputPath) === resolved)) {
    return resolved;
  }

  const history = downloadService.getHistory();
  if (history.some(h => h.outputPath && path.resolve(h.outputPath) === resolved)) {
    return resolved;
  }

  return null;
}

function spawnDetached(command, args, options = {}) {
  const child = spawn(command, args, {
    detached: true,
    stdio: 'ignore',
    windowsHide: false,
    shell: false,
    ...options,
  });
  child.unref();
}

export async function createDownload(req, res, next) {
  try {
    const task = await downloadService.createDownloadTask(req.validatedDownload);
    res.status(201).json({
      success: true,
      message: 'Download task created and enqueued.',
      data: task,
    });
  } catch (err) {
    next(err);
  }
}

export function cancelDownload(req, res, next) {
  try {
    const { id } = req.params;
    const canceled = downloadService.cancelTask(id);

    if (!canceled) {
      return res.status(404).json({
        success: false,
        error: `Task ${id} not found or already completed.`,
      });
    }

    res.json({
      success: true,
      message: `Task ${id} has been canceled.`,
    });
  } catch (err) {
    next(err);
  }
}

export function getDownloadStatus(req, res, next) {
  try {
    const { id } = req.params;
    const task = downloadService.getTask(id);

    if (!task) {
      return res.status(404).json({
        success: false,
        error: `Task ${id} not found.`,
      });
    }

    res.json({
      success: true,
      data: task,
    });
  } catch (err) {
    next(err);
  }
}

export function downloadCompletedFile(req, res, next) {
  try {
    const { id } = req.params;
    const task = downloadService.getTask(id);
    const historyItem = downloadService.getHistory().find((h) => h.id === id);
    const outputPath = task?.outputPath || historyItem?.outputPath;

    if (!outputPath) {
      return res.status(404).json({
        success: false,
        error: `Completed file for task ${id} was not found.`,
      });
    }

    const resolved = path.resolve(outputPath);
    if (!fs.existsSync(resolved)) {
      return res.status(404).json({
        success: false,
        error: 'Downloaded file no longer exists on disk.',
      });
    }

    res.download(resolved, path.basename(resolved));
  } catch (err) {
    next(err);
  }
}

export function getAllDownloads(req, res, next) {
  try {
    const tasks = downloadService.getAllTasks();
    res.json({
      success: true,
      data: tasks,
    });
  } catch (err) {
    next(err);
  }
}

export function getDownloadHistory(req, res, next) {
  try {
    const history = downloadService.getHistory();
    res.json({
      success: true,
      data: history,
    });
  } catch (err) {
    next(err);
  }
}

export function deleteHistoryItem(req, res, next) {
  try {
    const { id } = req.params;
    const history = downloadService.deleteHistoryItem(id);
    res.json({
      success: true,
      data: history,
    });
  } catch (err) {
    next(err);
  }
}

export function clearDownloadHistory(req, res, next) {
  try {
    const history = downloadService.clearHistory();
    res.json({
      success: true,
      data: history,
    });
  } catch (err) {
    next(err);
  }
}

export function openFile(req, res, next) {
  try {
    const { filePath } = req.body || {};
    const resolved = resolveAllowedOutputPath(filePath);
    if (!resolved) {
      return res.status(403).json({
        success: false,
        error: 'Access denied: file path is outside allowed download locations.',
      });
    }

    if (!fs.existsSync(resolved)) {
      return res.status(404).json({
        success: false,
        error: 'Downloaded file was not found on disk.',
      });
    }

    if (process.platform === 'win32') {
      spawnDetached('explorer.exe', [resolved]);
    } else if (process.platform === 'darwin') {
      spawnDetached('open', [resolved]);
    } else {
      spawnDetached('xdg-open', [resolved]);
    }

    res.json({ success: true });
  } catch (err) {
    next(err);
  }
}

export function openFolder(req, res, next) {
  try {
    const { filePath } = req.body || {};
    const resolved = resolveAllowedOutputPath(filePath);
    if (!resolved) {
      return res.status(403).json({
        success: false,
        error: 'Access denied: folder path is outside allowed download locations.',
      });
    }

    const fileExists = fs.existsSync(resolved);
    const parentDir = path.dirname(resolved);
    if (!fileExists && !fs.existsSync(parentDir)) {
      return res.status(404).json({
        success: false,
        error: 'Containing folder was not found on disk.',
      });
    }

    if (process.platform === 'win32') {
      if (fileExists && !resolved.includes('"')) {
        spawnDetached('explorer.exe', [`/select,"${resolved}"`], {
          windowsVerbatimArguments: true,
        });
      } else {
        spawnDetached('explorer.exe', [fileExists ? resolved : parentDir]);
      }
    } else if (process.platform === 'darwin') {
      spawnDetached('open', fileExists ? ['-R', resolved] : [parentDir]);
    } else {
      spawnDetached('xdg-open', [parentDir]);
    }

    res.json({ success: true });
  } catch (err) {
    next(err);
  }
}

