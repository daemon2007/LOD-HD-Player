package legend.core.renderer;

import org.junit.jupiter.api.Test;

import java.nio.file.Files;
import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Review fix: a shader whose stage does not compile or whose program does not link is never advertised as usable (graphics card skinning then
 * stays on the CPU path). The graphics API only logs those failures, so the status is what the engine asks.
 */
class ShaderBuildStatusTest {
  @Test
  void aCompileFailureMakesItUnusable() {
    final ShaderBuildStatus status = new ShaderBuildStatus();
    assertTrue(status.usable());
    status.compileFailed();
    assertFalse(status.usable());
    assertEquals("a stage did not compile", status.problem());
  }

  @Test
  void aLinkFailureMakesItUnusable() {
    final ShaderBuildStatus status = new ShaderBuildStatus();
    status.linkFailed();
    assertFalse(status.usable());
    assertEquals("the program did not link", status.problem());
  }

  @Test
  void aReloadStartsClean() {
    final ShaderBuildStatus status = new ShaderBuildStatus();
    status.compileFailed();
    status.linkFailed();
    status.reset();
    assertTrue(status.usable());
    assertNull(status.problem());
  }

  /** The wiring the unit tests cannot run (it needs a graphics context): both failures are recorded, and the skinning gate refuses and cleans up. */
  @Test
  void theEngineWiringRefusesAndCleansUp() throws Exception {
    final String gl = Files.readString(Path.of("src/main/java/legend/core/renderer/opengl/GlShader.java")).replace("\r\n", "\n");
    assertTrue(gl.contains("this.status.compileFailed();"));
    assertTrue(gl.contains("this.status.linkFailed();"));
    assertTrue(gl.contains("return this.shader > 0 && this.status.usable();"));

    final String engine = Files.readString(Path.of("src/main/java/legend/core/renderer/RenderEngine.java")).replace("\r\n", "\n");
    // the set-up of the skinning shader is skipped for a program that failed
    assertTrue(engine.contains("A program that did not compile or link is never set up"));
    final int gate = engine.indexOf("if(!shader.usable()) {", engine.indexOf("public boolean enableSkinning()"));
    assertTrue(gate > 0);
    final String refused = engine.substring(gate, engine.indexOf("return false;", gate));
    assertTrue(refused.contains("this.discardSkinnedShader(shader);"));
    final int discard = engine.indexOf("private void discardSkinnedShader");
    final String body = engine.substring(discard, engine.indexOf("\n  }\n", discard));
    assertTrue(body.contains("shader.delete();"));
    assertTrue(body.contains("ShaderManager.removeShader(SKINNED_SHADER);"));
    assertTrue(body.contains("this.skinnedShaderOptions = null;"));

    // enableSkinning only reports success when the options were kept
    assertTrue(engine.contains("return this.skinnedShaderOptions != null;"));

    // the bow body puts its card mesh under the constructor's rollback
    final String bow = Files.readString(Path.of("src/main/java/legend/game/combat/hd/RigBowBattleHdModel.java")).replace("\r\n", "\n");
    assertTrue(bow.contains("this.gpu = scope.add(HdGpuSkin.create("));
    assertTrue(bow.contains("scope.rollback();"));
  }

  @Test
  void missingUniformsAreNotAFailureButAreReportedAndClearedOnReload() {
    final ShaderBuildStatus status = new ShaderBuildStatus();
    status.missing("jointPalette");
    status.missing("jointPalette");
    assertTrue(status.usable(), "most shaders lack some uniform legitimately");
    assertEquals(java.util.Set.of("jointPalette"), status.missing());
    status.reset();
    assertTrue(status.missing().isEmpty());
  }

  /** Review gaps: the skinning gate refuses a program without its required inputs, an exception after the shader was made discards it, and the build releases what it made. */
  @Test
  void theGapsAreWired() throws Exception {
    final String engine = Files.readString(Path.of("src/main/java/legend/core/renderer/RenderEngine.java")).replace("\r\n", "\n");
    assertTrue(engine.contains("List.of(\"jointPalette\", \"modelIndex\", \"transforms\", \"transforms2\", \"lighting\")"));
    final int enable = engine.indexOf("public boolean enableSkinning()");
    final String body = engine.substring(enable, engine.indexOf("private void discardSkinnedShader"));
    assertTrue(body.contains("shader.missingUniforms().contains(required)"));
    final int lacking = body.indexOf("if(!lacking.isEmpty()) {");
    assertTrue(lacking > 0 && body.substring(lacking, body.indexOf("return false;", lacking)).contains("this.discardSkinnedShader(shader);"));
    final int caught = body.indexOf("catch(final Throwable t)");
    assertTrue(caught > 0 && body.substring(caught).contains("if(shader != null) {") && body.substring(caught).contains("this.discardSkinnedShader(shader);"));

    final String gl = Files.readString(Path.of("src/main/java/legend/core/renderer/opengl/GlShader.java")).replace("\r\n", "\n");
    assertTrue(gl.contains("this.status.missing(name.toString());") && gl.contains("GlShader.this.status.missing(name);"));
    // the options supplier failing gives the program back; an unreadable file leaves no stage behind
    final int supplier = gl.indexOf("this.options = this.optionsSupplier.apply(this);");
    assertTrue(gl.substring(supplier, supplier + 200).contains("glDeleteProgram(this.shader);"));
    assertTrue(gl.indexOf("Files.readString(file)") < gl.indexOf("glCreateShader(type)"));
    assertTrue(gl.contains("this.deleteShaders(stages);\n      throw t;"));
  }
}
