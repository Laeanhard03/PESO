import { getWorkerManager } from '../src/worker-runtime.mjs';
import { createOperatorRemoteDesktopHandlers } from '../src/operator-remote-desktop.mjs';

export const config = { maxDuration: 60 };

const handlers = createOperatorRemoteDesktopHandlers({
  manager: {
    openRemoteDesktopSession: (...args) => getWorkerManager().openRemoteDesktopSession(...args),
    closeRemoteDesktopSession: (...args) => getWorkerManager().closeRemoteDesktopSession(...args),
  },
  env: process.env,
});

export default handlers.close;
