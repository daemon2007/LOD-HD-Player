package legend.game.submap;

/**
 * Movement rotation smoothing must not overwrite a scripted turn of the player (upstream issue 2895). The movement code reads the analog magnitude and then
 * runs scriptFacePoint, so a player scriptFacePoint that follows a magnitude read in the same render tick came from the movement code. Smoothing is only
 * performed while the player's latest scriptFacePoint came from movement.
 * <p>
 * The magnitude read is only meaningful within one render tick, so it is cleared every tick. The result of the latest player scriptFacePoint is kept until the
 * next one, because scripts do not run on every render tick but the smoothing step still does and must still see where the turn came from.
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

  void renderTick() {
    this.analogMagnitudeRead = false;
  }

  boolean facingFromMovement() {
    return this.facingFromMovement;
  }
}
