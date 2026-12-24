package legend.game.submap;

import legend.game.combat.hd.HdBattleFiles;
import legend.game.npc.NpcAnalysisProfile;
import legend.game.npc.NpcRegistry;
import legend.game.posestudio.StudioCharacterGlb;
import legend.game.posestudio.StudioCharacterMapper;
import legend.game.submap.fieldparty.FieldPartyRigSkin;
import legend.game.types.Keyframe0c;
import legend.game.types.Model124;
import legend.game.types.TmdAnimationFile;
import org.joml.Matrix3f;
import org.joml.Quaternionf;
import org.joml.Vector3f;

import java.io.IOException;
import java.util.ArrayList;
import java.util.Arrays;

import static legend.game.posestudio.StudioCharacterMapper.*;

/** Decoded source geometry is shared within one scene. Each actor gets its own calibrated palette. */
final class NpcFieldBinding {
  final NpcAnalysisProfile profile;
  final StudioCharacterGlb.Model mesh;
  final StudioCharacterMapper.Mapping mapping;
  final float[] vertices;
  final int[] adjacency;
  final int[] leftSoleVertices, rightSoleVertices;

  NpcFieldBinding(final NpcRegistry.RenderPayload payload) throws IOException {
    this(payload.profile(), decode(payload));
  }

  private static StudioCharacterGlb.Model decode(final NpcRegistry.RenderPayload payload) throws IOException {
    final var result = StudioCharacterGlb.read(payload.sourceGlb(), "source.glb");
    if(!result.ok()) throw new IOException("Invalid NPC GLB: " + result.errors());
    return result.model;
  }

  NpcFieldBinding(final NpcAnalysisProfile profile, final StudioCharacterGlb.Model mesh) throws IOException {
    this.profile = profile;
    this.mesh = mesh;
    this.mesh.sourceBytes = null;
    this.mapping = StudioCharacterMapper.map(this.mesh);
    if(!this.mapping.accepted() || this.mesh.jointCount != this.profile.jointDrivers().size()
      || this.mapping.restPose.up[1] < 0.985) throw new IOException("Unsupported NPC skeleton");
    validateDrivers(profile, this.mapping);
    this.vertices = new float[this.mesh.vertexCount * 16];
    for(int i = 0; i < this.mesh.vertexCount; i++) {
      final int offset = i * 16;
      System.arraycopy(this.mesh.positions, i * 3, this.vertices, offset, 3);
      System.arraycopy(this.mesh.normals, i * 3, this.vertices, offset + 4, 3);
      System.arraycopy(this.mesh.uvs, i * 2, this.vertices, offset + 7, 2);
      this.vertices[offset + 9] = 3 << 7;
      Arrays.fill(this.vertices, offset + 11, offset + 15, 1);
      this.vertices[offset + 15] = 2;
      float sum = 0;
      for(int k = 0; k < 4; k++) sum += this.mesh.weights[i * 4 + k];
      if(!Float.isFinite(sum) || Math.abs(sum - 1) > StudioCharacterGlb.WEIGHT_SUM_ERROR) throw new IOException("Invalid NPC weights");
      for(int k = 0; k < 4; k++) this.mesh.weights[i * 4 + k] /= sum;
    }
    this.adjacency = new int[this.mesh.indices.length * 2];
    for(int i = 0; i < this.mesh.indices.length; i++) {
      this.adjacency[2 * i] = this.adjacency[2 * i + 1] = this.mesh.indices[i];
    }
    this.leftSoleVertices = this.soleVertices(LEFT_FOOT);
    this.rightSoleVertices = this.soleVertices(RIGHT_FOOT);
  }

  private int[] soleVertices(final int foot) {
    final var patch = new ArrayList<Integer>();
    final int[] lowest = {-1, -1, -1};
    final float limit = this.mesh.boundsMin[1] + .02f * (this.mesh.boundsMax[1] - this.mesh.boundsMin[1]);
    for(int i = 0; i < this.mesh.vertexCount; i++) {
      float weight = 0;
      for(int k = i * 4; k < i * 4 + 4; k++) {
        if(this.mapping.role[this.mesh.joints[k]] == foot) weight += this.mesh.weights[k];
      }
      if(weight < .5f) continue;
      final float y = this.mesh.positions[i * 3 + 1];
      if(weight >= .8f && y <= limit) patch.add(i);
      for(int k = 0; k < lowest.length; k++) {
        if(lowest[k] < 0 || y < this.mesh.positions[lowest[k] * 3 + 1]) {
          System.arraycopy(lowest, k, lowest, k + 1, lowest.length - k - 1);
          lowest[k] = i;
          break;
        }
      }
    }
    return patch.size() >= 3 ? patch.stream().mapToInt(Integer::intValue).toArray()
      : Arrays.stream(lowest).filter(i -> i >= 0).toArray();
  }

  /** Native part that moves this role: its own, or the part of the role that carries it when the original lacks it. */
  private int part(final int role) { return this.profile.driverOf(ROLES[role]); }

  static void validateDrivers(final NpcAnalysisProfile profile, final StudioCharacterMapper.Mapping mapping) throws IOException {
    for(int j = 0; j < mapping.role.length; j++) {
      final String role = ROLES[mapping.role[j]];
      if(profile.driverOf(role) != profile.jointDrivers().get(j)) throw new IOException("Wrong NPC driver for " + role);
      if(profile.missing().containsKey(role)) {
        int ancestor = mapping.parents[j];
        while(ancestor >= 0 && profile.missing().containsKey(ROLES[mapping.role[ancestor]])) {
          ancestor = mapping.parents[ancestor];
        }
        if(ancestor < 0 || !ROLES[mapping.role[ancestor]].equals(profile.effectiveRole(role))) {
          throw new IOException("Wrong NPC carrier for " + role);
        }
      }
    }
  }

  private boolean present(final int role) { return !this.profile.missing().containsKey(ROLES[role]); }

  /** Index of the role whose motion this role takes. */
  private int effective(final int role) {
    final String name = this.profile.effectiveRole(ROLES[role]);
    for(int i = 0; i < ROLES.length; i++) if(ROLES[i].equals(name)) return i;
    throw new IllegalStateException("Unknown NPC role " + name);
  }

  /** Restrict the standing adapter to vertical torsos with at least one extended support leg. */
  boolean upright(final Model124 model) {
    final var parts = model.modelParts_00;
    final var hips = parts[this.part(HIPS)].coord2_04.coord.transfer;
    final var neck = parts[this.part(NECK)].coord2_04.coord.transfer;
    final float torso = hips.distance(neck);
    if(!(torso > 0 && hips.y - neck.y > 0.7f * torso)) return false;
    return this.supports(model, LEFT_UPLEG, LEFT_LEG, LEFT_FOOT)
      || this.supports(model, RIGHT_UPLEG, RIGHT_LEG, RIGHT_FOOT);
  }

  private boolean supports(final Model124 model, final int thigh, final int shin, final int foot) {
    final var parts = model.modelParts_00;
    final var hip = parts[this.part(thigh)].coord2_04.coord.transfer;
    final var knee = parts[this.part(shin)].coord2_04.coord.transfer;
    // part(foot) is the shin itself when the original has no foot part, so the ankle is then the knee.
    final var ankle = parts[this.part(foot)].coord2_04.coord.transfer;
    return ankle.y - hip.y > 0.8f * (hip.distance(knee) + knee.distance(ankle));
  }

  private static Vector3f vector(final double[] point) {
    return new Vector3f((float)point[0], (float)point[1], (float)point[2]);
  }

  Vector3f anchor(final int role) {
    return vector(this.mesh.pivots[this.mapping.anchors[role]]);
  }

  static Matrix3f axes(final Vector3f left, final Vector3f up) throws IOException {
    final var forward = new Vector3f(left).cross(up).normalize();
    up.normalize();
    final var basis = new Matrix3f(up.cross(forward, new Vector3f()), up, forward);
    if(!basis.isFinite()) throw new IOException("Degenerate NPC body axes");
    return basis;
  }

  private Matrix3f align(final Matrix3f body, final Keyframe0c[] pose, final int role, final int end) {
    final var source = body.transform(this.anchor(end).sub(this.anchor(role)));
    final var target = new Vector3f(pose[this.part(end)].translate_06).sub(pose[this.part(role)].translate_06);
    return new Matrix3f().rotation(new Quaternionf().rotationTo(source, target)).mul(body);
  }

  record ActorBind(FieldPartyRigSkin skin, float floor, float height, Vector3f hips, Vector3f target, Matrix3f nativeBody) { }

  ActorBind bindActor(final Model124 model, final TmdAnimationFile clip) throws Exception {
    if(!this.profile.modelSha().equals(model.nativeModelSha256) || model.modelParts_00.length != this.profile.partCount()
      || !this.profile.layoutSha().equals(HdBattleFiles.fingerprint(model))
      || clip.modelPartCount_0c != this.profile.partCount()) throw new IOException("NPC reference mismatch");
    // The primary reference clip, or one of the extra verified clips the profile lists for this same body.
    final int key = this.profile.referenceKeyFor(clip.sourceHash());
    if(key < 0 || key >= clip.partTransforms_10.length) throw new IOException("NPC reference mismatch");
    return this.bindReference(model, clip.partTransforms_10[key]);
  }

  /** Left minus right from the first pair of limb sections that the original has as separate parts. */
  private Vector3f lateral(final Keyframe0c[] pose) {
    for(final int[] pair : new int[][]{{LEFT_ARM, RIGHT_ARM}, {LEFT_FOREARM, RIGHT_FOREARM}, {LEFT_UPLEG, RIGHT_UPLEG}}) {
      if(this.part(pair[0]) != this.part(pair[1])) {
        return new Vector3f(pose[this.part(pair[0])].translate_06).sub(pose[this.part(pair[1])].translate_06);
      }
    }
    return new Vector3f();
  }

  /** Native frame of the standing body and the per-joint rotation bases that carry the original's part rotations. */
  record ReferenceFrames(Matrix3f nativeBody, Matrix3f[] bases) { }

  ActorBind bindReference(final Model124 model, final Keyframe0c[] pose) throws IOException {
    final var frames = this.referenceFrames(pose);
    final var nativeBody = frames.nativeBody();
    final var bases = frames.bases();
    final var hips = pose[this.part(HIPS)].translate_06;
    float top = Float.POSITIVE_INFINITY;
    float floor = Float.NEGATIVE_INFINITY;
    final var point = new Vector3f();
    for(final int part : this.profile.drivers().values()) {
      for(final var vertex : model.modelParts_00[part].tmd_08.vert_top_00) {
        pose[part].quat.transform(vertex, point).add(pose[part].translate_06);
        top = Math.min(top, point.y);
        if(part == this.profile.footPart(true) || part == this.profile.footPart(false)) floor = Math.max(floor, point.y);
      }
    }
    final float scale = (floor - top) / (this.mesh.boundsMax[1] - this.mesh.boundsMin[1]);
    final var target = new Vector3f(hips);
    target.y = floor - scale * (this.anchor(HIPS).y - this.mesh.boundsMin[1]);
    return new ActorBind(new FieldPartyRigSkin(this.vertices, this.mesh, this.mapping, this.profile, bases, scale, hips, target),
      floor, floor - top, hips, target, nativeBody);
  }

  ReferenceFrames referenceFrames(final Keyframe0c[] pose) throws IOException {
    final var hips = pose[this.part(HIPS)].translate_06;
    final var up = new Vector3f(pose[this.part(NECK)].translate_06).sub(hips);
    final var left = this.lateral(pose);
    if(up.y >= 0 || pose[this.part(LEFT_FOOT)].translate_06.y <= hips.y
      || pose[this.part(RIGHT_FOOT)].translate_06.y <= hips.y) throw new IOException("NPC needs an upright reference");
    if(!left.isFinite() || left.lengthSquared() <= 1e-12f) throw new IOException("NPC needs a left-right reference");
    final var rest = this.mapping.restPose;
    // The original's body stands on the vertical (native y is down). The hip-to-neck pivot line is not a spine:
    // the low-poly part origins of some villagers lean it several degrees, and following it tilted the HD body.
    // Shoulder or hip pivots at different heights would roll the body sideways, so only the horizontal part of
    // left-right is used.
    final var level = new Vector3f(left.x, 0, left.z);
    if(level.lengthSquared() <= 1e-12f) throw new IOException("NPC needs a left-right reference");
    final var nativeBody = axes(level, new Vector3f(0, -1, 0));
    final var body = new Matrix3f(nativeBody).mul(axes(vector(rest.lateral), vector(rest.up)).transpose());
    final var alignment = new Matrix3f[ROLES.length];
    Arrays.fill(alignment, body);
    // Only the arms are aimed at the original's pose. Legs keep the body's upright frame: knee and ankle pivots of
    // the low-poly parts sit forward of the hip and would bend a standing HD villager's knees. The original's own
    // leg motion still arrives through the per-frame part rotations.
    for(final int[] chain : new int[][]{{LEFT_ARM, LEFT_FOREARM, LEFT_HAND}, {RIGHT_ARM, RIGHT_FOREARM, RIGHT_HAND}}) {
      // A limb section is aimed at the next section's native origin. Where the next section is missing, or this
      // one is, the nearest aimed section above it (or the whole body) stands in.
      final boolean top = this.present(chain[0]) && this.present(chain[1]);
      if(top) alignment[chain[0]] = this.align(body, pose, chain[0], chain[1]);
      if(this.present(chain[1])) {
        alignment[chain[1]] = this.present(chain[2]) ? this.align(body, pose, chain[1], chain[2])
          : top ? alignment[chain[0]] : body;
      }
      if(chain[2] == LEFT_HAND || chain[2] == RIGHT_HAND) alignment[chain[2]] = alignment[chain[1]];
    }
    final var bases = new Matrix3f[this.mesh.jointCount];
    for(int j = 0; j < bases.length; j++) {
      final int part = this.profile.jointDrivers().get(j);
      bases[j] = new Matrix3f().rotation(pose[part].quat).transpose().mul(alignment[this.effective(this.mapping.role[j])]);
    }
    return new ReferenceFrames(nativeBody, bases);
  }
}
