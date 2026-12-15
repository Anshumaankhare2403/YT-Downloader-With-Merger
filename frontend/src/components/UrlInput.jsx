import React, { useState } from 'react';
import { Search, Clipboard, X, Loader2, Link2 } from 'lucide-react';

export default function UrlInput({ onSubmit, isLoading }) {
  const [url, setUrl] = useState('');
  const [error, setError] = useState('');

  const handlePaste = async () => {
    try {
      const text = await navigator.clipboard.readText();
      if (text) {
        setUrl(text.trim());
        setError('');
      }
    } catch (e) {
      console.warn('Clipboard read failed:', e);
    }
  };

  const handleClear = () => {
    setUrl('');
    setError('');
  };

  const handleSubmit = (e) => {
    e.preventDefault();
    const trimmed = url.trim();
    if (!trimmed) {
      setError('Please enter a media URL.');
      return;
    }

    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      setError('Please provide a valid web URL starting with http:// or https://');
      return;
    }

    setError('');
    onSubmit(trimmed);
  };

  return (
    <div className="w-full max-w-4xl mx-auto">
      <form onSubmit={handleSubmit} className="relative">
        <div className="relative flex items-center gap-1 bg-white dark:bg-[#121215] border-2 border-[#E4DFD5] dark:border-[#222226] hover:border-zinc-400 dark:hover:border-zinc-600 focus-within:border-zinc-900 dark:focus-within:border-zinc-100 focus-within:ring-4 focus-within:ring-zinc-900/5 dark:focus-within:ring-zinc-100/10 rounded-2xl p-1.5 sm:p-2 shadow-sm dark:shadow-xl transition-all">
          <div className="pl-3 sm:pl-3.5 text-zinc-400 dark:text-zinc-500 flex-shrink-0">
            <Link2 className="w-5 h-5" />
          </div>

          <input
            type="text"
            value={url}
            onChange={(e) => {
              setUrl(e.target.value);
              if (error) setError('');
            }}
            placeholder="Paste YouTube or supported video URL here..."
            disabled={isLoading}
            className="min-w-0 flex-1 bg-transparent px-3 py-2.5 text-sm sm:text-base text-zinc-900 dark:text-zinc-100 placeholder-zinc-400 dark:placeholder-zinc-500 focus:outline-none disabled:opacity-50"
          />

          <div className="flex items-center gap-2 flex-shrink-0">
            {url && (
              <button
                type="button"
                onClick={handleClear}
                disabled={isLoading}
                className="p-2 rounded-xl text-zinc-500 hover:text-zinc-900 dark:text-zinc-400 dark:hover:text-zinc-100 hover:bg-zinc-100 dark:hover:bg-zinc-800 transition-colors flex-shrink-0"
                title="Clear input"
              >
                <X className="w-4 h-4" />
              </button>
            )}

            <button
              type="button"
              onClick={handlePaste}
              disabled={isLoading}
              className="hidden sm:inline-flex items-center gap-1.5 px-3.5 py-2.5 rounded-xl text-xs font-semibold whitespace-nowrap flex-shrink-0 text-zinc-700 dark:text-zinc-300 bg-zinc-100 dark:bg-zinc-800/90 hover:bg-zinc-200 dark:hover:bg-zinc-700 hover:text-zinc-900 dark:hover:text-white transition-all border border-zinc-200/80 dark:border-zinc-700/60"
              title="Paste from clipboard"
            >
              <Clipboard className="w-3.5 h-3.5 flex-shrink-0" />
              <span>Paste</span>
            </button>

            <button
              type="submit"
              disabled={isLoading || !url.trim()}
              className="inline-flex items-center justify-center gap-2 px-5 py-2.5 rounded-xl text-sm font-bold whitespace-nowrap flex-shrink-0 text-white bg-zinc-950 hover:bg-[#18181D] dark:bg-zinc-100 dark:text-zinc-950 dark:hover:bg-white disabled:opacity-45 disabled:cursor-not-allowed shadow-md transition-all active:scale-[0.98]"
            >
              {isLoading ? (
                <>
                  <Loader2 className="w-4 h-4 animate-spin flex-shrink-0" />
                  <span>Inspecting...</span>
                </>
              ) : (
                <>
                  <Search className="w-4 h-4 flex-shrink-0" />
                  <span>Inspect Media</span>
                </>
              )}
            </button>
          </div>
        </div>

        {error && (
          <p className="mt-2 text-xs text-red-500 dark:text-red-400 pl-4 flex items-center gap-1 animate-fadeIn font-medium">
            <span>•</span> {error}
          </p>
        )}
      </form>
    </div>
  );
}
