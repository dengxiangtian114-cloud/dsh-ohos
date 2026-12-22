/**
 * libpipdraw.so — 把 RGBA 像素写进 ArkUI XComponent surface（PiP 画中画卡片）。
 * blit 返回 'OK ...' 或 'ERR ...' 的可读结果（同时打 hilog tag PipDraw）。
 */
export const blit: (surfaceId: string, width: number, height: number, pixels: ArrayBuffer | Uint8ClampedArray) => string;
