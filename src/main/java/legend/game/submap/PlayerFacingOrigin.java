package legend.game.submap;

/**
 * Movement rotation smoothing must not overwrite a scripted turn of the player (upstream issue 2895). The movement code reads the analog magnitude and then
 * runs scriptFacePoint, so a player scriptFacePoint that follows a magnitude read in the same render tick came from the movement code. Smoothing is only
 * performed while the player's latest scriptFacePoint came from movement.
 * <p>
 * The magnitude read is only meaningful within one render tick, so it is cleared every tick. The result of the latest player scriptFacePoint is kept until the
 * next one, because scripts do not run on every render tick but the smoothing step still does and must still see where the turn came from.
 * <p>
 * Known limit: if the movement script reads the stick but stops before facing, and another script faces the player in the same tick, that turn is
 * still taken for movement. Nothing in the retail scripts is known to do this, and telling the two apart would need a hook in the script runner.
 */
final class PlayerFacingOrigin {
  private boolean analogMagnitudeRead;
  private boolean facingFromMovement;

  void analogMagnitudeRead() {
    this.analogMagnitudeRead = true;
  }

  /** Called whenever scriptFacePoint turns the player */
  void playerFaced() {
    this.facingFromMovement = this.analogMagnitudeRead;
    this.analogMagnitudeRead = false;
  }

  /** A script turned the player directly (set rotation, face camera): this always wins over movement smoothing until the movement code faces again */
  void scriptedTurn() {
    this.facingFromMovement = false;
    this.analogMagnitudeRead = false;
  }

  /** The submap is unloading, nothing from the old map may carry over */
  void reset() {
    this.facingFromMovement = false;
    this.analogMagnitudeRead = false;
  }

  void renderTick() {
    this.analogMagnitudeRead = false;
  }

  boolean facingFromMovement() {
    return this.facingFromMovement;
  }
}
