package legend.core.platform;

import org.apache.logging.log4j.LogManager;
import org.apache.logging.log4j.Logger;

import java.util.function.LongSupplier;

public class Action {
  private static final Logger LOGGER = LogManager.getFormatterLogger(Action.class);

  private final Runnable action;
  private final LongSupplier clock;
  private int expectedFps;
  private int framesPerStep = 1;
  private int nanosPerTick;
  private long nextRunTime;

  public Action(final Runnable action, final int expectedFps) {
    this(action, expectedFps, System::nanoTime);
  }

  /** The clock is only replaced by tests */
  Action(final Runnable action, final int expectedFps, final LongSupplier clock) {
    this.action = action;
    this.clock = clock;
    this.setExpectedFps(expectedFps);
    this.nextRunTime = this.clock.getAsLong();
    this.updateTimer();
  }

  public void setExpectedFps(final int expectedFps) {
    this.setExpectedFps(expectedFps, 1);
  }

  /**
   * @param framesPerStep how many of these frames make up one step of the game. How far behind the action may fall before it gives up catching up is
   *                      counted in steps (two), not in frames, so that drawing a step several times doesn't shorten it.
   */
  public void setExpectedFps(final int expectedFps, final int framesPerStep) {
    this.expectedFps = expectedFps;
    this.framesPerStep = Math.max(1, framesPerStep);
    this.nanosPerTick = 1_000_000_000 / this.expectedFps;
  }

  public int getExpectedFps() {
    return this.expectedFps;
  }

  public void tick() {
    if(this.isReady()) {
      this.run();
    }
  }

  /**
   * To be called while the action is running. If the next run is already due, the current one takes its place and this returns true. The timing
   * of the runs after that isn't affected. Used to drop in-between frames instead of slowing the game down.
   * <p>
   * Adapted from qmqz/Limitless-Dragoon, tag release-1.0 (tip commit a0ce1c3d), Action.skipLateTick, AGPL-3.0, which this project is also licensed under.
   */
  public boolean skipLateTick() {
    if(!this.isReady()) {
      return false;
    }

    this.nextRunTime += this.nanosPerTick;
    return true;
  }

  public long nanosUntilNextRun() {
    return this.nextRunTime - this.clock.getAsLong();
  }

  public boolean isReady() {
    return this.nanosUntilNextRun() <= 0;
  }

  private void run() {
    this.updateTimer();
    this.action.run();
  }

  private void updateTimer() {
    this.nextRunTime += this.nanosPerTick;

    final long now = this.clock.getAsLong();

    if(-(this.nextRunTime - now) > this.nanosPerTick * 2L * this.framesPerStep) {
      LOGGER.debug("Action running behind, skipping ticks to catch up");
      this.nextRunTime = now + this.nanosPerTick;
    }
  }
}
