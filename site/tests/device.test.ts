import { expect, it } from "vitest";
import { deviceKind } from "../src/lib/device";

const mac =
  "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15";

it.each([
  [
    "iPhone",
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1",
    5,
    "ios",
  ],
  [
    "Chrome on iPhone",
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/140.0.0.0 Mobile/15E148 Safari/604.1",
    5,
    "ios",
  ],
  ["iPad, which reports a Mac", mac, 5, "ios"],
  [
    "older iPad",
    "Mozilla/5.0 (iPad; CPU OS 12_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1 Mobile/15E148 Safari/604.1",
    5,
    "ios",
  ],
  ["Mac", mac, 0, "computer"],
  [
    "Android phone",
    "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36",
    5,
    "android",
  ],
  [
    "Windows PC with a touchscreen",
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36",
    10,
    "computer",
  ],
  [
    "Linux",
    "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0",
    0,
    "computer",
  ],
])("recognizes %s", (_, userAgent, touchPoints, device) => {
  expect(deviceKind(userAgent, touchPoints)).toBe(device);
});

it("runs from its own source, as the page's head does", () => {
  const copy = new Function(`return ${deviceKind.toString()}`)();
  expect(copy(mac, 5)).toBe("ios");
  expect(copy(mac, 0)).toBe("computer");
});
