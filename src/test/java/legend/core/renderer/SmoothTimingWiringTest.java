package legend.core.renderer;

import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Smooth battles: the timing code (frames per step for the late allowance, the count of dropped frames for fades) only helps if the game loop and the renderer
 * actually use it. These read the sources and fail if a refactor stops doing so; the behaviour itself is tested in ActionLateAllowanceTest and VsyncClockTest.
 */
class SmoothTimingWiringTest {
  private static final Path SOURCE = Path.of("src", "main", "java").toAbsolutePath();

  private static String read(final String file) throws IOException {
    return Files.readString(SOURCE.resolve(file), StandardCharsets.UTF_8).replaceAll("\\s+", " ");
  }

  @Test
  void theGameLoopTellsTheWindowHowManyFramesMakeAStep() throws IOException {
    final String loop = read("legend/game/Scus94491BpeSegment.java");
    assertTrue(loop.contains("RENDERER.window().setFpsLimit(fps, framesPerTick);"), "gameLoop must pass framesPerTick to the window");
    assertFalse(loop.contains("RENDERER.window().setFpsLimit(fps);"), "gameLoop must not set the rate without the frames per step");
  }

  @Test
  void bothWindowsPassTheFramesPerStepOnToTheTimer() throws IOException {
    for(final String window : new String[] {"SdlWindow", "NoopWindow"}) {
      final String source = read("legend/core/platform/" + window + ".java");
      assertTrue(source.contains("public void setFpsLimit(final int limit, final int framesPerStep) { this.render.setExpectedFps(limit, framesPerStep); }"), window);
    }
  }

  @Test
  void theRendererCountsDroppedFramesForFades() throws IOException {
    final String renderer = read("legend/core/renderer/RenderEngine.java");
    assertTrue(renderer.contains("this.vsync.dropLate(this.interpolator, this.window::skipLateFrame, this.syncsPerFrame())"), "late frames must be dropped through VsyncClock");
    assertTrue(renderer.contains("this.vsync.drawn(this.syncsPerFrame());"), "drawn frames must be counted by VsyncClock");
    assertTrue(renderer.contains("return this.vsync.value();"), "the game must read the count from VsyncClock");
    assertFalse(renderer.contains("interpolator.dropLateFrames("), "RenderEngine must not drop frames without counting them");
  }

  @Test
  void theTimerUsesTheFramesPerStep() throws IOException {
    final String action = read("legend/core/platform/Action.java");
    assertTrue(action.contains("this.nanosPerTick * 2L * this.framesPerStep"), "the give-up limit must be counted in steps");
  }
}
