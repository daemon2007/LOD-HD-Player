package legend.core.renderer;

/** How often battles are drawn. The battle itself always runs at the original rate; {@link #FPS_60} draws every tick three times. */
public enum BattleFrameRate {
  FPS_20(20),
  FPS_60(60),
  ;

  private static final int TEST_FPS = Integer.getInteger("smoothbattles.testFps", 0);

  /**
   * The one switch for players is the "60 FPS (Experimental)" box in HD Backgrounds and Extras, which makes the HD launcher pass
   * {@code -Dhdbattle.fps=60}. There is no in-game option, so the two can never disagree. Anything other than 60 (or no property at all) is the original 20.
   */
  public static final BattleFrameRate CONFIGURED = fromProperty(System.getProperty("hdbattle.fps"));

  public final int fps;

  BattleFrameRate(final int fps) {
    this.fps = fps;
  }

  static BattleFrameRate fromProperty(final String value) {
    return value != null && value.trim().equals("60") ? FPS_60 : FPS_20;
  }

  /** How many times each tick is drawn when the game ticks {@code tickHz} times per second. Never less than once. */
  public int framesPerTick(final int tickHz) {
    // Test aid, not a setting: -Dsmoothbattles.testFps=120 draws FPS_60 at that rate instead (measuring what a faster draw would cost)
    final int target = this.fps > 20 && TEST_FPS > 0 ? TEST_FPS : this.fps;
    return Math.max(1, target / Math.max(1, tickHz));
  }
}
