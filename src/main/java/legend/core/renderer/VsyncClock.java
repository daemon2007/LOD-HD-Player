package legend.core.renderer;

import java.util.function.BooleanSupplier;

/**
 * The game's count of vertical syncs, which fades are timed by (see {@code FullScreenEffects}). A drawn frame is worth {@code 60 * speed / fps} of them, so
 * a step of the game is worth 3 however many frames it is drawn as.
 */
final class VsyncClock {
  private double count;

  /** Whole syncs counted so far. This is what the game sees. */
  int value() {
    return (int)this.count;
  }

  /** Syncs with the fraction kept, for what is animated by it on screen */
  double exact() {
    return this.count;
  }

  /** One frame was drawn */
  void drawn(final double syncsPerFrame) {
    this.count += syncsPerFrame;
  }

  /**
   * Drops the in-between frames of the current tick that are already late, as {@link FrameInterpolator#dropLateFrames} does.
   *
   * @return true if that used up the rest of the tick, so the game has to tick right away
   */
  boolean dropLate(final FrameInterpolator interpolator, final BooleanSupplier late, final double syncsPerFrame) {
    final int before = interpolator.frameIndex();
    final boolean finished = interpolator.dropLateFrames(late);
    // A dropped frame is time that passed all the same, so it counts as one that was drawn
    this.count += (interpolator.frameIndex() - before) * syncsPerFrame;
    return finished;
  }
}
