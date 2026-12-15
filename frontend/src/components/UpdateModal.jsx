import React from 'react';
import { DownloadCloud, Sparkles, CheckCircle2, AlertCircle, X, ExternalLink, RotateCw, Loader2 } from 'lucide-react';

function formatMb(bytes) {
  if (!bytes || bytes <= 0) return '';
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

export default function UpdateModal({
  isOpen,
  updateInfo,
  isDownloading,
  progress,
  installerPath,
  error,
  onDownload,
  onInstall,
  onOpenReleasePage,
  onClose,
}) {
  if (!isOpen || !updateInfo) return null;

  const pct = progress?.percentage || 0;

  return (
    <div className="fixed inset-0 z-[100] flex items-center justify-center bg-black/60 backdrop-blur-sm p-4 animate-fadeIn">
      <div className="w-full max-w-md bg-white dark:bg-[#121215] border border-[#E4DFD5] dark:border-[#222226] rounded-2xl p-6 shadow-2xl space-y-5">
        {/* Header */}
        <div className="flex items-start justify-between gap-3">
          <div className="flex items-center gap-3">
            <div className="w-11 h-11 rounded-xl bg-zinc-950 dark:bg-zinc-100 text-white dark:text-zinc-950 flex items-center justify-center flex-shrink-0 shadow-sm">
              {installerPath ? (
                <CheckCircle2 className="w-5 h-5 text-emerald-400 dark:text-emerald-600" />
              ) : (
                <DownloadCloud className="w-5 h-5" />
              )}
            </div>
            <div>
              <div className="flex items-center gap-2">
                <h3 className="text-base font-black text-zinc-900 dark:text-zinc-100">
                  {installerPath ? 'Ready to Install Update' : 'App Update Available'}
                </h3>
              </div>
              <p className="text-xs font-mono text-zinc-500 dark:text-zinc-400 mt-0.5">
                v{updateInfo.currentVersion} → <strong className="text-zinc-900 dark:text-zinc-100">v{updateInfo.latestVersion}</strong>
                {updateInfo.assetSize > 0 && ` • ${formatMb(updateInfo.assetSize)}`}
              </p>
            </div>
          </div>

          {!isDownloading && (
            <button
              type="button"
              onClick={onClose}
              className="p-1.5 rounded-xl text-zinc-400 hover:text-zinc-900 dark:hover:text-zinc-100 hover:bg-zinc-100 dark:hover:bg-zinc-800 transition-colors"
              title="Close"
            >
              <X className="w-4 h-4" />
            </button>
          )}
        </div>

        {/* Release Notes / Status */}
        {!isDownloading && !installerPath && (
          <div className="bg-[#F6F4F0] dark:bg-[#09090B] border border-[#E4DFD5] dark:border-[#222226] rounded-xl p-3.5 text-xs text-zinc-700 dark:text-zinc-300 space-y-1.5 max-h-40 overflow-y-auto">
            <div className="flex items-center gap-1.5 font-bold text-zinc-900 dark:text-zinc-100">
              <Sparkles className="w-3.5 h-3.5" />
              <span>{updateInfo.releaseName || `Version ${updateInfo.latestVersion}`}</span>
            </div>
            <p className="leading-relaxed whitespace-pre-line text-zinc-600 dark:text-zinc-400">
              {updateInfo.releaseNotes || 'A new version of YT Downloader is ready to download and install on your PC.'}
            </p>
          </div>
        )}

        {/* Download Progress */}
        {isDownloading && (
          <div className="space-y-2.5">
            <div className="flex items-center justify-between text-xs">
              <span className="font-semibold text-zinc-700 dark:text-zinc-300 flex items-center gap-1.5">
                <Loader2 className="w-3.5 h-3.5 animate-spin" />
                Downloading installer...
              </span>
              <span className="font-mono font-bold text-zinc-900 dark:text-zinc-100">{pct}%</span>
            </div>
            <div className="w-full h-2.5 bg-zinc-100 dark:bg-zinc-950 rounded-full overflow-hidden border border-[#E4DFD5] dark:border-[#222226]">
              <div
                className="h-full bg-zinc-950 dark:bg-zinc-100 transition-all duration-200"
                style={{ width: `${pct}%` }}
              />
            </div>
            {progress?.totalBytes > 0 && (
              <div className="text-[11px] font-mono text-zinc-500 dark:text-zinc-400 text-right">
                {formatMb(progress.downloadedBytes)} / {formatMb(progress.totalBytes)}
              </div>
            )}
          </div>
        )}

        {/* Ready to Install */}
        {installerPath && !isDownloading && (
          <div className="bg-emerald-500/10 border border-emerald-500/30 rounded-xl p-3.5 text-xs text-emerald-700 dark:text-emerald-300 leading-relaxed">
            The installer has finished downloading. Click <strong>Install &amp; Restart</strong> to close YT Downloader and run the setup on your PC.
          </div>
        )}

        {/* Error */}
        {error && (
          <div className="bg-red-500/10 border border-red-500/30 rounded-xl p-3 text-xs text-red-600 dark:text-red-400 flex items-start gap-2">
            <AlertCircle className="w-4 h-4 flex-shrink-0 mt-0.5" />
            <span>{error}</span>
          </div>
        )}

        {/* Action Buttons */}
        <div className="flex items-center justify-end gap-2.5 pt-1">
          {!isDownloading && (
            <button
              type="button"
              onClick={onClose}
              className="px-4 py-2.5 rounded-xl text-xs font-semibold text-zinc-700 dark:text-zinc-300 bg-zinc-100 dark:bg-zinc-800 hover:bg-zinc-200 dark:hover:bg-zinc-700 transition-all border border-zinc-200 dark:border-zinc-700"
            >
              Later
            </button>
          )}

          {installerPath ? (
            <button
              type="button"
              onClick={onInstall}
              className="inline-flex items-center gap-2 px-5 py-2.5 rounded-xl text-xs font-bold text-white bg-zinc-950 hover:bg-[#18181D] dark:bg-zinc-100 dark:text-zinc-950 dark:hover:bg-white shadow-md transition-all"
            >
              <RotateCw className="w-3.5 h-3.5" />
              <span>Install &amp; Restart</span>
            </button>
          ) : updateInfo.downloadUrl ? (
            <button
              type="button"
              onClick={onDownload}
              disabled={isDownloading}
              className="inline-flex items-center gap-2 px-5 py-2.5 rounded-xl text-xs font-bold text-white bg-zinc-950 hover:bg-[#18181D] dark:bg-zinc-100 dark:text-zinc-950 dark:hover:bg-white shadow-md disabled:opacity-50 transition-all"
            >
              <DownloadCloud className="w-3.5 h-3.5" />
              <span>{isDownloading ? 'Downloading...' : 'Download Update'}</span>
            </button>
          ) : (
            <button
              type="button"
              onClick={() => onOpenReleasePage(updateInfo.releaseUrl)}
              className="inline-flex items-center gap-2 px-5 py-2.5 rounded-xl text-xs font-bold text-white bg-zinc-950 hover:bg-[#18181D] dark:bg-zinc-100 dark:text-zinc-950 dark:hover:bg-white shadow-md transition-all"
            >
              <ExternalLink className="w-3.5 h-3.5" />
              <span>View on GitHub</span>
            </button>
          )}
        </div>
      </div>
    </div>
  );
}
