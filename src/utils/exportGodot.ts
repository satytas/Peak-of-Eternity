import JSZip from 'jszip';

export interface GodotProjectFile {
  path: string;
  name: string;
  folder: string;
  content: string;
  lines: number;
  bytes: number;
}

const rawGodotFiles = import.meta.glob('/godot/**/*', {
  query: '?raw',
  import: 'default',
  eager: true,
}) as Record<string, string>;

export function getGodotFiles(): GodotProjectFile[] {
  return Object.entries(rawGodotFiles)
    .map(([fullPath, content]) => {
      const path = fullPath.replace(/^\/godot\//, '');
      const segments = path.split('/');
      const name = segments[segments.length - 1] ?? path;
      const folder = segments.length > 1 ? segments.slice(0, -1).join('/') : 'root';
      return {
        path,
        name,
        folder,
        content,
        lines: content.split('\n').length,
        bytes: new TextEncoder().encode(content).length,
      };
    })
    .sort((a, b) => a.path.localeCompare(b.path));
}

export async function downloadGodotProjectZip(): Promise<void> {
  const zip = new JSZip();
  const rootFolder = zip.folder('Ascent-Godot-4.4.1');
  if (!rootFolder) return;

  for (const file of getGodotFiles()) {
    rootFolder.file(file.path, file.content);
  }

  const blob = await zip.generateAsync({ type: 'blob' });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = 'Ascent-Godot-4.4.1-stable-64.zip';
  a.click();
  URL.revokeObjectURL(url);
}
