import { registerNativeMessagingHost } from '../electron/services/nativeHostService.js';

const res = await registerNativeMessagingHost();
if (!res.success) {
  console.error('[NativeHost] Failed:', res.reason);
  process.exit(1);
}
console.log('[NativeHost] Ready:', res.manifestPath);
console.log('[NativeHost] Launcher:', res.launcherPath);
