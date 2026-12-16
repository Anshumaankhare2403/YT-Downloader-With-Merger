import { describe, it, expect } from 'vitest';
import { parseInlineMarkdown, parseReleaseNotes } from '../../frontend/src/utils/releaseNotes.js';

describe('releaseNotes formatter', () => {
  it('removes duplicate top heading matching releaseName and structures headings and lists', () => {
    const md = [
      '## YT Downloader v1.3.9',
      '',
      '### What\'s New',
      '- **Android APK:** Fixed stream extraction (`v1.3.6`)',
      '- **Desktop:** Formatted update notes',
    ].join('\n');

    const blocks = parseReleaseNotes(md, 'YT Downloader v1.3.9');
    expect(blocks).toEqual([
      { type: 'heading', level: 3, text: "What's New" },
      {
        type: 'list',
        items: [
          '**Android APK:** Fixed stream extraction (`v1.3.6`)',
          '**Desktop:** Formatted update notes',
        ],
      },
    ]);
  });

  it('tokenizes bold and inline code spans accurately', () => {
    const tokens = parseInlineMarkdown('Fixed **UI** using `AppTheme.dark()` cleanly.');
    expect(tokens).toEqual([
      { type: 'text', text: 'Fixed ' },
      { type: 'bold', text: 'UI' },
      { type: 'text', text: ' using ' },
      { type: 'code', text: 'AppTheme.dark()' },
      { type: 'text', text: ' cleanly.' },
    ]);
  });
});
