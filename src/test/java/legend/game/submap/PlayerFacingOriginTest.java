package legend.game.submap;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class PlayerFacingOriginTest {
  @Test
  void facingAfterAMagnitudeReadComesFromMovement() {
    final PlayerFacingOrigin origin = new PlayerFacingOrigin();
    origin.renderTick();
    origin.analogMagnitudeRead();
    origin.playerFaced();
    assertTrue(origin.facingFromMovement());
  }

  @Test
  void aScriptedTurnWithoutAMagnitudeReadWins() {
    final PlayerFacingOrigin origin = new PlayerFacingOrigin();
    origin.renderTick();
    origin.analogMagnitudeRead();
    origin.playerFaced();

    // Same tick, a cutscene script faces the player after the movement code: smoothing must not overwrite it
    origin.playerFaced();
    assertFalse(origin.facingFromMovement());
  }

  @Test
  void originSurvivesRenderTicksWithoutScripts() {
    final PlayerFacingOrigin origin = new PlayerFacingOrigin();
    origin.renderTick();
    origin.analogMagnitudeRead();
    origin.playerFaced();

    // The second smoothing step runs on a render tick where no script runs
    origin.renderTick();
    assertTrue(origin.facingFromMovement());
    origin.renderTick();
    assertTrue(origin.facingFromMovement());
  }

  @Test
  void aMagnitudeReadFromAnEarlierTickDoesNotMakeALaterScriptedTurnLookLikeMovement() {
    final PlayerFacingOrigin origin = new PlayerFacingOrigin();
    origin.renderTick();
    origin.analogMagnitudeRead(); // stick centred: read, but no scriptFacePoint

    origin.renderTick();
    origin.playerFaced(); // a cutscene turn on the next tick
    assertFalse(origin.facingFromMovement());
  }

  @Test
  void startsWithoutMovementOrigin() {
    assertFalse(new PlayerFacingOrigin().facingFromMovement());
  }
}
