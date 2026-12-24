package legend.game.combat.hd;

import legend.core.renderer.BufferUsage;
import legend.core.renderer.Mesh;
import legend.core.renderer.MeshObj;
import legend.core.renderer.QueuedModelSkinned;
import legend.core.renderer.VertexOrder;
import legend.game.submap.fieldparty.FieldPartyRigSkin;
import org.apache.logging.log4j.LogManager;
import org.apache.logging.log4j.Logger;

import javax.annotation.Nullable;

import static legend.core.GameEngine.RENDERER;

/**
 * Smooth battles trial: a second copy of an HD body's mesh that is uploaded once, with up to four joint indices and weights per vertex, so that the
 * graphics card skins it from the joint palette (skinned.vsh) instead of the CPU rewriting and re-uploading every vertex each frame. Off unless
 * {@code -Dhdbattle.gpuskin} is {@code dart} (or {@code true}) or {@code all}. A body that cannot use it (no desktop OpenGL, too many joints,
 * the shader does not compile) simply keeps today's CPU skinning.
 */
public final class HdGpuSkin {
  /** Test aid ({@code -Dhdbattle.gpuskin.compare=true}): a card-skinned body also queues its CPU-skinned twin, and this chooses which of the two is drawn */
  public static volatile boolean compareShowCard = true;
  static final boolean COMPARE = Boolean.getBoolean("hdbattle.gpuskin.compare");

  private static final Logger LOGGER = LogManager.getLogger(HdGpuSkin.class);
  private static final String SCOPE = System.getProperty("hdbattle.gpuskin", "").trim().toLowerCase();
  /** Floats per vertex of the card mesh: the 16 of the CPU mesh, 4 joint indices and 4 weights */
  static final int STRIDE = 24;

  final Mesh mesh;
  final MeshObj object;
  final int joints;

  private HdGpuSkin(final Mesh mesh, final MeshObj object, final int joints) {
    this.mesh = mesh;
    this.object = object;
    this.joints = joints;
  }

  static boolean wanted(final int charId) {
    return switch(SCOPE) {
      // The party only: Doel (charId -1, the same class) and every other enemy stay on the CPU
      case "all" -> charId >= 0;
      case "dart", "true" -> charId == 0;
      default -> false;
    };
  }

  /** The vertex data of the card mesh. {@code base} is the CPU mesh's initial vertex array, {@code source} the rig's rest pose (position at 0, normal at 4). */
  static float[] build(final float[] base, final float[] source, final int count, final int[] influences, final float[] weights) {
    final float[] out = new float[count * STRIDE];

    for(int v = 0; v < count; v++) {
      System.arraycopy(base, v * 16, out, v * STRIDE, 16);
      // The CPU path reads position and normal from the rig's own source copy
      System.arraycopy(source, v * 16, out, v * STRIDE, 3);
      System.arraycopy(source, v * 16 + 4, out, v * STRIDE + 4, 3);

      for(int k = 0; k < 4; k++) {
        out[v * STRIDE + 16 + k] = influences[v * 4 + k];
        out[v * STRIDE + 20 + k] = weights[v * 4 + k];
      }
    }

    return out;
  }

  /** Why the card cannot skin this rig, or null if it can: dual quaternion skinning is not done by the shader, the palette holds 96 joints, and the CPU mesh must be the one the rig skins */
  @Nullable
  static String fallbackReason(final FieldPartyRigSkin skin, final float[] baseVertices) {
    if(skin.usesDualQuaternion()) {
      return "the rig skins with dual quaternions";
    }

    if(skin.joints() > QueuedModelSkinned.MAX_JOINTS) {
      return "the rig has " + skin.joints() + " joints, the shader takes " + QueuedModelSkinned.MAX_JOINTS;
    }

    if(baseVertices.length != skin.vertexCount() * 16) {
      return "the mesh does not belong to the rig";
    }

    return null;
  }

  /** Null if this body is not to be skinned by the card, or cannot be */
  @Nullable
  static HdGpuSkin create(final String label, final int charId, final FieldPartyRigSkin skin, final float[] baseVertices, final int[] indices) {
    if(!wanted(charId)) {
      return null;
    }

    final String reason = fallbackReason(skin, baseVertices);

    if(reason != null) {
      LOGGER.info("{}: graphics card skinning not used: {}", label, reason);
      return null;
    }

    final int count = skin.vertexCount();
    final int[] influences = new int[count * 4];
    final float[] weights = new float[count * 4];

    for(int v = 0; v < count; v++) {
      for(int k = 0; k < 4; k++) {
        influences[v * 4 + k] = skin.influenceOf(v, k);
        weights[v * 4 + k] = skin.weightOf(v, k);
      }
    }

    Mesh mesh = null;
    MeshObj object = null;

    try {
      final float[] data = build(baseVertices, skin.sourceCopy(), count, influences, weights);
      mesh = RENDERER.api().makeMesh("Battle " + label + " HD (card skinned)", VertexOrder.TRIANGLES, data, indices, true, false, null, BufferUsage.STATIC);
      int offset = 0;
      final int[] sizes = {4, 3, 2, 1, 1, 4, 1};

      for(int i = 0; i < sizes.length; i++) {
        mesh.attribute(i, offset, sizes[i], STRIDE);
        offset += sizes[i];
      }

      mesh.attribute(7, 16, 4, STRIDE);
      mesh.attribute(8, 20, 4, STRIDE);
      object = new MeshObj("Battle " + label + " HD (card skinned)", new Mesh[] {mesh}, false);
      LOGGER.info("{}: graphics card skinning prepared ({} vertices, {} joints)", label, count, skin.joints());
      return new HdGpuSkin(mesh, object, skin.joints());
    } catch(final Throwable t) {
      LOGGER.warn("{}: graphics card skinning could not be prepared, using CPU skinning", label, t);

      // Once the object exists it owns the mesh (and is registered): release it through the object, exactly once
      if(object != null) {
        object.delete();
      } else if(mesh != null) {
        mesh.delete();
      }

      return null;
    }
  }

  void delete() {
    this.object.delete();
  }

  /**
   * What skinned.vsh computes for one vertex, in the same order of operations, from a palette packed by {@link QueuedModelSkinned#pack}.
   * Used by tests to compare the card's maths with the CPU path. {@code pos} and {@code normal} are the rest pose; results go to {@code outPos} and {@code outNormal}.
   */
  static void shaderMath(final float[] packed, final int[] joints4, final float[] weights4, final float[] pos, final float[] normal, final float[] outPos, final float[] outNormal) {
    float sx = 0, sy = 0, sz = 0, nx = 0, ny = 0, nz = 0;

    for(int k = 0; k < 4; k++) {
      final float w = weights4[k];

      if(w == 0.0f) {
        continue;
      }

      final int b = joints4[k] * QueuedModelSkinned.VEC4_PER_JOINT * 4;
      sx += w * (packed[b] * pos[0] + packed[b + 1] * pos[1] + packed[b + 2] * pos[2] + packed[b + 3]);
      sy += w * (packed[b + 4] * pos[0] + packed[b + 5] * pos[1] + packed[b + 6] * pos[2] + packed[b + 7]);
      sz += w * (packed[b + 8] * pos[0] + packed[b + 9] * pos[1] + packed[b + 10] * pos[2] + packed[b + 11]);
      nx += w * (packed[b + 12] * normal[0] + packed[b + 13] * normal[1] + packed[b + 14] * normal[2]);
      ny += w * (packed[b + 16] * normal[0] + packed[b + 17] * normal[1] + packed[b + 18] * normal[2]);
      nz += w * (packed[b + 20] * normal[0] + packed[b + 21] * normal[1] + packed[b + 22] * normal[2]);
    }

    final float length = (float)Math.sqrt(nx * nx + ny * ny + nz * nz);
    outPos[0] = sx;
    outPos[1] = sy;
    outPos[2] = sz;
    outNormal[0] = nx / length;
    outNormal[1] = ny / length;
    outNormal[2] = nz / length;
  }
}
