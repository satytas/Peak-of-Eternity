import express from 'express';
import type { Request, Response } from 'express';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createServer as createViteServer } from 'vite';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const GODOT_DIR = path.resolve(__dirname, 'godot');
const PORT = 3000;

const ALLOWED_EXTENSIONS = new Set([
  '.gd',
  '.tscn',
  '.tres',
  '.gdshader',
  '.gdshaderinc',
  '.godot',
  '.cfg',
  '.svg',
  '.md',
  '.txt',
  '.json',
  '.import',
]);

const IGNORED_SEGMENTS = new Set(['.godot', '.mono', '.git', 'node_modules']);

interface GodotDiskFile {
  path: string;
  content: string;
  mtimeMs: number;
  bytes: number;
}

function resolveSafeGodotPath(rawRelPath: unknown): { relPath: string; absPath: string } | null {
  if (typeof rawRelPath !== 'string') return null;
  const normalized = rawRelPath.replace(/\\/g, '/').replace(/^\/+/, '').trim();
  if (!normalized || normalized.length > 260) return null;

  const segments = normalized.split('/');
  for (const seg of segments) {
    if (!seg || seg === '.' || seg === '..' || IGNORED_SEGMENTS.has(seg)) {
      return null;
    }
  }

  const ext = path.extname(normalized).toLowerCase();
  if (!ALLOWED_EXTENSIONS.has(ext)) {
    return null;
  }

  const absPath = path.resolve(GODOT_DIR, normalized);
  if (!absPath.startsWith(GODOT_DIR + path.sep)) {
    return null;
  }

  return { relPath: normalized, absPath };
}

function collectGodotFiles(dir: string, baseDir: string, out: GodotDiskFile[]): void {
  if (!fs.existsSync(dir)) return;
  const entries = fs.readdirSync(dir, { withFileTypes: true });
  for (const entry of entries) {
    if (IGNORED_SEGMENTS.has(entry.name)) continue;
    const fullPath = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      collectGodotFiles(fullPath, baseDir, out);
    } else if (entry.isFile()) {
      const ext = path.extname(entry.name).toLowerCase();
      if (!ALLOWED_EXTENSIONS.has(ext)) continue;
      const relPath = path.relative(baseDir, fullPath).replace(/\\/g, '/');
      const stat = fs.statSync(fullPath);
      const content = fs.readFileSync(fullPath, 'utf8');
      out.push({
        path: relPath,
        content,
        mtimeMs: stat.mtimeMs,
        bytes: Buffer.byteLength(content, 'utf8'),
      });
    }
  }
}

function isSameOriginRequest(req: Request): boolean {
  const origin = req.get('origin');
  if (!origin) return true;
  const host = req.get('x-forwarded-host') || req.get('host');
  if (!host) return false;
  try {
    return new URL(origin).host === host;
  } catch {
    return false;
  }
}

async function startServer(): Promise<void> {
  const app = express();
  app.use(express.json({ limit: '10mb' }));

  app.get('/api/godot/files', (_req: Request, res: Response) => {
    try {
      const files: GodotDiskFile[] = [];
      collectGodotFiles(GODOT_DIR, GODOT_DIR, files);
      files.sort((a, b) => a.path.localeCompare(b.path));
      res.json({ files });
    } catch (err) {
      res.status(500).json({ error: err instanceof Error ? err.message : 'Failed to read godot files' });
    }
  });

  app.post('/api/godot/sync', (req: Request, res: Response) => {
    if (process.env.NODE_ENV === 'production') {
      res.status(403).json({ error: 'Workspace write sync is only available in development mode.' });
      return;
    }

    if (!isSameOriginRequest(req)) {
      res.status(403).json({ error: 'Cross-origin write rejected.' });
      return;
    }

    const body = req.body as { files?: unknown; deletePaths?: unknown } | undefined;
    const incomingFiles = Array.isArray(body?.files) ? body.files : [];
    const deletePaths = Array.isArray(body?.deletePaths) ? body.deletePaths : [];

    if (incomingFiles.length > 250 || deletePaths.length > 250) {
      res.status(400).json({ error: 'Too many files in a single sync request.' });
      return;
    }

    let written = 0;
    let deleted = 0;

    for (const item of incomingFiles) {
      if (!item || typeof item !== 'object') continue;
      const record = item as { path?: unknown; content?: unknown };
      const resolved = resolveSafeGodotPath(record.path);
      if (!resolved || typeof record.content !== 'string' || record.content.length > 2_000_000) {
        res.status(400).json({ error: `Invalid file payload: ${String(record.path)}` });
        return;
      }

      fs.mkdirSync(path.dirname(resolved.absPath), { recursive: true });
      fs.writeFileSync(resolved.absPath, record.content, 'utf8');
      written += 1;
    }

    for (const rawPath of deletePaths) {
      const resolved = resolveSafeGodotPath(rawPath);
      if (!resolved) {
        res.status(400).json({ error: `Invalid delete path: ${String(rawPath)}` });
        return;
      }
      if (fs.existsSync(resolved.absPath)) {
        fs.unlinkSync(resolved.absPath);
        deleted += 1;
      }
    }

    res.json({ ok: true, written, deleted });
  });

  if (process.env.NODE_ENV !== 'production') {
    const vite = await createViteServer({
      server: { middlewareMode: true },
      appType: 'spa',
    });
    app.use(vite.middlewares);
  } else {
    const distDir = path.resolve(__dirname, 'dist');
    app.use(express.static(distDir));
    app.get('*', (_req: Request, res: Response) => {
      res.sendFile(path.join(distDir, 'index.html'));
    });
  }

  app.listen(PORT, '0.0.0.0', () => {
    console.log(`Godot sync server listening on http://0.0.0.0:${PORT}`);
  });
}

void startServer();
