import React from 'react';
import { Loader2, Sparkles } from 'lucide-react';

export function AppLoadingScreen() {
  return (
    <div className="min-h-screen flex flex-col items-center justify-center bg-[#F6F4F0] text-zinc-900 dark:bg-[#09090B] dark:text-zinc-100 px-4 transition-colors duration-200">
      <div className="flex flex-col items-center text-center space-y-5 max-w-sm w-full">
        <div className="relative">
          <div className="w-20 h-20 rounded-2xl bg-[#F6F4F0] p-2 shadow-2xl shadow-black/15 border border-[#D5CFBE] dark:border-[#34343A] flex items-center justify-center">
            <img
              src="./logo-original.png"
              alt="YT Downloader"
              className="w-full h-full object-contain"
            />
          </div>
          <div className="absolute -bottom-1.5 -right-1.5 w-7 h-7 rounded-full bg-zinc-950 dark:bg-zinc-100 text-white dark:text-zinc-950 flex items-center justify-center shadow-md border-2 border-[#F6F4F0] dark:border-[#09090B]">
            <Loader2 className="w-3.5 h-3.5 animate-spin" />
          </div>
        </div>

        <div className="space-y-1.5">
          <h1 className="text-2xl font-black tracking-tight text-zinc-900 dark:text-zinc-100 font-sans">
            YT <span className="font-light text-zinc-500 dark:text-zinc-400">Downloader</span>
          </h1>
          <p className="text-xs font-medium text-zinc-500 dark:text-zinc-400">
            Initializing local media engine...
          </p>
        </div>

        <div className="w-48 h-1.5 bg-[#E4DFD5] dark:bg-[#222226] rounded-full overflow-hidden">
          <div className="h-full w-1/2 bg-zinc-950 dark:bg-zinc-100 rounded-full animate-[pulse_1.2s_ease-in-out_infinite]" />
        </div>
      </div>
    </div>
  );
}

export function InspectionLoadingScreen() {
  return (
    <div className="space-y-6 animate-fadeIn">
      {/* Active Status Banner */}
      <div className="bg-white dark:bg-[#121215] border border-[#E4DFD5] dark:border-[#222226] rounded-2xl p-5 shadow-sm dark:shadow-xl">
        <div className="flex items-center gap-4">
          <div className="w-11 h-11 rounded-xl bg-zinc-950 dark:bg-zinc-100 text-white dark:text-zinc-950 flex items-center justify-center flex-shrink-0 shadow-sm">
            <Loader2 className="w-5 h-5 animate-spin" />
          </div>
          <div className="min-w-0 flex-1">
            <div className="flex items-center gap-2">
              <h3 className="text-sm sm:text-base font-bold text-zinc-900 dark:text-zinc-100">
                Inspecting Media URL...
              </h3>
              <span className="inline-flex items-center gap-1 text-[10px] font-bold uppercase tracking-wider px-2 py-0.5 rounded-full bg-zinc-100 dark:bg-zinc-800 text-zinc-600 dark:text-zinc-300 border border-zinc-200 dark:border-zinc-700">
                <Sparkles className="w-2.5 h-2.5" />
                yt-dlp
              </span>
            </div>
            <p className="text-xs text-zinc-500 dark:text-zinc-400 mt-0.5">
              Fetching video metadata, thumbnails, and available audio/video stream formats...
            </p>
          </div>
        </div>
      </div>

      {/* Video Preview Skeleton */}
      <div className="bg-white dark:bg-[#121215] border border-[#E4DFD5] dark:border-[#222226] rounded-2xl p-4 sm:p-5 shadow-sm animate-pulse">
        <div className="flex flex-col md:flex-row gap-5 items-start">
          <div className="w-full md:w-72 lg:w-80 flex-shrink-0 aspect-video rounded-xl bg-zinc-200/80 dark:bg-zinc-800/80" />
          <div className="flex-1 w-full space-y-3 py-1">
            <div className="h-5 bg-zinc-200/80 dark:bg-zinc-800/80 rounded-lg w-3/4" />
            <div className="h-4 bg-zinc-200/60 dark:bg-zinc-800/60 rounded-lg w-1/3" />
            <div className="h-3 bg-zinc-200/60 dark:bg-zinc-800/60 rounded-lg w-5/6 mt-2" />
            <div className="h-3 bg-zinc-200/60 dark:bg-zinc-800/60 rounded-lg w-2/3" />
            <div className="pt-3 flex flex-wrap gap-2">
              <div className="h-7 w-28 bg-zinc-200/80 dark:bg-zinc-800/80 rounded-lg" />
              <div className="h-7 w-28 bg-zinc-200/80 dark:bg-zinc-800/80 rounded-lg" />
              <div className="h-7 w-32 bg-zinc-200/80 dark:bg-zinc-800/80 rounded-lg" />
            </div>
          </div>
        </div>
      </div>

      {/* Download Mode & Quality Skeleton */}
      <div className="grid grid-cols-1 md:grid-cols-3 gap-3 animate-pulse">
        {[0, 1, 2].map((idx) => (
          <div
            key={idx}
            className="h-28 rounded-2xl bg-white dark:bg-[#121215] border border-[#E4DFD5] dark:border-[#222226] p-4 space-y-3"
          >
            <div className="flex items-center gap-2.5">
              <div className="w-9 h-9 rounded-xl bg-zinc-200/80 dark:bg-zinc-800/80" />
              <div className="h-4 w-24 rounded bg-zinc-200/80 dark:bg-zinc-800/80" />
            </div>
            <div className="h-3 w-full rounded bg-zinc-200/60 dark:bg-zinc-800/60" />
          </div>
        ))}
      </div>
    </div>
  );
}
