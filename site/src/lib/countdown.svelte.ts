export const clock = (seconds: number) =>
  `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;

export class Countdown {
  left = $state(0);
  isRunning = $state(false);
  isFinished = $state(false);
  #timer: ReturnType<typeof setInterval> | undefined;

  constructor(seconds = 0) {
    this.left = seconds;
  }

  start(seconds = this.left) {
    this.pause();
    this.left = seconds;
    this.isFinished = false;
    this.isRunning = true;
    const end = Date.now() + seconds * 1000;
    this.#timer = setInterval(() => {
      this.left = Math.max(0, Math.round((end - Date.now()) / 1000));
      if (this.left > 0) return;
      this.pause();
      this.isFinished = true;
    }, 1000);
  }

  pause() {
    clearInterval(this.#timer);
    this.isRunning = false;
  }

  reset(seconds = 0) {
    this.pause();
    this.left = seconds;
    this.isFinished = false;
  }
}
