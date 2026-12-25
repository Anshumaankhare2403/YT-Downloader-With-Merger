(() => {
  const BUTTON_ID = 'yt-downloader-floating-trigger';

  function isSupportedVideoPage() {
    const { hostname, pathname, search } = window.location;
    if (hostname.includes('youtube.com')) {
      return (
        (pathname === '/watch' && search.includes('v=')) ||
        pathname.startsWith('/shorts/') ||
        pathname.startsWith('/live/')
      );
    }
    if (hostname === 'youtu.be') {
      return pathname.length > 1;
    }
    if (hostname.includes('instagram.com')) {
      return pathname.includes('/reel/') || pathname.includes('/p/') || pathname.includes('/tv/');
    }
    if (hostname.includes('facebook.com')) {
      return pathname.includes('/watch') || pathname.includes('/reel/') || pathname.includes('/videos/');
    }
    return false;
  }

  function removeButton() {
    const existing = document.getElementById(BUTTON_ID);
    if (existing) existing.remove();
  }

  function ensureButton() {
    if (!isSupportedVideoPage()) {
      removeButton();
      return;
    }
    if (document.getElementById(BUTTON_ID)) return;

    const btn = document.createElement('button');
    btn.id = BUTTON_ID;
    btn.type = 'button';
    btn.title = 'Inspect & Download with YT Downloader';
    btn.innerHTML = `
      <span style="display:inline-flex;align-items:center;gap:6px;">
        <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round">
          <path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/>
          <polyline points="7 10 12 15 17 10"/>
          <line x1="12" y1="15" x2="12" y2="3"/>
        </svg>
        <span>YT Download</span>
      </span>
    `;

    Object.assign(btn.style, {
      position: 'fixed',
      right: '18px',
      bottom: '22px',
      zIndex: '2147483640',
      background: '#09090B',
      color: '#F4F4F6',
      border: '1px solid #2E2E36',
      borderRadius: '999px',
      padding: '8px 14px',
      fontFamily: '-apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif',
      fontSize: '12px',
      fontWeight: '700',
      letterSpacing: '0.2px',
      cursor: 'pointer',
      boxShadow: '0 8px 24px rgba(0, 0, 0, 0.35)',
      transition: 'transform 0.15s ease, background 0.15s ease',
    });

    btn.addEventListener('mouseenter', () => {
      btn.style.transform = 'translateY(-1px)';
      btn.style.background = '#18181D';
    });
    btn.addEventListener('mouseleave', () => {
      btn.style.transform = 'translateY(0)';
      btn.style.background = '#09090B';
    });

    btn.addEventListener('click', () => {
      chrome.runtime.sendMessage({
        type: 'QUEUE_INSPECT_URL',
        url: window.location.href,
      });
    });

    document.body?.appendChild(btn);
  }

  function refresh() {
    chrome.storage.local.get({ showFloatingButton: true }, (res) => {
      if (res.showFloatingButton === false) {
        removeButton();
      } else {
        ensureButton();
      }
    });
  }

  refresh();
  window.addEventListener('yt-navigate-finish', refresh);
  window.addEventListener('popstate', refresh);

  let lastUrl = window.location.href;
  const observer = new MutationObserver(() => {
    if (window.location.href !== lastUrl) {
      lastUrl = window.location.href;
      refresh();
    }
  });
  if (document.documentElement) {
    observer.observe(document.documentElement, { childList: true, subtree: true });
  }

  chrome.storage.onChanged.addListener((changes) => {
    if (changes.showFloatingButton) refresh();
  });
})();
