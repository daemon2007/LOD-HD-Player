package legend.core.renderer;

import org.lwjgl.BufferUtils;

import javax.annotation.Nullable;
import java.nio.FloatBuffer;

/**
 * A model whose vertices are skinned on the graphics card from a joint palette (see skinned.vsh). Everything else is a standard model, so lighting,
 * translucency and blending of the queued transform work as they do for {@link QueuedModelStandard}.
 */
public class QueuedModelSkinned extends QueuedModelStandard {
  /** The palette layout of {@code FieldPartyRigSkin}: per joint a row-major 3x4 affine, then a row-major 3x3 normal matrix */
  public static final int PALETTE_STRIDE = 21;
  /** What the shader receives per joint, in {@code vec4}s */
  public static final int VEC4_PER_JOINT = 6;
  /** The size of the shader's palette array */
  public static final int MAX_JOINTS = 96;

  @Nullable
  private float[] palette;
  private int joints;
  private final FloatBuffer packed = BufferUtils.createFloatBuffer(MAX_JOINTS * VEC4_PER_JOINT * 4);

  @SuppressWarnings("unchecked")
  public QueuedModelSkinned(final RenderBatch batch, final Shader<?> shader, final ShaderOptionsSkinned shaderOptions, final FloatBuffer lightingBuffer) {
    super(batch, (Shader<ShaderOptionsStandard>)shader, shaderOptions, lightingBuffer);
  }

  /** The palette of the frame to draw. Held by reference, so a body that blends can write the next frame into the same array. */
  public QueuedModelSkinned palette(final float[] palette, final int joints) {
    this.palette = palette;
    this.joints = joints;
    return this;
  }

  /** Packs a palette into the shader's layout: 6 vec4 per joint. Public for tests. */
  public static void pack(final float[] palette, final int joints, final FloatBuffer out) {
    out.clear();

    for(int j = 0; j < joints; j++) {
      final int a = j * PALETTE_STRIDE;

      // Affine rows 0 to 2 are already four floats each
      for(int i = 0; i < 12; i++) {
        out.put(palette[a + i]);
      }

      // Normal matrix rows 0 to 2 are three floats each, padded to a vec4
      for(int r = 0; r < 3; r++) {
        out.put(palette[a + 12 + r * 3]).put(palette[a + 12 + r * 3 + 1]).put(palette[a + 12 + r * 3 + 2]).put(0.0f);
      }
    }

    out.flip();
  }

  @Override
  public void useShader(final int modelIndex, final int discardMode) {
    super.useShader(modelIndex, discardMode);

    if(this.palette != null) {
      pack(this.palette, this.joints, this.packed);
      ((ShaderOptionsSkinned)this.shaderOptions).jointPalette(this.packed);
    }
  }
}
