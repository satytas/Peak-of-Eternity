import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  ArrowDownToLine,
  ArrowUpFromLine,
  Download,
  ExternalLink,
  FolderCheck,
  FolderOpen,
  RefreshCw,
  Unlink,
} from 'lucide-react';
import {
  clearSavedDirectoryHandle,
  computeSyncDiff,
  DirectoryPickerWindow,
  downloadLiveGodotZip,
  fetchAiStudioGodotFiles,
  FileDiffItem,
  FileSystemDirectoryHandleWithPerms,
  GodotFileRecord,
  hashContent,
  loadBaselineHashes,
  loadSavedDirectoryHandle,
  pushFilesToAiStudio,
  readLocalGodotFiles,
  resolveGodotRootHandle,
  saveBaselineHashes,
  saveDirectoryHandle,
  SyncStateKind,
  verifyFolderPermission,
  writeFileToLocalFolder,
} from './utils/localFolderSync';

const STATE_LABELS: Record<SyncStateKind, { label: string; className: string }> = {
  synced: { label: 'In sync', className: 'text-slate-500' },
  ai_updated: { label: 'Updated in AI Studio', className: 'text-sky-400' },
  ai_only: { label: 'New in AI Studio', className: 'text-sky-400' },
  pc_updated: { label: 'Edited on PC', className: 'text-amber-400' },
  pc_only: { label: 'New on PC', className: 'text-amber-400' },
  conflict: { label: 'Differs (choose direction)', className: 'text-rose-400' },
};

export default function App() {
  const [dirHandle, setDirHandle] = useState<FileSystemDirectoryHandleWithPerms | null>(null);
  const [savedHandleAvailable, setSavedHandleAvailable] = useState<string | null>(null);
  const [aiFiles, setAiFiles] = useState<GodotFileRecord[]>([]);
  const [pcFiles, setPcFiles] = useState<GodotFileRecord[]>([]);
  const [baseline, setBaseline] = useState<Record<string, string>>(() => loadBaselineHashes());
  const [autoSync, setAutoSync] = useState(false);
  const [busy, setBusy] = useState(false);
  const [statusMessage, setStatusMessage] = useState<string | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  const isIframe = useMemo(() => {
    try {
      return window.self !== window.top;
    } catch {
      return true;
    }
  }, []);

  const supportsDirectoryPicker = useMemo(
    () => typeof (window as DirectoryPickerWindow).showDirectoryPicker === 'function',
    []
  );

  const busyRef = useRef(false);
  busyRef.current = busy;

  const refreshDiff = useCallback(
    async (activeHandle: FileSystemDirectoryHandleWithPerms | null = dirHandle) => {
      try {
        const nextAi = await fetchAiStudioGodotFiles();
        setAiFiles(nextAi);

        if (activeHandle) {
          const nextPc = await readLocalGodotFiles(activeHandle);
          setPcFiles(nextPc);
        }
        setErrorMessage(null);
        return nextAi;
      } catch (err) {
        setErrorMessage(err instanceof Error ? err.message : 'Failed to refresh files.');
        return null;
      }
    },
    [dirHandle]
  );

  // Restore saved folder handle if already granted
  useEffect(() => {
    let cancelled = false;
    async function init() {
      const nextAi = await fetchAiStudioGodotFiles().catch(() => []);
      if (!cancelled) setAiFiles(nextAi);

      const saved = await loadSavedDirectoryHandle();
      if (!saved || cancelled) return;

      const granted = await verifyFolderPermission(saved, false).catch(() => false);
      if (cancelled) return;

      if (granted) {
        const resolved = await resolveGodotRootHandle(saved).catch(() => null);
        if (!resolved || cancelled) return;
        if (resolved !== saved) {
          await saveDirectoryHandle(resolved);
        }
        setDirHandle(resolved);
        const nextPc = await readLocalGodotFiles(resolved).catch(() => []);
        if (!cancelled) setPcFiles(nextPc);
      } else {
        setSavedHandleAvailable(saved.name);
      }
    }
    void init();
    return () => {
      cancelled = true;
    };
  }, []);

  const diffItems = useMemo<FileDiffItem[]>(() => {
    if (!dirHandle) return [];
    return computeSyncDiff(aiFiles, pcFiles, baseline);
  }, [aiFiles, pcFiles, baseline, dirHandle]);

  const counts = useMemo(() => {
    let aiPending = 0;
    let pcPending = 0;
    let conflicts = 0;
    for (const item of diffItems) {
      if (item.state === 'ai_updated' || item.state === 'ai_only') aiPending += 1;
      else if (item.state === 'pc_updated' || item.state === 'pc_only') pcPending += 1;
      else if (item.state === 'conflict') conflicts += 1;
    }
    return { aiPending, pcPending, conflicts };
  }, [diffItems]);

  const handleLinkFolder = async () => {
    setErrorMessage(null);
    setStatusMessage(null);
    const picker = (window as DirectoryPickerWindow).showDirectoryPicker;
    if (!picker) {
      setErrorMessage('This browser does not support folder linking. Use Chrome or Edge.');
      return;
    }

    try {
      const picked = await picker({ id: 'peak-of-eternity-godot', mode: 'readwrite' });
      const handle = await resolveGodotRootHandle(picked);
      await saveDirectoryHandle(handle);
      setDirHandle(handle);
      setSavedHandleAvailable(null);
      await refreshDiff(handle);
      setStatusMessage(
        picked !== handle
          ? `Found project.godot inside "${picked.name}/godot" and linked it.`
          : `Linked local folder "${handle.name}".`
      );
    } catch (err) {
      if (err instanceof DOMException && err.name === 'AbortError') return;
      if (err instanceof DOMException && err.name === 'SecurityError') {
        setErrorMessage(
          'Browser security blocks folder linking inside an iframe. Click "Open in new tab" on the AI Studio preview bar first.'
        );
        return;
      }
      setErrorMessage(err instanceof Error ? err.message : 'Could not open local folder.');
    }
  };

  const handleReconnectSaved = async () => {
    setErrorMessage(null);
    const saved = await loadSavedDirectoryHandle();
    if (!saved) {
      setSavedHandleAvailable(null);
      return;
    }
    try {
      const granted = await verifyFolderPermission(saved, true);
      if (granted) {
        const resolved = await resolveGodotRootHandle(saved);
        if (resolved !== saved) {
          await saveDirectoryHandle(resolved);
        }
        setDirHandle(resolved);
        setSavedHandleAvailable(null);
        await refreshDiff(resolved);
        setStatusMessage(`Reconnected "${resolved.name}".`);
      }
    } catch (err) {
      setErrorMessage(err instanceof Error ? err.message : 'Permission request failed.');
    }
  };

  const handleUnlink = async () => {
    setAutoSync(false);
    setDirHandle(null);
    setPcFiles([]);
    setSavedHandleAvailable(null);
    await clearSavedDirectoryHandle();
    setStatusMessage('Unlinked local folder.');
  };

  const pushAiToPc = useCallback(
    async (includeConflicts: boolean) => {
      if (!dirHandle || busyRef.current) return;
      setBusy(true);
      setErrorMessage(null);
      try {
        const latestAi = await fetchAiStudioGodotFiles();
        const latestPc = await readLocalGodotFiles(dirHandle);
        const currentDiff = computeSyncDiff(latestAi, latestPc, baseline);

        const toWrite = currentDiff.filter(
          (d) =>
            d.state === 'ai_updated' ||
            d.state === 'ai_only' ||
            (includeConflicts && d.state === 'conflict')
        );

        if (toWrite.length === 0) {
          setAiFiles(latestAi);
          setPcFiles(latestPc);
          if (includeConflicts) {
            setStatusMessage('Everything in AI Studio is already written to your PC folder.');
          }
          return;
        }

        const nextBaseline = { ...baseline };
        for (const item of toWrite) {
          if (item.aiContent === undefined) continue;
          await writeFileToLocalFolder(dirHandle, item.path, item.aiContent);
          nextBaseline[item.path] = hashContent(item.aiContent);
        }

        // Also record baseline for files already identical
        for (const item of currentDiff) {
          if (item.state === 'synced' && item.aiContent !== undefined) {
            nextBaseline[item.path] = hashContent(item.aiContent);
          }
        }

        saveBaselineHashes(nextBaseline);
        setBaseline(nextBaseline);
        setAiFiles(latestAi);
        const refreshedPc = await readLocalGodotFiles(dirHandle);
        setPcFiles(refreshedPc);
        setStatusMessage(`Wrote ${toWrite.length} file(s) from AI Studio to "${dirHandle.name}".`);
      } catch (err) {
        setErrorMessage(err instanceof Error ? err.message : 'Failed to write to local folder.');
      } finally {
        setBusy(false);
      }
    },
    [dirHandle, baseline]
  );

  const pullPcToAi = async (includeConflicts: boolean) => {
    if (!dirHandle || busy) return;
    setBusy(true);
    setErrorMessage(null);
    try {
      const latestAi = await fetchAiStudioGodotFiles();
      const latestPc = await readLocalGodotFiles(dirHandle);
      const currentDiff = computeSyncDiff(latestAi, latestPc, baseline);

      const toUpload = currentDiff.filter(
        (d) =>
          d.state === 'pc_updated' ||
          d.state === 'pc_only' ||
          (includeConflicts && d.state === 'conflict')
      );

      if (toUpload.length === 0) {
        setAiFiles(latestAi);
        setPcFiles(latestPc);
        setStatusMessage('No local Godot changes to send to AI Studio.');
        return;
      }

      const payload = toUpload
        .filter((d): d is FileDiffItem & { pcContent: string } => d.pcContent !== undefined)
        .map((d) => ({ path: d.path, content: d.pcContent }));

      await pushFilesToAiStudio(payload);

      const nextBaseline = { ...baseline };
      for (const item of payload) {
        nextBaseline[item.path] = hashContent(item.content);
      }
      for (const item of currentDiff) {
        if (item.state === 'synced' && item.pcContent !== undefined) {
          nextBaseline[item.path] = hashContent(item.pcContent);
        }
      }

      saveBaselineHashes(nextBaseline);
      setBaseline(nextBaseline);
      const refreshedAi = await fetchAiStudioGodotFiles();
      setAiFiles(refreshedAi);
      setPcFiles(latestPc);
      setStatusMessage(`Synced ${payload.length} local file(s) from PC into AI Studio.`);
    } catch (err) {
      setErrorMessage(err instanceof Error ? err.message : 'Failed to send files to AI Studio.');
    } finally {
      setBusy(false);
    }
  };

  // Optional live Auto-Sync (AI Studio -> PC every 2s while tab is open)
  useEffect(() => {
    if (!autoSync || !dirHandle) return;
    const id = window.setInterval(() => {
      if (!busyRef.current) {
        void pushAiToPc(false);
      }
    }, 2000);
    return () => window.clearInterval(id);
  }, [autoSync, dirHandle, pushAiToPc]);

  const changedItems = diffItems.filter((item) => item.state !== 'synced');

  return (
    <div className="min-h-screen bg-[#0B1017] text-slate-200">
      <header className="flex h-14 items-center justify-between border-b border-slate-800 bg-[#0F1621] px-6">
        <div className="flex items-center gap-2 text-sm font-semibold text-white whitespace-nowrap shrink-0">
          <span>Peak of Eternity</span>
          <span className="text-slate-600" aria-hidden="true">
            /
          </span>
          <span className="font-mono text-xs font-normal text-slate-400">godot-sync</span>
        </div>

        <button
          type="button"
          onClick={() => void downloadLiveGodotZip()}
          className="inline-flex h-9 shrink-0 cursor-pointer items-center gap-2 rounded-md border border-slate-700 bg-slate-800/80 px-3.5 text-xs font-medium text-slate-200 transition-colors hover:border-slate-600 hover:bg-slate-800 whitespace-nowrap"
        >
          <Download className="h-3.5 w-3.5" />
          <span>Download .zip</span>
        </button>
      </header>

      <main className="mx-auto max-w-3xl space-y-6 px-6 py-8">
        {isIframe && (
          <div className="rounded-lg border border-amber-500/40 bg-amber-500/10 px-4 py-3.5 text-sm text-amber-200">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div className="flex items-start gap-2.5">
                <ExternalLink className="mt-0.5 h-4 w-4 shrink-0 text-amber-400" />
                <div>
                  <p className="font-medium">Open this preview in a new browser tab to link your PC folder</p>
                  <p className="mt-1 text-xs text-amber-200/80">
                    Chrome and Edge block direct disk access inside iframes. Open this URL in its own tab
                    (or check the <strong>&hellip;</strong> menu next to <strong>&lt;&gt;</strong> above),
                    then click <strong>Link Godot Folder</strong> there.
                  </p>
                </div>
              </div>

              <div className="flex items-center gap-2">
                <a
                  href={window.location.href}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-flex h-9 items-center gap-1.5 rounded-md bg-amber-400 px-3.5 text-xs font-semibold text-slate-950 transition-colors hover:bg-amber-300 whitespace-nowrap"
                >
                  <ExternalLink className="h-3.5 w-3.5" />
                  <span>Open in New Tab</span>
                </a>
                <button
                  type="button"
                  onClick={() => {
                    void navigator.clipboard.writeText(window.location.href);
                    setStatusMessage('Copied preview URL to clipboard — paste it in a new browser tab.');
                  }}
                  className="inline-flex h-9 cursor-pointer items-center gap-1.5 rounded-md border border-amber-400/40 bg-amber-500/10 px-3 text-xs font-medium text-amber-100 transition-colors hover:bg-amber-500/20 whitespace-nowrap"
                >
                  <span>Copy URL</span>
                </button>
              </div>
            </div>
          </div>
        )}

        {!supportsDirectoryPicker && (
          <div className="rounded-lg border border-rose-500/40 bg-rose-500/10 px-4 py-3 text-sm text-rose-200">
            Your current browser does not support local folder linking. Open the preview tab in Chrome or
            Edge, or use <strong>Download .zip</strong> above.
          </div>
        )}

        {/* Folder Link Panel */}
        <section className="rounded-xl border border-slate-800 bg-[#0F1621] p-6">
          <div className="flex flex-wrap items-center justify-between gap-4">
            <div>
              <h1 className="text-lg font-semibold text-white">Local Godot Folder Link</h1>
              <p className="mt-1 text-sm text-slate-400">
                {dirHandle ? (
                  <>
                    Linked to local folder{' '}
                    <code className="font-mono text-sky-300">{dirHandle.name}</code> ·{' '}
                    <span className="tabular-nums">{aiFiles.length}</span> AI Studio files
                  </>
                ) : savedHandleAvailable ? (
                  <>
                    Previously linked to{' '}
                    <code className="font-mono text-slate-200">{savedHandleAvailable}</code> — click
                    Reconnect to grant access for this tab.
                  </>
                ) : (
                  'Select your local Godot project folder (the folder containing project.godot) to sync directly without GitHub or zip files.'
                )}
              </p>
            </div>

            <div className="flex flex-wrap items-center gap-2">
              {savedHandleAvailable && !dirHandle && (
                <button
                  type="button"
                  onClick={() => void handleReconnectSaved()}
                  className="inline-flex h-10 cursor-pointer items-center gap-2 rounded-lg bg-sky-500 px-4 text-xs font-semibold text-slate-950 transition-colors hover:bg-sky-400 whitespace-nowrap"
                >
                  <FolderCheck className="h-4 w-4" />
                  <span>Reconnect &ldquo;{savedHandleAvailable}&rdquo;</span>
                </button>
              )}

              <button
                type="button"
                onClick={() => void handleLinkFolder()}
                className={`inline-flex h-10 cursor-pointer items-center gap-2 rounded-lg px-4 text-xs font-semibold transition-colors whitespace-nowrap ${
                  dirHandle || savedHandleAvailable
                    ? 'border border-slate-700 bg-slate-800 text-slate-200 hover:bg-slate-700'
                    : 'bg-sky-500 text-slate-950 hover:bg-sky-400'
                }`}
              >
                <FolderOpen className="h-4 w-4" />
                <span>{dirHandle ? 'Change Folder' : 'Link Godot Folder'}</span>
              </button>

              {dirHandle && (
                <button
                  type="button"
                  onClick={() => void handleUnlink()}
                  className="inline-flex h-10 cursor-pointer items-center gap-1.5 rounded-lg border border-slate-700 bg-transparent px-3 text-xs font-medium text-slate-400 transition-colors hover:border-slate-600 hover:text-slate-200 whitespace-nowrap"
                >
                  <Unlink className="h-3.5 w-3.5" />
                  <span>Unlink</span>
                </button>
              )}
            </div>
          </div>

          {dirHandle && (
            <div className="mt-6 border-t border-slate-800 pt-5">
              <div className="flex flex-wrap items-center justify-between gap-4">
                <div className="flex flex-wrap items-center gap-2.5">
                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void pushAiToPc(true)}
                    className="inline-flex h-10 cursor-pointer items-center gap-2 rounded-lg bg-sky-500 px-4 text-xs font-semibold text-slate-950 transition-colors hover:bg-sky-400 disabled:opacity-50 whitespace-nowrap"
                  >
                    <ArrowDownToLine className="h-4 w-4" />
                    <span>
                      Push AI Studio → PC
                      {counts.aiPending + counts.conflicts > 0
                        ? ` (${counts.aiPending + counts.conflicts})`
                        : ''}
                    </span>
                  </button>

                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void pullPcToAi(true)}
                    className="inline-flex h-10 cursor-pointer items-center gap-2 rounded-lg border border-slate-700 bg-slate-800 px-4 text-xs font-medium text-slate-200 transition-colors hover:bg-slate-700 disabled:opacity-50 whitespace-nowrap"
                  >
                    <ArrowUpFromLine className="h-4 w-4" />
                    <span>
                      Pull PC → AI Studio
                      {counts.pcPending + counts.conflicts > 0
                        ? ` (${counts.pcPending + counts.conflicts})`
                        : ''}
                    </span>
                  </button>

                  <button
                    type="button"
                    disabled={busy}
                    onClick={() => void refreshDiff()}
                    className="inline-flex h-10 cursor-pointer items-center gap-1.5 rounded-lg border border-slate-800 bg-[#0B1017] px-3 text-xs font-medium text-slate-300 transition-colors hover:border-slate-700 hover:text-white disabled:opacity-50 whitespace-nowrap"
                  >
                    <RefreshCw className={`h-3.5 w-3.5 ${busy ? 'animate-spin' : ''}`} />
                    <span>Refresh</span>
                  </button>
                </div>

                <label className="inline-flex cursor-pointer items-center gap-2.5 text-xs text-slate-300 select-none">
                  <input
                    type="checkbox"
                    checked={autoSync}
                    onChange={(e) => setAutoSync(e.target.checked)}
                    className="h-4 w-4 rounded border-slate-600 bg-slate-900 accent-sky-500"
                  />
                  <span>Auto-sync AI Studio → PC (2s)</span>
                </label>
              </div>
            </div>
          )}

          {statusMessage && (
            <p className="mt-4 text-xs text-emerald-400" role="status">
              {statusMessage}
            </p>
          )}
          {errorMessage && (
            <p className="mt-4 text-xs text-rose-400" role="alert">
              {errorMessage}
            </p>
          )}
        </section>

        {/* Diff Table */}
        {dirHandle && (
          <section className="overflow-hidden rounded-xl border border-slate-800 bg-[#0F1621]">
            <div className="flex items-center justify-between border-b border-slate-800 px-6 py-3.5">
              <h2 className="text-sm font-semibold text-white">Sync Status</h2>
              <span className="font-mono text-xs text-slate-400 tabular-nums">
                {changedItems.length === 0
                  ? `All ${diffItems.length} files match`
                  : `${changedItems.length} file(s) differ`}
              </span>
            </div>

            {changedItems.length === 0 ? (
              <div className="px-6 py-8 text-center text-sm text-slate-400">
                Your local Godot folder matches AI Studio. Edit files here or in Godot, then push or
                pull in one click.
              </div>
            ) : (
              <table className="w-full border-collapse text-left text-sm">
                <thead>
                  <tr className="border-b border-slate-800 text-xs font-medium text-slate-400">
                    <th className="px-6 py-2.5">File</th>
                    <th className="px-6 py-2.5 text-right">Status</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-800/70">
                  {changedItems.map((item) => {
                    const meta = STATE_LABELS[item.state];
                    return (
                      <tr key={item.path} className="hover:bg-slate-800/30">
                        <td className="px-6 py-2.5 font-mono text-xs text-slate-200">{item.path}</td>
                        <td className={`px-6 py-2.5 text-right text-xs font-medium ${meta.className}`}>
                          {meta.label}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            )}
          </section>
        )}
      </main>
    </div>
  );
}
