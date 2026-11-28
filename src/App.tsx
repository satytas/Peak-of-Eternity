import { useMemo, useState } from 'react';
import {
  Check,
  Copy,
  Download,
  FileCode2,
  FolderOpen,
  GitBranch,
  Keyboard,
  Search,
} from 'lucide-react';
import {
  downloadGodotProjectZip,
  getGodotFiles,
  GodotProjectFile,
} from './utils/exportGodot';

type WorkspaceTab = 'explorer' | 'sync' | 'reference';

const FOLDER_ORDER = ['root', 'scenes', 'scenes/props', 'scripts', 'scripts/shaders'];

const FOLDER_LABELS: Record<string, string> = {
  root: 'Project Root',
  scenes: 'Scenes',
  'scenes/props': 'Prop Scenes',
  scripts: 'GDScript',
  'scripts/shaders': 'Shaders',
};

const CONTROLS_ROWS = [
  { input: 'WASD / Arrow Keys', action: 'Move along terrain and ridges' },
  { input: 'Shift', action: 'Sprint' },
  { input: 'C / Ctrl', action: 'Crouch and shelter in rock alcoves' },
  { input: 'Space', action: 'Jump or wall-lunge while gripping with picks' },
  { input: 'Q / 1', action: 'Draw or sheathe Ice Picks' },
  { input: 'Left / Right Click', action: 'Alternate Left and Right Ice Picks to climb cliffs' },
  { input: 'R', action: 'Drive or retrieve Rope Piton (double-tap R to force detach)' },
  { input: 'H', action: 'Toggle Controls Reference overlay' },
  { input: 'Tab / O', action: 'Open Settings and Quick Presets' },
  { input: 'G', action: 'Toggle Dev Mode (F Fly, V Speed 1x/4x/12x, 1–4 Stage Warp)' },
  { input: 'F11', action: 'Toggle Fullscreen or Windowed mode' },
];

const SCENE_ARCHITECTURE = [
  {
    node: 'scenes/Main.tscn',
    role: 'Main world scene hosting Atmosphere, MountainWorld, Player, ClimbingGear, AudioEngine, and HUD',
  },
  {
    node: 'scenes/Player.tscn',
    role: 'First-person CharacterBody3D controller, Camera3D, and pick/rope raycasts',
  },
  {
    node: 'scenes/props/*.tscn',
    role: 'Reusable 3D props: PineTree, Boulder, ExpeditionFlag, and MonolithRuin',
  },
  {
    node: 'scripts/world.gd',
    role: '@tool procedural mountain mesh, stage transitions, and prop scatter generator',
  },
  {
    node: 'scripts/shaders/*.gdshader',
    role: 'Forward+ custom horizon curvature, distance fog, and volumetric cloud shaders',
  },
];

function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  return `${(bytes / 1024).toFixed(1)} KB`;
}

function CopyCommandBlock({ label, command }: { label: string; command: string }) {
  const [copied, setCopied] = useState(false);

  const handleCopy = async () => {
    await navigator.clipboard.writeText(command);
    setCopied(true);
    window.setTimeout(() => setCopied(false), 1800);
  };

  return (
    <div className="mt-3 flex items-center justify-between gap-4 rounded-lg border border-slate-800 bg-[#0B1017] px-4 py-2.5">
      <div className="min-w-0">
        <div className="text-xs text-slate-400">{label}</div>
        <code className="mt-0.5 block truncate font-mono text-sm text-sky-300 select-all">
          {command}
        </code>
      </div>
      <button
        type="button"
        onClick={() => void handleCopy()}
        className="inline-flex h-9 shrink-0 cursor-pointer items-center gap-1.5 rounded-md border border-slate-700 bg-slate-800/80 px-3 text-xs font-medium text-slate-200 transition-colors hover:border-slate-600 hover:bg-slate-800 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-sky-400 whitespace-nowrap"
      >
        {copied ? <Check className="h-3.5 w-3.5 text-emerald-400" /> : <Copy className="h-3.5 w-3.5" />}
        <span>{copied ? 'Copied' : 'Copy'}</span>
      </button>
    </div>
  );
}

export default function App() {
  const files = useMemo(() => getGodotFiles(), []);
  const [activeTab, setActiveTab] = useState<WorkspaceTab>('explorer');
  const [searchQuery, setSearchQuery] = useState('');
  const [selectedPath, setSelectedPath] = useState<string>(() => {
    const preferred = files.find((f) => f.path === 'project.godot') ?? files[0];
    return preferred?.path ?? '';
  });
  const [copiedFile, setCopiedFile] = useState(false);
  const [exporting, setExporting] = useState(false);

  const filteredFiles = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    if (!q) return files;
    return files.filter((file) => file.path.toLowerCase().includes(q));
  }, [files, searchQuery]);

  const groupedFiles = useMemo(() => {
    const groups = new Map<string, GodotProjectFile[]>();
    for (const file of filteredFiles) {
      const list = groups.get(file.folder) ?? [];
      list.push(file);
      groups.set(file.folder, list);
    }
    return Array.from(groups.entries()).sort(([a], [b]) => {
      const idxA = FOLDER_ORDER.indexOf(a);
      const idxB = FOLDER_ORDER.indexOf(b);
      if (idxA !== -1 && idxB !== -1) return idxA - idxB;
      if (idxA !== -1) return -1;
      if (idxB !== -1) return 1;
      return a.localeCompare(b);
    });
  }, [filteredFiles]);

  const selectedFile = useMemo(
    () => files.find((f) => f.path === selectedPath) ?? files[0] ?? null,
    [files, selectedPath]
  );

  const totalStats = useMemo(() => {
    return files.reduce(
      (acc, f) => {
        acc.lines += f.lines;
        acc.bytes += f.bytes;
        return acc;
      },
      { lines: 0, bytes: 0 }
    );
  }, [files]);

  const handleDownloadZip = async () => {
    setExporting(true);
    try {
      await downloadGodotProjectZip();
    } finally {
      window.setTimeout(() => setExporting(false), 300);
    }
  };

  const handleCopyFileContent = async () => {
    if (!selectedFile) return;
    await navigator.clipboard.writeText(selectedFile.content);
    setCopiedFile(true);
    window.setTimeout(() => setCopiedFile(false), 1800);
  };

  return (
    <div className="flex h-screen w-full flex-col bg-[#0B1017] text-slate-200">
      {/* Top Bar Contract: Breadcrumb/Wordmark — Nav Tabs — Primary Action */}
      <header className="flex h-14 shrink-0 items-center justify-between gap-8 border-b border-slate-800/90 bg-[#0F1621] px-6">
        <div className="flex items-center gap-2 text-sm font-semibold tracking-tight text-white whitespace-nowrap shrink-0">
          <span>Ascent</span>
          <span className="text-slate-600" aria-hidden="true">
            /
          </span>
          <span className="font-mono text-xs font-medium text-slate-400">godot</span>
        </div>

        <nav
          aria-label="Workspace views"
          className="flex items-center gap-1 rounded-lg border border-slate-800 bg-[#0B1017] p-1"
        >
          <button
            type="button"
            onClick={() => setActiveTab('explorer')}
            className={`inline-flex h-8 cursor-pointer items-center gap-1.5 rounded-md px-3 text-xs font-medium transition-colors whitespace-nowrap shrink-0 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-sky-400 ${
              activeTab === 'explorer'
                ? 'bg-slate-800 text-white'
                : 'text-slate-400 hover:text-slate-200'
            }`}
          >
            <FileCode2 className="h-3.5 w-3.5" />
            <span>Source Files</span>
          </button>
          <button
            type="button"
            onClick={() => setActiveTab('sync')}
            className={`inline-flex h-8 cursor-pointer items-center gap-1.5 rounded-md px-3 text-xs font-medium transition-colors whitespace-nowrap shrink-0 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-sky-400 ${
              activeTab === 'sync'
                ? 'bg-slate-800 text-white'
                : 'text-slate-400 hover:text-slate-200'
            }`}
          >
            <GitBranch className="h-3.5 w-3.5" />
            <span>GitHub Sync</span>
          </button>
          <button
            type="button"
            onClick={() => setActiveTab('reference')}
            className={`inline-flex h-8 cursor-pointer items-center gap-1.5 rounded-md px-3 text-xs font-medium transition-colors whitespace-nowrap shrink-0 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-sky-400 ${
              activeTab === 'reference'
                ? 'bg-slate-800 text-white'
                : 'text-slate-400 hover:text-slate-200'
            }`}
          >
            <Keyboard className="h-3.5 w-3.5" />
            <span>Controls &amp; Scenes</span>
          </button>
        </nav>

        <button
          type="button"
          onClick={() => void handleDownloadZip()}
          disabled={exporting}
          className="inline-flex h-9 shrink-0 cursor-pointer items-center gap-2 rounded-lg bg-sky-500 px-4 text-xs font-semibold text-slate-950 transition-colors hover:bg-sky-400 disabled:opacity-60 whitespace-nowrap focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-sky-300"
        >
          <Download className="h-3.5 w-3.5" />
          <span>{exporting ? 'Packaging...' : 'Download Godot (.zip)'}</span>
        </button>
      </header>

      {/* Main Workspace */}
      <div className="flex min-h-0 flex-1 flex-col md:flex-row">
        {/* Sidebar: Live /godot directory */}
        <aside className="flex w-full shrink-0 flex-col border-b border-slate-800/90 bg-[#0F1621] md:w-72 md:border-b-0 md:border-r">
          <div className="border-b border-slate-800/80 p-3">
            <div className="flex items-center justify-between text-xs text-slate-400">
              <span className="font-medium text-slate-300">Godot 4.4.1 Project</span>
              <span className="font-mono tabular-nums">
                {files.length} files · {formatBytes(totalStats.bytes)}
              </span>
            </div>
            <div className="relative mt-2.5">
              <Search className="pointer-events-none absolute left-2.5 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-slate-500" />
              <input
                type="text"
                value={searchQuery}
                onChange={(e) => setSearchQuery(e.target.value)}
                placeholder="Filter Godot files..."
                aria-label="Filter Godot files"
                className="h-9 w-full rounded-md border border-slate-800 bg-[#0B1017] pl-8 pr-3 text-xs text-slate-200 placeholder:text-slate-500 focus:border-sky-500/60 focus:outline-none"
              />
            </div>
          </div>

          <div className="flex-1 overflow-y-auto p-2">
            {groupedFiles.length === 0 ? (
              <div className="px-3 py-6 text-center text-xs text-slate-500">
                No files match &ldquo;{searchQuery}&rdquo;.
              </div>
            ) : (
              groupedFiles.map(([folder, items]) => (
                <div key={folder} className="mb-3">
                  <div className="flex items-center gap-1.5 px-2 py-1 text-[11px] font-semibold tracking-wide text-slate-400">
                    <FolderOpen className="h-3 w-3 text-slate-500" />
                    <span>{FOLDER_LABELS[folder] ?? folder}</span>
                  </div>
                  <ul className="mt-0.5 space-y-0.5">
                    {items.map((file) => {
                      const isSelected = activeTab === 'explorer' && selectedFile?.path === file.path;
                      return (
                        <li key={file.path}>
                          <button
                            type="button"
                            onClick={() => {
                              setSelectedPath(file.path);
                              setActiveTab('explorer');
                            }}
                            className={`flex w-full cursor-pointer items-center justify-between gap-2 rounded-md px-2.5 py-1.5 text-left text-xs transition-colors focus-visible:outline-2 focus-visible:outline-sky-400 ${
                              isSelected
                                ? 'bg-sky-500/15 text-sky-300'
                                : 'text-slate-300 hover:bg-slate-800/60 hover:text-white'
                            }`}
                          >
                            <span className="truncate font-mono text-[12px]">{file.name}</span>
                            <span className="shrink-0 font-mono text-[11px] text-slate-500 tabular-nums">
                              {file.lines}L
                            </span>
                          </button>
                        </li>
                      );
                    })}
                  </ul>
                </div>
              ))
            )}
          </div>
        </aside>

        {/* Main Viewport */}
        <main className="flex min-w-0 flex-1 flex-col overflow-hidden bg-[#0B1017]">
          {activeTab === 'explorer' && selectedFile && (
            <div className="flex h-full flex-col">
              <div className="flex flex-wrap items-center justify-between gap-4 border-b border-slate-800/90 bg-[#0F1621]/60 px-6 py-3">
                <div className="min-w-0">
                  <div className="truncate font-mono text-sm font-medium text-white">
                    godot/{selectedFile.path}
                  </div>
                  <div className="mt-0.5 flex items-center gap-2 text-xs text-slate-400 tabular-nums">
                    <span>{selectedFile.lines} lines</span>
                    <span aria-hidden="true">·</span>
                    <span>{formatBytes(selectedFile.bytes)}</span>
                    <span aria-hidden="true">·</span>
                    <span>Forward+</span>
                  </div>
                </div>
                <button
                  type="button"
                  onClick={() => void handleCopyFileContent()}
                  className="inline-flex h-9 shrink-0 cursor-pointer items-center gap-1.5 rounded-md border border-slate-700 bg-slate-800/80 px-3 text-xs font-medium text-slate-200 transition-colors hover:border-slate-600 hover:bg-slate-800 whitespace-nowrap focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-sky-400"
                >
                  {copiedFile ? (
                    <Check className="h-3.5 w-3.5 text-emerald-400" />
                  ) : (
                    <Copy className="h-3.5 w-3.5" />
                  )}
                  <span>{copiedFile ? 'Copied' : 'Copy File'}</span>
                </button>
              </div>

              <div className="flex-1 overflow-auto p-6">
                <pre className="font-mono text-[13px] leading-6 text-slate-200 select-text">
                  <code>
                    {selectedFile.content.split('\n').map((line, index) => (
                      <div key={index} className="flex hover:bg-slate-900/60">
                        <span className="mr-6 inline-block w-10 shrink-0 select-none text-right text-slate-600 tabular-nums">
                          {index + 1}
                        </span>
                        <span className="whitespace-pre-wrap break-all">{line || ' '}</span>
                      </div>
                    ))}
                  </code>
                </pre>
              </div>
            </div>
          )}

          {activeTab === 'sync' && (
            <div className="flex-1 overflow-y-auto px-6 py-8">
              <div className="mx-auto max-w-3xl space-y-8">
                <div>
                  <h1 className="text-2xl font-semibold tracking-tight text-white">
                    GitHub to Godot 4.4.1 Sync Workflow
                  </h1>
                  <p className="mt-2 text-sm leading-relaxed text-slate-400">
                    Keep this repository synced with GitHub so every script, shader, or scene change
                    made in AI Studio pulls straight into your local Godot editor without copying
                    individual files. The repository <code className="text-slate-300">.gitignore</code>{' '}
                    already excludes <code className="text-slate-300">godot/.godot/</code> cache
                    data so local editor imports will not conflict.
                  </p>
                </div>

                <div className="divide-y divide-slate-800/80 rounded-xl border border-slate-800 bg-[#0F1621]">
                  <section className="p-6">
                    <h2 className="text-base font-semibold text-white">
                      01. Push this workspace to GitHub from AI Studio
                    </h2>
                    <p className="mt-1.5 text-sm leading-relaxed text-slate-400">
                      Use the GitHub integration in AI Studio to link or create a repository and push
                      your current commit. Whenever we modify <code className="text-slate-300">/godot</code>{' '}
                      here, push the updated commit to GitHub.
                    </p>
                  </section>

                  <section className="p-6">
                    <h2 className="text-base font-semibold text-white">
                      02. Clone the repository once on your computer
                    </h2>
                    <p className="mt-1.5 text-sm leading-relaxed text-slate-400">
                      Run this one time in your local projects folder, replacing the URL with your
                      GitHub repository URL.
                    </p>
                    <CopyCommandBlock
                      label="One-time local clone"
                      command="git clone https://github.com/<your-username>/<your-repo>.git ascent-godot"
                    />
                  </section>

                  <section className="p-6">
                    <h2 className="text-base font-semibold text-white">
                      03. Open the Godot project directly inside the cloned folder
                    </h2>
                    <p className="mt-1.5 text-sm leading-relaxed text-slate-400">
                      Launch Godot 4.4.1-stable (64-bit), click <strong className="text-slate-200">Import</strong>,
                      and select <code className="text-slate-300">ascent-godot/godot/project.godot</code>.
                      Open <code className="text-slate-300">scenes/Main.tscn</code> and press{' '}
                      <strong className="text-slate-200">F5</strong> to run natively.
                    </p>
                  </section>

                  <section className="p-6">
                    <h2 className="text-base font-semibold text-white">
                      04. Pull updates after each AI Studio edit
                    </h2>
                    <p className="mt-1.5 text-sm leading-relaxed text-slate-400">
                      After pushing new changes from AI Studio to GitHub, pull inside your local
                      repo folder. Godot automatically detects and reloads modified{' '}
                      <code className="text-slate-300">.gd</code>,{' '}
                      <code className="text-slate-300">.tscn</code>, and{' '}
                      <code className="text-slate-300">.gdshader</code> files while open.
                    </p>
                    <CopyCommandBlock
                      label="Pull latest changes into Godot"
                      command="git pull origin main"
                    />
                    <CopyCommandBlock
                      label="Push edits you made inside Godot back to GitHub"
                      command='git add godot && git commit -m "Update Godot scenes" && git push origin main'
                    />
                  </section>
                </div>
              </div>
            </div>
          )}

          {activeTab === 'reference' && (
            <div className="flex-1 overflow-y-auto px-6 py-8">
              <div className="mx-auto max-w-4xl space-y-10">
                <section>
                  <h1 className="text-2xl font-semibold tracking-tight text-white">
                    Godot Scene Architecture
                  </h1>
                  <p className="mt-1.5 text-sm text-slate-400">
                    Target engine: Godot 4.4.1-stable (64-bit) · Renderer: Forward+ · Main scene:{' '}
                    <code className="text-slate-300">res://scenes/Main.tscn</code>
                  </p>

                  <div className="mt-4 overflow-hidden rounded-xl border border-slate-800 bg-[#0F1621]">
                    <table className="w-full border-collapse text-left text-sm">
                      <thead>
                        <tr className="border-b border-slate-800 text-xs font-medium text-slate-400">
                          <th className="px-4 py-3">Path</th>
                          <th className="px-4 py-3">Responsibility</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-800/70">
                        {SCENE_ARCHITECTURE.map((row) => (
                          <tr key={row.node} className="hover:bg-slate-800/30">
                            <td className="px-4 py-2.5 font-mono text-xs text-sky-300 whitespace-nowrap">
                              {row.node}
                            </td>
                            <td className="px-4 py-2.5 text-slate-300">{row.role}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </section>

                <section>
                  <h2 className="text-xl font-semibold tracking-tight text-white">
                    Player &amp; Climbing Controls
                  </h2>
                  <div className="mt-4 overflow-hidden rounded-xl border border-slate-800 bg-[#0F1621]">
                    <table className="w-full border-collapse text-left text-sm">
                      <thead>
                        <tr className="border-b border-slate-800 text-xs font-medium text-slate-400">
                          <th className="px-4 py-3">Binding</th>
                          <th className="px-4 py-3">Action</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-800/70">
                        {CONTROLS_ROWS.map((row) => (
                          <tr key={row.input} className="hover:bg-slate-800/30">
                            <td className="px-4 py-2.5 font-mono text-xs text-slate-200 whitespace-nowrap">
                              {row.input}
                            </td>
                            <td className="px-4 py-2.5 text-slate-300">{row.action}</td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </section>
              </div>
            </div>
          )}
        </main>
      </div>
    </div>
  );
}
