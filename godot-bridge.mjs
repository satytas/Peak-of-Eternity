#!/usr/bin/env node
// Godot Local Bridge (Zero-dependency Node.js sync watcher)
// Watches your Downloads folder for godot-bridge-patch-*.json files and writes
// Godot text files straight into this folder. No tokens required.

import { execFileSync } from 'node:child_process';
import crypto from 'node:crypto';
import fsSync from 'node:fs';
import fs from 'node:fs/promises';
import http from 'node:http';
import os from 'node:os';
import path from 'node:path';

const PORT = Number(
  process.argv.find((a) => a.startsWith('--port='))?.split('=')[1] ||
  process.env.PORT ||
  4177
);
const DOWNLOADS_ARG = process.argv
  .find((a) => a.startsWith('--downloads='))
  ?.split('=')
  .slice(1)
  .join('=');
const ROOT_DIR = path.resolve(process.cwd());
const FOLDER_NAME = path.basename(ROOT_DIR);
const MAX_FILE_BYTES = 2 * 1024 * 1024;
const MAX_PATCH_BYTES = 16 * 1024 * 1024;

function expandWindowsEnvVars(rawPath) {
  return rawPath.replace(/%([^%]+)%/g, (_, key) => process.env[key] || '');
}

function detectWindowsDownloadsDir() {
  if (process.platform !== 'win32') return null;
  try {
    const out = execFileSync(
      'reg',
      [
        'query',
        'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\User Shell Folders',
        '/v',
        '{374DE290-123F-4565-9164-39C4925E467B}',
      ],
      { encoding: 'utf8', windowsHide: true, timeout: 2000 }
    );
    const match = out.match(/REG_(?:EXPAND_)?SZ\s+(.+)$/m);
    if (match && match[1]) {
      const resolved = path.resolve(expandWindowsEnvVars(match[1].trim()));
      if (fsSync.existsSync(resolved)) return resolved;
    }
  } catch {
    // Fall back to default ~/Downloads
  }
  return null;
}

function resolveWatchDirs() {
  const dirs = new Set();
  if (DOWNLOADS_ARG) {
    dirs.add(path.resolve(DOWNLOADS_ARG));
  }
  const winDownloads = detectWindowsDownloadsDir();
  if (winDownloads) dirs.add(winDownloads);
  const homeDownloads = path.resolve(path.join(os.homedir(), 'Downloads'));
  if (fsSync.existsSync(homeDownloads) || dirs.size === 0) {
    dirs.add(homeDownloads);
  }
  return Array.from(dirs);
}

const WATCH_DIRS = resolveWatchDirs();

const IGNORED_DIRS = new Set([
  '.git', '.godot', '.import', 'node_modules', '.vs', '.vscode', '.idea',
  'build', 'builds', 'export', 'exports',
]);

const IGNORED_FILES = new Set([
  'godot-bridge.mjs',
  'godot_bridge.py',
  'Start-Godot-Bridge.bat',
  '.godot-bridge-config.json',
  '.bridge-token',
]);

const ALLOWED_EXTS = new Set([
  '.gd', '.gdshader', '.gdshaderinc', '.tscn', '.tres', '.godot', '.cfg',
  '.json', '.glsl', '.shader', '.cs', '.csproj', '.sln', '.md', '.txt',
  '.csv', '.ini', '.toml', '.yaml', '.yml', '.xml', '.uid',
]);

function sha256(buf) {
  return crypto.createHash('sha256').update(buf).digest('hex');
}

function validatePath(rawPath) {
  if (typeof rawPath !== 'string' || !rawPath.trim() || rawPath.includes('\0')) return null;
  const rel = rawPath.replace(/\\/g, '/').replace(/^\/+/, '').trim();
  if (!rel || rel.length > 512) return null;
  const parts = rel.split('/');
  for (const part of parts) {
    if (!part || part === '.' || part === '..' || IGNORED_DIRS.has(part)) return null;
  }
  const base = parts[parts.length - 1];
  if (IGNORED_FILES.has(base)) return null;
  const ext = path.extname(base).toLowerCase();
  if (!ALLOWED_EXTS.has(ext) && base !== 'project.godot' && base !== '.gdignore') return null;
  const abs = path.resolve(ROOT_DIR, rel);
  if (!abs.startsWith(ROOT_DIR + path.sep)) return null;
  return { rel, abs };
}

async function writeProjectFile(rawPath, content) {
  const checked = validatePath(rawPath);
  if (!checked || typeof content !== 'string') throw new Error('Invalid path or content');
  if (Buffer.byteLength(content, 'utf8') > MAX_FILE_BYTES) throw new Error('File too large');
  await fs.mkdir(path.dirname(checked.abs), { recursive: true });
  await fs.writeFile(checked.abs, content, 'utf8');
  const stat = await fs.stat(checked.abs);
  return { path: checked.rel, size: stat.size, mtimeMs: Math.round(stat.mtimeMs), sha256: sha256(content) };
}

// --- Downloads Patch Watcher (zero-token, validates strict Godot file paths) ---
const PATCH_FILE_RE = /^godot-bridge-patch-\d+(?: \(\d+\))?\.json$/;
const processed = new Set();
let pollBusy = false;

async function pollDownloadsForPatches() {
  if (pollBusy) return;
  pollBusy = true;
  try {
    for (const watchDir of WATCH_DIRS) {
      let names;
      try {
        names = await fs.readdir(watchDir);
      } catch {
        continue;
      }

      const patchNames = names.filter((n) => PATCH_FILE_RE.test(n)).sort();
      for (const name of patchNames) {
        const key = watchDir + '::' + name;
        if (processed.has(key)) continue;
        const fullPath = path.join(watchDir, name);
        try {
          const stat = await fs.lstat(fullPath);
          if (stat.isSymbolicLink() || !stat.isFile() || stat.size === 0 || stat.size > MAX_PATCH_BYTES) continue;

          const rawText = await fs.readFile(fullPath, 'utf8');
          const parsed = JSON.parse(rawText);
          const isValidPatch =
            parsed &&
            Array.isArray(parsed.files) &&
            (parsed.kind === 'godot-bridge-patch' || parsed.version === 1 || parsed.version === 2);

          if (!isValidPatch) continue;

          processed.add(key);
          let applied = 0;
          for (const item of parsed.files) {
            if (!item || typeof item.path !== 'string' || typeof item.content !== 'string') continue;
            try {
              const res = await writeProjectFile(item.path, item.content);
              console.log('[Synced] ' + res.path + ' (' + res.size + ' B)');
              applied++;
            } catch (err) {
              console.log('[Skipped] ' + item.path + ': ' + (err instanceof Error ? err.message : 'error'));
            }
          }

          await fs.unlink(fullPath).catch(() => {});
          console.log('[Done] Applied ' + applied + ' file(s) from ' + name);
        } catch {
          // Download may still be flushing to disk; retry on next tick
        }
      }
    }
  } finally {
    pollBusy = false;
  }
}

setInterval(() => {
  pollDownloadsForPatches().catch(() => {});
}, 250);

// --- Local Loopback HTTP Server (127.0.0.1 only, optional direct writes) ---
function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let total = 0;
    req.on('data', (chunk) => {
      total += chunk.length;
      if (total > MAX_PATCH_BYTES) {
        reject(new Error('Body too large'));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', () => {
      try {
        resolve(JSON.parse(Buffer.concat(chunks).toString('utf8') || '{}'));
      } catch {
        reject(new Error('Invalid JSON'));
      }
    });
    req.on('error', reject);
  });
}

function sendJson(res, status, data) {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.end(JSON.stringify(data));
}

const server = http.createServer(async (req, res) => {
  const origin = req.headers.origin;
  if (origin) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
  }
  res.setHeader('Access-Control-Allow-Methods', 'GET, PUT, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');
  res.setHeader('Access-Control-Allow-Private-Network', 'true');
  res.setHeader('Access-Control-Max-Age', '600');

  if (req.method === 'OPTIONS') {
    res.statusCode = 204;
    res.end();
    return;
  }

  const url = new URL(req.url || '/', 'http://127.0.0.1');

  try {
    if (req.method === 'GET' && url.pathname === '/health') {
      sendJson(res, 200, { ok: true, folderName: FOLDER_NAME, rootPath: ROOT_DIR });
      return;
    }

    if (req.method === 'POST' && url.pathname === '/apply') {
      const body = await readJsonBody(req);
      if (!Array.isArray(body?.files)) {
        sendJson(res, 400, { error: 'Expected files array' });
        return;
      }
      let applied = 0;
      for (const item of body.files) {
        if (!item || typeof item.path !== 'string' || typeof item.content !== 'string') continue;
        const result = await writeProjectFile(item.path, item.content);
        console.log('[Synced] ' + result.path + ' (' + result.size + ' B)');
        applied++;
      }
      sendJson(res, 200, { ok: true, applied });
      return;
    }

    sendJson(res, 404, { error: 'Not found' });
  } catch (err) {
    sendJson(res, 500, { error: err instanceof Error ? err.message : 'Internal error' });
  }
});

server.listen(PORT, '127.0.0.1', () => {
  console.log('');
  console.log('===============================================');
  console.log('  Godot Bridge Ready');
  console.log('===============================================');
  console.log('  Project:   ' + ROOT_DIR);
  console.log('  Watching:  ' + WATCH_DIRS.join(' | '));
  console.log('  Local:     http://127.0.0.1:' + PORT);
  console.log('===============================================');
  console.log('  Leave this window open while working.');
  console.log('  Press Ctrl+C to stop.');
  console.log('');
  pollDownloadsForPatches().catch(() => {});
});
