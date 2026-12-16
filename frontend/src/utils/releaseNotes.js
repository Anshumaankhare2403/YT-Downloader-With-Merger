/**
 * Parses GitHub Release Markdown notes into structured blocks and inline spans
 * so UpdateModal renders clean typography instead of raw Markdown syntax.
 */

export function parseInlineMarkdown(text) {
  const tokens = [];
  const pattern = /(\*\*[^*]+\*\*|`[^`]+`)/g;
  let lastIndex = 0;
  let match;

  while ((match = pattern.exec(text)) !== null) {
    if (match.index > lastIndex) {
      tokens.push({ type: 'text', text: text.slice(lastIndex, match.index) });
    }
    const raw = match[0];
    if (raw.startsWith('**') && raw.endsWith('**')) {
      tokens.push({ type: 'bold', text: raw.slice(2, -2) });
    } else if (raw.startsWith('`') && raw.endsWith('`')) {
      tokens.push({ type: 'code', text: raw.slice(1, -1) });
    }
    lastIndex = pattern.lastIndex;
  }

  if (lastIndex < text.length) {
    tokens.push({ type: 'text', text: text.slice(lastIndex) });
  }

  return tokens;
}

export function parseReleaseNotes(markdown, releaseName = '') {
  const raw = String(markdown || '').trim();
  if (!raw) return [];

  const normalizedReleaseName = String(releaseName || '')
    .trim()
    .toLowerCase();

  const lines = raw.split(/\r?\n/);
  const blocks = [];

  for (let i = 0; i < lines.length; i += 1) {
    const trimmed = lines[i].trim();
    if (!trimmed) continue;

    const headingMatch = trimmed.match(/^(#{1,4})\s+(.+)$/);
    if (headingMatch) {
      const level = headingMatch[1].length;
      const text = headingMatch[2].trim();
      // Skip duplicate top heading when it repeats the modal header title
      if (
        blocks.length === 0 &&
        normalizedReleaseName &&
        text.toLowerCase() === normalizedReleaseName
      ) {
        continue;
      }
      blocks.push({ type: 'heading', level, text });
      continue;
    }

    const bulletMatch = trimmed.match(/^[-*]\s+(.+)$/);
    if (bulletMatch) {
      const itemText = bulletMatch[1].trim();
      const last = blocks[blocks.length - 1];
      if (last && last.type === 'list') {
        last.items.push(itemText);
      } else {
        blocks.push({ type: 'list', items: [itemText] });
      }
      continue;
    }

    blocks.push({ type: 'paragraph', text: trimmed });
  }

  return blocks;
}
