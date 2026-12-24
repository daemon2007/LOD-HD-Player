package legend.game.renderer;

import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertTrue;

/** A lit vertex colour must always have its alpha written (upstream issue 2875), otherwise it is undefined. */
class LitShaderAlphaTest {
  @Test
  void everyLitBranchWritesAlpha() throws IOException {
    for(final String name : List.of("battle_tmd", "skinned", "standard", "tmd")) {
      final List<String> lines = Files.readAllLines(Path.of("gfx", "shaders", name + ".vsh"));
      int rgbWrites = 0;

      for(int i = 0; i < lines.size(); i++) {
        final String line = lines.get(i);

        if(line.contains("vertColour.rgb =") && !line.contains("battleColour")) {
          rgbWrites++;
          assertTrue(lines.get(i + 1).contains("vertColour.a = 1.0;"), name + ".vsh line " + (i + 1) + " writes rgb without alpha");
        }
      }

      assertTrue(rgbWrites > 0, name + ".vsh has no lit colour write to check");
    }
  }

  @Test
  void battleUniformLitBranchWritesAlpha() throws IOException {
    final String source = Files.readString(Path.of("gfx", "shaders", "battle_tmd.vsh"));
    final int branch = source.indexOf("vertColour.rgb = inColour.rgb * battleColour.rgb;");
    assertTrue(branch >= 0);
    final int alpha = source.indexOf("vertColour.a = 1.0;", branch);
    final int nextBranch = source.indexOf("else if(lit)", branch);
    assertTrue(alpha >= 0, "battle_tmd.vsh never writes alpha after the uniform-lit colour");
    assertTrue(nextBranch >= 0, "battle_tmd.vsh has no lit branch after the uniform-lit colour");
    assertTrue(alpha < nextBranch, "alpha is written outside the uniform-lit branch");
  }
}
