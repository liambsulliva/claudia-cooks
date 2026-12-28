import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { clock, Countdown } from "../src/lib/countdown.svelte";

beforeEach(() => vi.useFakeTimers());
afterEach(() => vi.useRealTimers());

it("writes seconds as minutes and seconds", () => {
  expect(clock(2400)).toBe("40:00");
  expect(clock(65)).toBe("1:05");
});

it("counts down, pauses and stops at zero", () => {
  const timer = new Countdown(3);
  timer.start();
  vi.advanceTimersByTime(1000);
  expect(timer.left).toBe(2);
  timer.pause();
  vi.advanceTimersByTime(5000);
  expect(timer.left).toBe(2);
  timer.start();
  vi.advanceTimersByTime(1000);
  expect(timer.isFinished).toBe(false);
  vi.advanceTimersByTime(1000);
  expect(timer.left).toBe(0);
  expect(timer.isRunning).toBe(false);
});

it("stays finished until it is reset or started again", () => {
  const timer = new Countdown(1);
  timer.start();
  vi.advanceTimersByTime(60_000);
  expect(timer.isFinished).toBe(true);
  timer.reset(2);
  expect(timer.isFinished).toBe(false);
  expect(timer.left).toBe(2);
  timer.start();
  vi.advanceTimersByTime(2000);
  expect(timer.isFinished).toBe(true);
  timer.start(5);
  expect(timer.isFinished).toBe(false);
});
