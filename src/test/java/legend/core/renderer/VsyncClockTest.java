package legend.core.renderer;

import org.junit.jupiter.api.Test;

import java.util.List;
import java.util.function.BooleanSupplier;

import static org.junit.jupiter.api.Assertions.assertEquals;

/**
 * Smooth battles: fades are timed by the count of vertical syncs, which has to grow by 3 per step of the game whether the step is drawn once, drawn three
 * times, or drawn once with two frames dropped for being late.
 */
class VsyncClockTest {
  private static final int FPS = 60;

  private final FrameInterpolator interpolator = new FrameInterpolator();
  private final VsyncClock clock = new VsyncClock();
  private final RenderBatch batch = new RenderBatch(null, null);
  private final BasicCamera camera = new BasicCamera(0.0f, 0.0f);

  /** One pass through the draw of the render engine: drop late frames, then either draw the next one of the tick or let the game tick, then count the frame */
  private void draw(final int frames, final int fps, final BooleanSupplier late, final double syncsPerFrame) {
    this.clock.dropLate(this.interpolator, late, syncsPerFrame);

    if(this.interpolator.hasPendingFrame()) {
      this.interpolator.nextFrame();
    } else {
      this.batch.reset();
      this.interpolator.request(frames, fps);
      this.interpolator.capture(this.batch, List.of(), this.camera, fps);
    }

    this.clock.drawn(syncsPerFrame);
  }

  private void play(final int frames, final int fps, final int draws, final BooleanSupplier late, final double syncsPerFrame) {
    for(int i = 0; i < draws; i++) {
      this.draw(frames, fps, late, syncsPerFrame);
    }
  }

  @Test
  void aStepIsWorthThreeSyncsWhenEveryFrameIsDrawn() {
    // 10 steps of 3 frames, then the first frame of the 11th step
    this.play(3, FPS, 31, () -> false, 1.0);
    assertEquals(31, this.clock.value());
  }

  @Test
  void droppedFramesStillCount() {
    // Every in-between frame is late and dropped: each draw is the first of a new step, and has to be worth the whole step
    this.play(3, FPS, 11, () -> true, 1.0);
    assertEquals(3 * 10 + 1, this.clock.value());
  }

  @Test
  void aMixOfDroppedAndDrawnFramesCountsEveryFrameOfTheTick() {
    // Late on every other check: some ticks lose one frame, some two, some none
    final int[] checks = {0};
    final int[] steps = {0};
    final BooleanSupplier late = () -> checks[0]++ % 3 != 1;
    // Run until 40 steps have started, counting the draw that starts each
    while(steps[0] < 40) {
      final long before = this.interpolator.tick();
      this.draw(3, FPS, late, 1.0);
      if(this.interpolator.tick() != before) {
        steps[0]++;
      }
    }

    // The last draw started step 40: the 39 steps before it are complete, and it is the first frame of the next
    assertEquals(3 * 39 + 1, this.clock.value());
    assertEquals(40, steps[0]);
  }

  @Test
  void withNothingInterpolatedTheCountIsExactlyWhatItWas() {
    // The setting off: one frame per tick at 20 frames a second, 3 syncs a frame, and nothing is ever dropped
    final double[] expected = new double[40];
    double sum = 0.0;
    for(int i = 0; i < expected.length; i++) {
      sum += 60.0d * 1 / 20;
      expected[i] = sum;
    }

    for(int i = 0; i < expected.length; i++) {
      this.draw(1, 20, () -> true, 3.0);
      assertEquals(expected[i], this.clock.exact(), 0.0);
      assertEquals((int)expected[i], this.clock.value());
    }
  }

  @Test
  void aFractionOfASyncIsKept() {
    // A frame can be worth part of a sync; the whole part is what the game sees
    final VsyncClock fraction = new VsyncClock();
    for(int i = 0; i < 7; i++) {
      fraction.drawn(0.5);
    }

    assertEquals(3, fraction.value());
    assertEquals(3.5, fraction.exact(), 0.0);
  }
}
