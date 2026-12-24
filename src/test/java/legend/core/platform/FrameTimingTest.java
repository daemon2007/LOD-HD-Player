package legend.core.platform;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Smooth battles trial: input has to outlive in-between frames, and late in-between frames are skipped without moving the timing of the rest. */
class FrameTimingTest {
  private static final class CountingManager extends NoopPlatformManager {
    int cleared;

    @Override
    public void clearPressed() {
      this.cleared++;
    }
  }

  private static final class TestWindow extends NoopWindow {
    boolean keep;

    TestWindow(final PlatformManager manager) {
      super(manager, 320, 240);
      this.events().onDraw(() -> this.setKeepPressed(this.keep));
    }

    void draw(final PlatformManager manager, final boolean keep) {
      this.keep = keep;
      this.drawFrame(manager);
    }
  }

  @Test
  void pressesSurviveInBetweenFramesAndAreClearedByTheFrameThatTicksTheGame() {
    final CountingManager manager = new CountingManager();
    final TestWindow window = new TestWindow(manager);

    window.draw(manager, true);
    window.draw(manager, true);
    assertEquals(0, manager.cleared);

    window.draw(manager, false);
    assertEquals(1, manager.cleared);
  }

  @Test
  void theKeepFlagOfOneFrameDoesNotLeakIntoTheNext() {
    final CountingManager manager = new CountingManager();
    final TestWindow window = new TestWindow(manager);
    window.draw(manager, true);
    assertEquals(0, manager.cleared);

    window.draw(manager, false);
    assertEquals(1, manager.cleared);
    window.draw(manager, false);
    assertEquals(2, manager.cleared);
  }

  @Test
  void aLateFrameIsSkippedWithoutShiftingTheFramesAfterIt() throws InterruptedException {
    final Action action = new Action(() -> { }, 100);
    // The first frame is due one period from now
    assertFalse(action.isReady());
    assertFalse(action.skipLateTick());

    Thread.sleep(25);
    final long dueBefore = action.nanosUntilNextRun();
    assertTrue(dueBefore < 0);
    assertTrue(action.skipLateTick());
    // The skipped frame was paid for exactly one period: the frame after it is still on the original schedule
    assertEquals(dueBefore + 10_000_000L, action.nanosUntilNextRun(), 2_000_000L);
  }
}
