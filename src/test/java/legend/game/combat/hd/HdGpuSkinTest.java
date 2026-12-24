package legend.game.combat.hd;

import legend.core.renderer.QueuedModelSkinned;
import legend.game.submap.fieldparty.FieldPartyRigSkin;
import org.joml.Matrix3f;
import org.junit.jupiter.api.Test;
import org.lwjgl.BufferUtils;

import java.nio.FloatBuffer;
import java.util.Random;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Smooth battles trial, graphics card skinning: the maths of skinned.vsh (mirrored line for line by {@link HdGpuSkin#shaderMath}, fed with the palette
 * exactly as it is packed for the card) agrees with the CPU kernel the game runs ({@link FieldPartyRigSkin#skinVertices}) over many random poses.
 * The shader itself is compared in game by picture (see the report).
 */
class HdGpuSkinTest {
  /** Positions are in native units (hundreds to thousands) in 32-bit floats; they agree to a few parts in a million of their size. Normals are unit vectors. */
  private static final float POSITION_TOLERANCE = 0.01f;
  private static final float NORMAL_TOLERANCE = 1.0e-5f;

  private static float[] randomPalette(final Random random, final int joints) {
    final float[] palette = new float[joints * QueuedModelSkinned.PALETTE_STRIDE];

    for(int j = 0; j < joints; j++) {
      // A rotation, with a uniform scale (the rigs have one) so that the normal matrix is the inverse transpose
      final Matrix3f lin = new Matrix3f().rotateXYZ((random.nextFloat() - 0.5f) * 6.0f, (random.nextFloat() - 0.5f) * 6.0f, (random.nextFloat() - 0.5f) * 6.0f).scale(0.5f + random.nextFloat() * 1.5f);
      final Matrix3f normal = new Matrix3f(lin).invert().transpose();
      final int a = j * QueuedModelSkinned.PALETTE_STRIDE;

      for(int r = 0; r < 3; r++) {
        for(int c = 0; c < 3; c++) {
          palette[a + r * 4 + c] = lin.get(c, r);
          palette[a + 12 + r * 3 + c] = normal.get(c, r);
        }

        palette[a + r * 4 + 3] = (random.nextFloat() - 0.5f) * 800.0f;
      }
    }

    return palette;
  }

  @Test
  void shaderMathMatchesTheCpuKernelOverManyPoses() {
    final Random random = new Random(7);
    final int joints = 60;
    final int vertices = 400;
    final float[] source = new float[vertices * 16];
    final int[] influences = new int[vertices * 4];
    final float[] weights = new float[vertices * 4];

    for(int v = 0; v < vertices; v++) {
      for(int i = 0; i < 3; i++) {
        source[v * 16 + i] = (random.nextFloat() - 0.5f) * 600.0f;
      }

      final float nx = random.nextFloat() - 0.5f;
      final float ny = random.nextFloat() - 0.5f;
      final float nz = random.nextFloat() - 0.5f;
      final float length = (float)Math.sqrt(nx * nx + ny * ny + nz * nz);
      source[v * 16 + 4] = nx / length;
      source[v * 16 + 5] = ny / length;
      source[v * 16 + 6] = nz / length;

      // One to four influences, as the real rigs have, the rest zero
      final int used = 1 + random.nextInt(4);
      float total = 0.0f;

      for(int k = 0; k < 4; k++) {
        influences[v * 4 + k] = random.nextInt(joints);
        weights[v * 4 + k] = k < used ? 0.1f + random.nextFloat() : 0.0f;
        total += weights[v * 4 + k];
      }

      for(int k = 0; k < 4; k++) {
        weights[v * 4 + k] /= total;
      }
    }

    final FloatBuffer packed = BufferUtils.createFloatBuffer(QueuedModelSkinned.MAX_JOINTS * QueuedModelSkinned.VEC4_PER_JOINT * 4);
    final float[] packedArray = new float[joints * QueuedModelSkinned.VEC4_PER_JOINT * 4];
    final float[] cpu = new float[vertices * 16];
    final float[] outPos = new float[3];
    final float[] outNormal = new float[3];
    float worstPosition = 0.0f;
    float worstNormal = 0.0f;

    for(int pose = 0; pose < 50; pose++) {
      final float[] palette = randomPalette(random, joints);
      FieldPartyRigSkin.skinVertices(palette, source, influences, weights, vertices, cpu);
      QueuedModelSkinned.pack(palette, joints, packed);
      packed.get(packedArray);

      for(int v = 0; v < vertices; v++) {
        final int[] joints4 = {influences[v * 4], influences[v * 4 + 1], influences[v * 4 + 2], influences[v * 4 + 3]};
        final float[] weights4 = {weights[v * 4], weights[v * 4 + 1], weights[v * 4 + 2], weights[v * 4 + 3]};
        HdGpuSkin.shaderMath(packedArray, joints4, weights4, new float[] {source[v * 16], source[v * 16 + 1], source[v * 16 + 2]}, new float[] {source[v * 16 + 4], source[v * 16 + 5], source[v * 16 + 6]}, outPos, outNormal);

        for(int i = 0; i < 3; i++) {
          worstPosition = Math.max(worstPosition, Math.abs(outPos[i] - cpu[v * 16 + i]));
          worstNormal = Math.max(worstNormal, Math.abs(outNormal[i] - cpu[v * 16 + 4 + i]));
        }
      }
    }

    assertTrue(worstPosition <= POSITION_TOLERANCE, "largest position difference " + worstPosition);
    assertTrue(worstNormal <= NORMAL_TOLERANCE, "largest normal difference " + worstNormal);
  }

  @Test
  void packedPaletteKeepsTheRowsInTheShadersOrder() {
    final float[] palette = new float[2 * QueuedModelSkinned.PALETTE_STRIDE];

    for(int i = 0; i < palette.length; i++) {
      palette[i] = i + 1;
    }

    final FloatBuffer out = BufferUtils.createFloatBuffer(QueuedModelSkinned.MAX_JOINTS * QueuedModelSkinned.VEC4_PER_JOINT * 4);
    QueuedModelSkinned.pack(palette, 2, out);
    assertEquals(2 * QueuedModelSkinned.VEC4_PER_JOINT * 4, out.remaining());
    final float[] packed = new float[out.remaining()];
    out.get(packed);

    // Joint 0: three affine rows of four, then three normal rows of three padded with a zero
    for(int i = 0; i < 12; i++) {
      assertEquals(palette[i], packed[i]);
    }

    assertEquals(13.0f, packed[12]);
    assertEquals(15.0f, packed[14]);
    assertEquals(0.0f, packed[15]);
    assertEquals(19.0f, packed[20]);
    assertEquals(21.0f, packed[22]);
    assertEquals(0.0f, packed[23]);
    // Joint 1 starts 6 vec4 later
    assertEquals(22.0f, packed[24]);
  }

  @Test
  void cardMeshKeepsTheCpuMeshAndAppendsJointsAndWeights() {
    final float[] base = new float[2 * 16];
    final float[] source = new float[2 * 16];

    for(int i = 0; i < base.length; i++) {
      base[i] = 100 + i;
      source[i] = 200 + i;
    }

    final float[] out = HdGpuSkin.build(base, source, 2, new int[] {3, 4, 5, 6, 7, 8, 9, 10}, new float[] {0.5f, 0.5f, 0, 0, 1, 0, 0, 0});
    assertEquals(2 * HdGpuSkin.STRIDE, out.length);
    // Position and normal come from the rig's source, everything else (w, uv, tpage, clut, colour, flags) from the mesh
    assertEquals(200.0f, out[0]);
    assertEquals(103.0f, out[3]);
    assertEquals(204.0f, out[4]);
    assertEquals(107.0f, out[7]);
    assertEquals(115.0f, out[15]);
    assertEquals(3.0f, out[16]);
    assertEquals(6.0f, out[19]);
    assertEquals(0.5f, out[20]);
    assertEquals(7.0f, out[HdGpuSkin.STRIDE + 16]);
    assertEquals(1.0f, out[HdGpuSkin.STRIDE + 20]);
    assertFalse(Float.isNaN(out[HdGpuSkin.STRIDE + 23]));
  }
}
