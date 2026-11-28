import JSZip from 'jszip';

export interface GodotFileRecord {
  path: string;
  content: string;
  mtimeMs?: number;
  bytes: number;
}

export type SyncStateKind =
  | 'synced'
  | 'ai_updated'
  | 'pc_updated'
  | 'ai_only'
  | 'pc_only'
  | 'conflict';

export interface FileDiffItem {
  path: string;
  state: SyncStateKind;
  aiContent?: string;
  pcContent?: string;
}

export interface DirectoryPickerWindow extends Window {
  showDirectoryPicker?: (options?: {
    id?: string;
    mode?: 'read' | 'readwrite';
  }) => Promise<FileSystemDirectoryHandleWithPerms>;
}

export interface FileSystemDirectoryHandleWithPerms extends FileSystemDirectoryHandle {
  queryPermission(desc: { mode: 'read' | 'readwrite' }): Promise<PermissionState>;
  requestPermission(desc: { mode: 'read' | 'readwrite' }): Promise<PermissionState>;
}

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

const IGNORED_DIRS = new Set(['.godot', '.mono', '.git', 'node_modules']);
const IDB_NAME = 'peak-of-eternity-godot-sync';
const IDB_STORE = 'directory_handles';
const IDB_KEY = 'godot_dir';
const BASELINE_STORAGE_KEY = 'poe_godot_sync_baseline_v1';

function hasAllowedExtension(filename: string): boolean {
  const dot = filename.lastIndexOf('.');
  if (dot === -1) return false;
  return ALLOWED_EXTENSIONS.has(filename.slice(dot).toLowerCase());
}

export function hashContent(content: string): string {
  let h1 = 0xdeadbeef;
  let h2 = 0x41c6ce57;
  for (let i = 0; i < content.length; i += 1) {
    const ch = content.charCodeAt(i);
    h1 = Math.imul(h1 ^ ch, 2654435761);
    h2 = Math.imul(h2 ^ ch, 1597334677);
  }
  h1 = Math.imul(h1 ^ (h1 >>> 16), 2246822507) ^ Math.imul(h2 ^ (h2 >>> 13), 3266489909);
  h2 = Math.imul(h2 ^ (h2 >>> 16), 2246822507) ^ Math.imul(h1 ^ (h1 >>> 13), 3266489909);
  return `${(h2 >>> 0).toString(16).padStart(8, '0')}${(h1 >>> 0).toString(16).padStart(8, '0')}:${content.length}`;
}

export function loadBaselineHashes(): Record<string, string> {
  try {
    const raw = localStorage.getItem(BASELINE_STORAGE_KEY);
    if (!raw) return {};
    const parsed = JSON.parse(raw) as unknown;
    return parsed && typeof parsed === 'object' ? (parsed as Record<string, string>) : {};
  } catch {
    return {};
  }
}

export function saveBaselineHashes(hashes: Record<string, string>): void {
  try {
    localStorage.setItem(BASELINE_STORAGE_KEY, JSON.stringify(hashes));
  } catch {
    // Ignore storage quota errors
  }
}

function openHandleDb(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const req = indexedDB.open(IDB_NAME, 1);
    req.onupgradeneeded = () => {
      if (!req.result.objectStoreNames.contains(IDB_STORE)) {
        req.result.createObjectStore(IDB_STORE);
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
}

export async function loadSavedDirectoryHandle(): Promise<FileSystemDirectoryHandleWithPerms | null> {
  try {
    const db = await openHandleDb();
    return await new Promise((resolve, reject) => {
      const tx = db.transaction(IDB_STORE, 'readonly');
      const req = tx.objectStore(IDB_STORE).get(IDB_KEY);
      req.onsuccess = () => resolve((req.result as FileSystemDirectoryHandleWithPerms) ?? null);
      req.onerror = () => reject(req.error);
    });
  } catch {
    return null;
  }
}

export async function saveDirectoryHandle(handle: FileSystemDirectoryHandleWithPerms): Promise<void> {
  try {
    const db = await openHandleDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(IDB_STORE, 'readwrite');
      const req = tx.objectStore(IDB_STORE).put(handle, IDB_KEY);
      req.onsuccess = () => resolve();
      req.onerror = () => reject(req.error);
    });
  } catch {
    // Ignore IndexedDB errors
  }
}

export async function clearSavedDirectoryHandle(): Promise<void> {
  try {
    const db = await openHandleDb();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(IDB_STORE, 'readwrite');
      const req = tx.objectStore(IDB_STORE).delete(IDB_KEY);
      req.onsuccess = () => resolve();
      req.onerror = () => reject(req.error);
    });
  } catch {
    // Ignore IndexedDB errors
  }
}

export async function verifyFolderPermission(
  handle: FileSystemDirectoryHandleWithPerms,
  requestIfNeeded: boolean
): Promise<boolean> {
  const current = await handle.queryPermission({ mode: 'readwrite' });
  if (current === 'granted') return true;
  if (!requestIfNeeded) return false;
  const requested = await handle.requestPermission({ mode: 'readwrite' });
  return requested === 'granted';
}

export async function resolveGodotRootHandle(
  handle: FileSystemDirectoryHandleWithPerms
): Promise<FileSystemDirectoryHandleWithPerms> {
  try {
    await handle.getFileHandle('project.godot');
    return handle;
  } catch {
    // If user selected the parent repo folder, check for a "godot" subfolder containing project.godot
    try {
      const sub = (await handle.getDirectoryHandle('godot')) as FileSystemDirectoryHandleWithPerms;
      await sub.getFileHandle('project.godot');
      return sub;
    } catch {
      throw new Error(
        `No project.godot found in "${handle.name}" (or a "godot" subfolder). Select the godot folder that contains project.godot.`
      );
    }
  }
}

export async function readLocalGodotFiles(
  rootHandle: FileSystemDirectoryHandleWithPerms
): Promise<GodotFileRecord[]> {
  const out: GodotFileRecord[] = [];

  async function walk(dir: FileSystemDirectoryHandleWithPerms, prefix: string): Promise<void> {
    for await (const [name, entry] of dir.entries()) {
      if (IGNORED_DIRS.has(name)) continue;
      const relPath = prefix ? `${prefix}/${name}` : name;
      if (entry.kind === 'directory') {
        await walk(entry as FileSystemDirectoryHandleWithPerms, relPath);
      } else if (entry.kind === 'file' && hasAllowedExtension(name)) {
        const file = await (entry as FileSystemFileHandle).getFile();
        const content = await file.text();
        out.push({
          path: relPath,
          content,
          mtimeMs: file.lastModified,
          bytes: file.size,
        });
      }
    }
  }

  await walk(rootHandle, '');
  out.sort((a, b) => a.path.localeCompare(b.path));
  return out;
}

export async function writeFileToLocalFolder(
  rootHandle: FileSystemDirectoryHandleWithPerms,
  relPath: string,
  content: string
): Promise<void> {
  const parts = relPath.split('/').filter(Boolean);
  const fileName = parts.pop();
  if (!fileName) return;

  let currentDir = rootHandle;
  for (const folder of parts) {
    currentDir = (await currentDir.getDirectoryHandle(folder, {
      create: true,
    })) as FileSystemDirectoryHandleWithPerms;
  }

  const fileHandle = await currentDir.getFileHandle(fileName, { create: true });
  const writable = await fileHandle.createWritable();
  await writable.write(content);
  await writable.close();
}

export function computeSyncDiff(
  aiFiles: GodotFileRecord[],
  pcFiles: GodotFileRecord[],
  baseline: Record<string, string>
): FileDiffItem[] {
  const aiMap = new Map(aiFiles.map((f) => [f.path, f]));
  const pcMap = new Map(pcFiles.map((f) => [f.path, f]));
  const allPaths = Array.from(new Set([...aiMap.keys(), ...pcMap.keys()])).sort();

  const items: FileDiffItem[] = [];
  for (const filePath of allPaths) {
    const ai = aiMap.get(filePath);
    const pc = pcMap.get(filePath);

    if (ai && !pc) {
      items.push({ path: filePath, state: 'ai_only', aiContent: ai.content });
      continue;
    }
    if (!ai && pc) {
      items.push({ path: filePath, state: 'pc_only', pcContent: pc.content });
      continue;
    }
    if (ai && pc) {
      const aiHash = hashContent(ai.content);
      const pcHash = hashContent(pc.content);
      if (aiHash === pcHash) {
        items.push({ path: filePath, state: 'synced', aiContent: ai.content, pcContent: pc.content });
        continue;
      }

      const baseHash = baseline[filePath];
      if (!baseHash) {
        // No baseline yet — if AI has content and PC differs, flag as ai_updated when pushing or conflict if user wants manual choice
        items.push({ path: filePath, state: 'conflict', aiContent: ai.content, pcContent: pc.content });
      } else if (pcHash === baseHash && aiHash !== baseHash) {
        items.push({ path: filePath, state: 'ai_updated', aiContent: ai.content, pcContent: pc.content });
      } else if (aiHash === baseHash && pcHash !== baseHash) {
        items.push({ path: filePath, state: 'pc_updated', aiContent: ai.content, pcContent: pc.content });
      } else {
        items.push({ path: filePath, state: 'conflict', aiContent: ai.content, pcContent: pc.content });
      }
    }
  }

  return items;
}

export async function fetchAiStudioGodotFiles(): Promise<GodotFileRecord[]> {
  const res = await fetch('/api/godot/files', { cache: 'no-store' });
  if (!res.ok) {
    throw new Error(`Failed to fetch workspace files (${res.status})`);
  }
  const data = (await res.json()) as { files: GodotFileRecord[] };
  return data.files;
}

export async function pushFilesToAiStudio(
  files: Array<{ path: string; content: string }>
): Promise<{ written: number }> {
  const res = await fetch('/api/godot/sync', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ files }),
  });
  if (!res.ok) {
    const err = (await res.json().catch(() => ({}))) as { error?: string };
    throw new Error(err.error ?? `Sync failed (${res.status})`);
  }
  return (await res.json()) as { written: number };
}

export async function downloadLiveGodotZip(): Promise<void> {
  const files = await fetchAiStudioGodotFiles();
  const zip = new JSZip();
  const root = zip.folder('Peak-of-Eternity-Godot');
  if (!root) return;

  for (const file of files) {
    root.file(file.path, file.content);
  }

  const blob = await zip.generateAsync({ type: 'blob' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = 'Peak-of-Eternity-Godot.zip';
  a.click();
  URL.revokeObjectURL(url);
}
