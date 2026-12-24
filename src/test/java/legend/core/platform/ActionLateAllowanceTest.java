package legend.core.platform;

import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.function.LongSupplier;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Smooth battles: how late a frame may run before the timer gives up catching up is the same real time (two steps of the game) whether a step is drawn
 * once or three times, and nothing changes for an action that doesn't say how many frames make up a step. Everything runs on a clock that the test moves, no sleeping.
 */
class ActionLateAllowanceTest {
  private static final long MS = 1_000_000L;
  private static final long START = 1_000_000_000_000L;

  private static final class Clock implements LongSupplier {
    long now = START;

    @Override
    public long getAsLong() {
      return this.now;
    }
  }

  /** An action that is {@code lateMs} behind after the run that is about to start has moved its schedule on */
  private static Action lateBy(final Clock clock, final int fps, final int framesPerStep, final long lateMs) {
    final Action action = new Action(() -> { }, fps, clock);
    if(framesPerStep > 0) {
      action.setExpectedFps(fps, framesPerStep);
    }

    // The schedule starts one frame after the clock, a run moves it on by another one
    final long period = 1_000_000_000L / fps;
    clock.now = START + 2 * period + lateMs * MS;
    assertTrue(action.isReady());
    action.tick();
    return action;
  }

  /** Still catching up: the schedule wasn't moved to the present, so the next run is already due */
  private static boolean givesUp(final Action action, final long period) {
    return action.nanosUntilNextRun() == period;
  }

  @Test
  void twoStepsAreTheSameRealTimeWhetherAStepIsDrawnOnceOrThreeTimes() {
    // 20 steps a second drawn once, and drawn three times at 60 frames a second
    for(final long late : new long[] {40, 80, 99}) {
      assertFalse(givesUp(lateBy(new Clock(), 20, 1, late), 50 * MS), "20 FPS, " + late + " ms late");
      assertFalse(givesUp(lateBy(new Clock(), 60, 3, late), 1_000_000_000L / 60), "60 FPS, " + late + " ms late");
    }

    for(final long late : new long[] {101, 150, 400}) {
      assertTrue(givesUp(lateBy(new Clock(), 20, 1, late), 50 * MS), "20 FPS, " + late + " ms late");
      assertTrue(givesUp(lateBy(new Clock(), 60, 3, late), 1_000_000_000L / 60), "60 FPS, " + late + " ms late");
    }
  }

  @Test
  void theAllowanceScalesWithTheGameSpeedLikeAStepDoes() {
    // At double speed a step is 25 ms, so two steps are 50 ms, drawn once or three times
    assertFalse(givesUp(lateBy(new Clock(), 40, 1, 49), 25 * MS));
    assertTrue(givesUp(lateBy(new Clock(), 40, 1, 51), 25 * MS));
    assertFalse(givesUp(lateBy(new Clock(), 120, 3, 49), 1_000_000_000L / 120));
    assertTrue(givesUp(lateBy(new Clock(), 120, 3, 51), 1_000_000_000L / 120));
  }

  @Test
  void anActionThatDoesNotSayWhatAStepIsKeepsTwoFramesAtItsOwnRate() {
    // Input and the window at the usual 60 frames a second: 33 ms, as before
    final long period = 1_000_000_000L / 60;
    assertFalse(givesUp(lateBy(new Clock(), 60, 0, 30), period));
    assertTrue(givesUp(lateBy(new Clock(), 60, 0, 36), period));
    // One frame per step is the same thing
    assertFalse(givesUp(lateBy(new Clock(), 60, 1, 30), period));
    assertTrue(givesUp(lateBy(new Clock(), 60, 1, 36), period));
  }

  @Test
  void aNewFrameRateThatSaysNothingGoesBackToTwoFrames() {
    // What FMVs and the like do after a battle: they set the rate only
    final Clock clock = new Clock();
    final Action action = new Action(() -> { }, 60, clock);
    action.setExpectedFps(60, 3);
    action.setExpectedFps(60);
    clock.now = START + 2 * (1_000_000_000L / 60) + 50 * MS;
    action.tick();
    assertTrue(givesUp(action, 1_000_000_000L / 60));
  }

  @Test
  void givingUpDoesNotBringABurstAndNotGivingUpKeepsCatchingUp() {
    final long period = 1_000_000_000L / 60;
    final Action behind = lateBy(new Clock(), 60, 3, 90);
    // Within the allowance: the next frame is due now, the schedule is left alone
    assertTrue(behind.isReady());
    assertEquals(-90 * MS, behind.nanosUntilNextRun());

    final Action gaveUp = lateBy(new Clock(), 60, 3, 120);
    // Over it: the schedule jumps to one frame from now, so nothing is due in a burst
    assertFalse(gaveUp.isReady());
    assertEquals(period, gaveUp.nanosUntilNextRun());
  }

  /** What an action does as the render engine uses it: the first draw of a step runs the game, the others draw it again unless they are already late */
  private static double msPerStep(final int fps, final int framesPerStep, final int said, final long workMs, final int steps) {
    final Clock clock = new Clock();
    final int[] pending = {0};
    final int[] ticks = {0};
    final Action[] holder = new Action[1];
    final Runnable draw = () -> {
      while(pending[0] > 0 && holder[0].skipLateTick()) {
        pending[0]--;
      }

      if(pending[0] > 0) {
        pending[0]--;
        clock.now += MS / 2;
      } else {
        ticks[0]++;
        clock.now += workMs * MS;
        pending[0] = framesPerStep - 1;
      }
    };
    holder[0] = new Action(draw, fps, clock);
    holder[0].setExpectedFps(fps, said);

    while(ticks[0] < steps) {
      final long wait = holder[0].nanosUntilNextRun();
      if(wait > 0) {
        clock.now += wait;
      }

      holder[0].tick();
    }

    return (clock.now - START) / (double)steps / MS;
  }

  @Test
  void aSlowStepCostsLessTimeAtSixtyThanBefore() {
    for(final long work : new long[] {55, 66, 80}) {
      // Three frames per step, said to the action, and the same without saying (which is how it worked until now)
      final double said = msPerStep(60, 3, 3, work, 200);
      final double before = msPerStep(60, 3, 1, work, 200);
      assertTrue(said < before - 5.0, "work " + work + " ms: " + said + " ms per step against " + before + " before");
    }
  }

  @Test
  void aStepThatFitsCostsExactlyItsTimeAtBothRates() {
    assertEquals(50.0, msPerStep(20, 1, 1, 40, 200), 0.5);
    assertEquals(50.0, msPerStep(60, 3, 3, 40, 200), 0.5);
  }

  /** Golden: the run times of a 60 FPS-off action, recorded before the change (the rule of 3f5f1b6d), for a sequence with stutters; 0 frames per step is an action that never says */
  private static List<Long> timeline(final int fps, final int framesPerStep) {
    final long[] workMs = {10, 60, 30, 200, 5, 5, 90, 40, 40, 120, 8, 70, 70, 70, 300, 2};
    final Clock clock = new Clock();
    final Action action = new Action(() -> { }, fps, clock);
    if(framesPerStep > 0) {
      action.setExpectedFps(fps, framesPerStep);
    }

    final List<Long> line = new ArrayList<>();
    for(final long work : workMs) {
      final long wait = action.nanosUntilNextRun();
      if(wait > 0) {
        clock.now += wait;
      }

      action.tick();
      line.add(clock.now - START);
      line.add(action.nanosUntilNextRun());
      clock.now += work * MS;
    }

    return line;
  }

  private static final List<Long> GOLDEN_20 = List.of(
    50000000L, 50000000L, 100000000L, 50000000L,
    160000000L, 40000000L, 200000000L, 50000000L,
    400000000L, -100000000L, 405000000L, -55000000L,
    410000000L, -10000000L, 500000000L, -50000000L,
    540000000L, -40000000L, 580000000L, -30000000L,
    700000000L, -100000000L, 708000000L, -58000000L,
    778000000L, -78000000L, 848000000L, -98000000L,
    918000000L, 50000000L, 1218000000L, 50000000L
  );

  private static final List<Long> GOLDEN_60 = List.of(
    16666666L, 16666666L, 33333332L, 16666666L,
    93333332L, -26666668L, 123333332L, 16666666L,
    323333332L, 16666666L, 339999998L, 16666666L,
    356666664L, 16666666L, 446666664L, 16666666L,
    486666664L, -6666668L, 526666664L, -30000002L,
    646666664L, 16666666L, 663333330L, 16666666L,
    733333330L, 16666666L, 803333330L, 16666666L,
    873333330L, 16666666L, 1173333330L, 16666666L
  );

  @Test
  void withTheSettingOffTheTimingOfTheRunsIsExactlyWhatItWas() {
    assertEquals(GOLDEN_20, timeline(20, 1));
    assertEquals(GOLDEN_20, timeline(20, 0));
    assertEquals(GOLDEN_60, timeline(60, 1));
    assertEquals(GOLDEN_60, timeline(60, 0));
  }
}
