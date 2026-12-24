package legend.game.combat.hd;

import com.google.gson.JsonParser;
import legend.core.renderer.QueuedModelSkinned;
import legend.game.combat.trellis.TrellisMeshData;
import legend.game.submap.fieldparty.FieldPartyRigSkin;
import org.joml.Matrix3f;
import org.junit.jupiter.api.Assumptions;
import org.junit.jupiter.api.Test;
import org.lwjgl.BufferUtils;

import java.nio.FloatBuffer;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Random;
import java.util.stream.Stream;

import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Smooth battles trial: the card's skinning maths against the CPU kernel on each character's real skin data (every vertex, real weights and joint counts).
 * Needs the built-in HD battle assets that the Player package carries, which are not in the repository: it is not part of a tier, it looks for them in
 * {@code -Dsmooth.assets} (default {@code ../builtin-npcs-runtime/runtime/assets}) and is skipped when they are absent. Run:
 * {@code gradlew test --tests *HdGpuSkinRealDataTest}.
 */
class HdGpuSkinRealDataTest {
  /** The vertex array the body classes build their CPU mesh from */
  private static final class HdLightingVertices {
    static float[] of(final TrellisMeshData data) {
      return legend.game.combat.trellis.HdLighting.vertices(data);
    }
  }

  private static final float POSITION_TOLERANCE = 0.01f;
  private static final float NORMAL_TOLERANCE = 1.0e-5f;

  @Test
  void everyBuiltInBattleBodyAgreesWithTheCpuKernel() throws Exception {
    final Path assets = Path.of(System.getProperty("smooth.assets", "../builtin-npcs-runtime/runtime/assets"));
    Assumptions.assumeTrue(Files.isDirectory(assets), "built-in HD assets not available here");
    final List<Path> bodies = new ArrayList<>();

    try(Stream<Path> top = Files.list(assets)) {
      for(final Path dir : (Iterable<Path>)top::iterator) {
        try(Stream<Path> inner = Files.list(dir)) {
          inner.filter(p -> p.getFileName().toString().contains("battle-rig") && Files.exists(p.resolve("bind.json")) && Files.exists(p.resolve("mesh.trls"))).forEach(bodies::add);
        }
      }
    }

    Assumptions.assumeFalse(bodies.isEmpty(), "no battle bodies found");
    final Random random = new Random(11);

    for(final Path body : bodies) {
      final var manifest = JsonParser.parseString(Files.readString(body.resolve("manifest.json"))).getAsJsonObject();
      final byte[] meshBytes = Files.readAllBytes(body.resolve("mesh.trls"));
      final var data = TrellisMeshData.decode(meshBytes);
      final FieldPartyRigSkin skin = new FieldPartyRigSkin(data.vertices(), body, manifest.get("source_sha256").getAsString(), null);
      final int joints = skin.joints();
      assertTrue(joints <= QueuedModelSkinned.MAX_JOINTS, body + " has " + joints + " joints");
      // Every built-in body takes the card path, and the fallbacks name their reason
      org.junit.jupiter.api.Assertions.assertNull(HdGpuSkin.fallbackReason(skin, HdLightingVertices.of(data)), body.toString());
      org.junit.jupiter.api.Assertions.assertEquals("the mesh does not belong to the rig", HdGpuSkin.fallbackReason(skin, new float[16]));
      skin.setDualQuaternion(true);
      assertTrue(HdGpuSkin.fallbackReason(skin, HdLightingVertices.of(data)).contains("dual quaternions"));
      skin.setDualQuaternion(false);
      final int count = skin.vertexCount();
      final int[] influences = new int[count * 4];
      final float[] weights = new float[count * 4];

      for(int v = 0; v < count; v++) {
        for(int k = 0; k < 4; k++) {
          influences[v * 4 + k] = skin.influenceOf(v, k);
          weights[v * 4 + k] = skin.weightOf(v, k);
        }
      }

      final float[] source = skin.sourceCopy();
      final float[] cpu = new float[count * 16];
      final FloatBuffer packed = BufferUtils.createFloatBuffer(QueuedModelSkinned.MAX_JOINTS * QueuedModelSkinned.VEC4_PER_JOINT * 4);
      final float[] packedArray = new float[joints * QueuedModelSkinned.VEC4_PER_JOINT * 4];
      final float[] outPos = new float[3];
      final float[] outNormal = new float[3];
      float worstPosition = 0.0f;
      float worstNormal = 0.0f;

      for(int pose = 0; pose < 3; pose++) {
        final float[] palette = new float[joints * QueuedModelSkinned.PALETTE_STRIDE];

        for(int j = 0; j < joints; j++) {
          final Matrix3f lin = new Matrix3f().rotateXYZ((random.nextFloat() - 0.5f) * 3.0f, (random.nextFloat() - 0.5f) * 3.0f, (random.nextFloat() - 0.5f) * 3.0f);
          final Matrix3f normal = new Matrix3f(lin).invert().transpose();
          final int a = j * QueuedModelSkinned.PALETTE_STRIDE;

          for(int r = 0; r < 3; r++) {
            for(int c = 0; c < 3; c++) {
              palette[a + r * 4 + c] = lin.get(c, r);
              palette[a + 12 + r * 3 + c] = normal.get(c, r);
            }

            palette[a + r * 4 + 3] = (random.nextFloat() - 0.5f) * 600.0f;
          }
        }

        FieldPartyRigSkin.skinVertices(palette, source, influences, weights, count, cpu);
        QueuedModelSkinned.pack(palette, joints, packed);
        packed.get(packedArray);

        for(int v = 0; v < count; v++) {
          HdGpuSkin.shaderMath(packedArray, new int[] {influences[v * 4], influences[v * 4 + 1], influences[v * 4 + 2], influences[v * 4 + 3]},
            new float[] {weights[v * 4], weights[v * 4 + 1], weights[v * 4 + 2], weights[v * 4 + 3]},
            new float[] {source[v * 16], source[v * 16 + 1], source[v * 16 + 2]}, new float[] {source[v * 16 + 4], source[v * 16 + 5], source[v * 16 + 6]}, outPos, outNormal);

          for(int i = 0; i < 3; i++) {
            worstPosition = Math.max(worstPosition, Math.abs(outPos[i] - cpu[v * 16 + i]));
            worstNormal = Math.max(worstNormal, Math.abs(outNormal[i] - cpu[v * 16 + 4 + i]));
          }
        }
      }

      System.out.printf("REALDATA %s joints=%d vertices=%d worstPosition=%.6f worstNormal=%.8f%n", body, joints, count, worstPosition, worstNormal);
      assertTrue(worstPosition <= POSITION_TOLERANCE, body + " largest position difference " + worstPosition);
      assertTrue(worstNormal <= NORMAL_TOLERANCE, body + " largest normal difference " + worstNormal);
    }
  }
}
