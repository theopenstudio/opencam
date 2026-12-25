// The bridge between this page and OpenCam's Swift code. OpenCam calls `window.opencam.receive(message)`;
// this page answers through `window.webkit.messageHandlers.opencam.postMessage(message)`. In a plain
// browser, for trying the page out, messages go to the console instead.

import { now, type FromApp, type ToApp } from '../core/protocol.ts';

interface Handler {
  postMessage(message: unknown): void;
}

function handler(): Handler | undefined {
  return (window as unknown as { webkit?: { messageHandlers?: { opencam?: Handler } } }).webkit?.messageHandlers?.opencam;
}

export function toApp(message: ToApp): void {
  const h = handler();
  if (h) h.postMessage(message);
  else console.debug('[to OpenCam]', message.type, message);
}

export function listen(receive: (message: FromApp) => void | Promise<void>): void {
  Object.defineProperty(window, 'opencam', {
    value: Object.freeze({
      /** This page's clock, the one every `at` it sends is on. OpenCam asks it to line the page up with its own. */
      now,
      receive(message: FromApp) {
        Promise.resolve()
          .then(() => receive(message))
          .catch((error) => toApp({ type: 'error', code: 'page', message: String((error as Error)?.message ?? error) }));
      },
    }),
  });
}
