package legend.core.renderer;

/**
 * How a queued model is blended when battles are drawn more often than the game ticks.
 * <p>
 * Adapted from {@code InterpolationMode} in qmqz/Limitless-Dragoon, tag release-1.0 (tip commit a0ce1c3d), AGPL-3.0, which this project is also licensed under. Only the modes battles need are kept.
 */
public enum InterpolationMode {
  /** Always drawn exactly as queued (also used by bodies that blend themselves, see {@link FrameInterpolator.PoseBlender}) */
  NONE,
  /** Each model is blended, or snapped if it jumped, on its own (e.g. particles) */
  INDIVIDUAL,
  /** All models belong to one body. If the body jumps, they all snap so that it never gets pulled apart. */
  RIGID,
}
