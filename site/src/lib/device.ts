export type Device = "ios" | "android" | "computer";

//! the page's head runs this function's source on its own, so it can't use anything outside itself
export const deviceKind = (
  userAgent: string,
  maxTouchPoints: number,
): Device => {
  if (/iPhone|iPad|iPod/.test(userAgent)) return "ios";
  // iPadOS calls itself a Mac, and no Mac has a touchscreen
  if (/Macintosh/.test(userAgent) && maxTouchPoints > 1) return "ios";
  return /Android/.test(userAgent) ? "android" : "computer";
};
