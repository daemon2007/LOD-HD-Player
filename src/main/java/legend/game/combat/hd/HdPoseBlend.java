package legend.game.combat.hd;

import legend.core.renderer.FrameInterpolator;
import legend.core.renderer.FrameInterpolator.Pose;
import org.joml.Math;
import org.joml.Matrix3f;
import org.joml.Matrix4f;
import org.joml.Vector3f;

import javax.annotation.Nullable;

/**
 * Smooth battles trial: draws an HD body, which is one mesh that is re-skinned once per tick, at the in-between frames of a tick.
 * <p>
 * The tick records its final joint palette, its root transform and (if it carries one) its weapon. Each in-between frame then blends the
 * <em>joints</em> (rotation by slerp, position by lerp, so limbs keep their length instead of cutting corners like blended vertices do),
 * re-skins the same mesh from the blended palette, and places the weapon as the blended hand times the blended hand-to-weapon offset, so that
 * hand and weapon agree on every drawn frame. The last frame of a tick is the exact vertices and matrices the tick produced.
 * <p>
 * If anything about the body is unusual (first tick, a jump, a joint that turned too far, a different holder hand, a failed skin) the body is
 * snapped as a whole: pose, root and weapon show the tick's own state for every frame of the tick, exactly like at 20 FPS.
 */
final class HdPoseBlend implements FrameInterpolator.PoseBlender {
  /** A joint that turns more than this in one tick cannot be blended believably (the short way round may be the wrong way) */
  static final float JOINT_ANGLE_MAX = Math.toRadians(120.0f);
  private static final int PALETTE_STRIDE = 21;

  /** What is being blended: the skin of a rig that has a palette per joint */
  interface Rig {
    int joints();

    /** Joint pivot in the rig's source space; needed because the palette stores where the source origin goes, not where the joint is */
    Vector3f pivot(int joint);

    /** Parent joint, or -1 for the root. A child's position is blended in its parent's frame, so a swinging chain keeps its bone lengths instead of cutting corners. */
    int parent(int joint);

    /** Joints in an order where parents come before their children */
    int[] order();

    /** Skins the mesh from a palette without changing the rig's own pose */
    void skin(float[] palette, float[] vertices);
  }

  /** Where the result goes. The renderer-side implementation edits the queued models; tests record the calls. */
  interface Output {
    /** The mesh vertices were rewritten (or restored) */
    void upload();

    /** True if the graphics card skins this body from a palette: no vertices are skinned, copied or uploaded, and {@link #palette} is called for every drawn frame instead */
    default boolean skinsOnCard() {
      return false;
    }

    /** Graphics card skinning: the joint palette (21 floats per joint) of the frame that is about to be drawn */
    default void palette(final float[] palette) {
    }

    /** World transform of the body, also used as its light transform */
    void body(Matrix4f world);

    /** World transform of the weapon, only called for bodies that carry one */
    void weapon(Matrix4f world);

    /** Called last for every drawn frame with that frame's root transform and joint palette (21 floats per joint): for things that hang off the pose, like a bowstring */
    default void frame(final Matrix4f root, final float[] palette) {
    }
  }

  private static final class Frame {
    long tick = Long.MIN_VALUE;
    final float[] palette;
    final float[] vertices;
    final Pose[] linear;
    final Vector3f[] position;
    /** Where each joint sits in its parent's frame (the world position for the root) */
    final Vector3f[] offset;
    final boolean[] offsetValid;
    final Pose root = new Pose();
    final Matrix4f rootMatrix = new Matrix4f();
    boolean hasWeapon;
    /** A weapon was drawn but no hand holds it, so its placement is not relative to the body's joints */
    boolean weaponUnheld;
    int holder = -1;
    final Matrix4f weaponWorld = new Matrix4f();
    final Pose rel = new Pose();
    /** Distance the root travelled during the tick */
    float motion;
    boolean valid;

    Frame(final int joints, final int vertexFloats) {
      this.palette = new float[joints * PALETTE_STRIDE];
      this.vertices = new float[vertexFloats];
      this.linear = new Pose[joints];
      this.position = new Vector3f[joints];
      this.offset = new Vector3f[joints];
      this.offsetValid = new boolean[joints];
      for(int j = 0; j < joints; j++) {
        this.linear[j] = new Pose();
        this.position[j] = new Vector3f();
        this.offset[j] = new Vector3f();
      }
    }
  }

  private final Rig rig;
  private final Output output;
  private final boolean onCard;
  private final float[] meshVertices;
  private final Pose[] blendedLinear;
  private final Matrix3f[] blendedLin;
  private final Vector3f[] blendedPosition;
  private final int[] order;
  /** Name shown in telemetry (the body's label), if set */
  String label;
  private Frame previous;
  private Frame current;
  /** True while the mesh holds a blended pose instead of the tick's own */
  private boolean meshBlended;
  /** The tick skinned the mesh but did not upload it, because this tick's first drawn frame uploads (blended or exact) anyway */
  private boolean uploadPending;
  private boolean blendable;
  private String snapReason = "first tick";

  private final float[] palette;
  private final Matrix4f tempRoot = new Matrix4f();
  private final Matrix4f tempJoint = new Matrix4f();
  private final Matrix4f tempRel = new Matrix4f();
  private final Matrix4f tempWeapon = new Matrix4f();
  private final Matrix3f tempLinear = new Matrix3f();
  private final Matrix3f tempNormal = new Matrix3f();
  private final Matrix4f tempMatrix = new Matrix4f();

  /** Counters for reports and tests */
  long blendedTicks;
  long snappedTicks;
  long blendedFrames;
  long exactFrames;
  /** Largest difference between the hand-to-weapon distance of a blended frame and the distance expected from the two ticks */
  float maxGripError;
  /** Hand-to-weapon distance (world units) of the latest frame that was drawn, and whether it was blended */
  float lastGripDistance = Float.NaN;
  boolean lastFrameBlended;

  HdPoseBlend(final Rig rig, final float[] meshVertices, final Output output) {
    this.rig = rig;
    this.output = output;
    this.meshVertices = meshVertices;
    this.onCard = output.skinsOnCard();
    this.previous = new Frame(rig.joints(), this.onCard ? 0 : meshVertices.length);
    this.current = new Frame(rig.joints(), this.onCard ? 0 : meshVertices.length);
    this.blendedLinear = new Pose[rig.joints()];
    this.blendedLin = new Matrix3f[rig.joints()];
    this.blendedPosition = new Vector3f[rig.joints()];
    for(int j = 0; j < this.blendedLinear.length; j++) {
      this.blendedLinear[j] = new Pose();
      this.blendedLin[j] = new Matrix3f();
      this.blendedPosition[j] = new Vector3f();
    }

    this.order = rig.order().clone();
    this.palette = new float[rig.joints() * PALETTE_STRIDE];
  }

  @Override
  public String toString() {
    return this.label != null ? this.label : "body@" + System.identityHashCode(this);
  }

  /** Why the current tick is not being blended, or null if it is */
  @Nullable
  String snapReason() {
    return this.blendable ? null : this.snapReason;
  }

  /** The body skipped its own upload for this tick; whichever frame is drawn first uploads instead */
  void deferUpload() {
    this.uploadPending = true;
  }

  /** Uploads the tick's mesh if no drawn frame did it yet (interpolation was dropped in between, or the body could not be blended) */
  public void flushUpload() {
    if(this.uploadPending) {
      this.uploadPending = false;
      this.output.upload();
    }
  }

  boolean isBlending() {
    return this.blendable;
  }

  /** Forgets the previous tick (the body was drawn some other way, or interpolation was off) */
  void forget() {
    this.previous.valid = false;
    this.current.valid = false;
  }

  /**
   * Called by the body after the tick has skinned and queued it. {@code palette} is the rig's final palette, {@code vertices} the mesh vertices it
   * produced, {@code root} the body's world transform, {@code weaponWorld} the world transform the tick queued the weapon with (null if none).
   */
  void record(final long tick, final float[] palette, final Matrix4f root, @Nullable final Matrix4f weaponWorld, final int holderJoint) {
    final Frame swap = this.previous;
    this.previous = this.current;
    this.current = swap;

    final Frame frame = this.current;
    frame.tick = tick;
    System.arraycopy(palette, 0, frame.palette, 0, frame.palette.length);
    if(!this.onCard) {
      System.arraycopy(this.meshVertices, 0, frame.vertices, 0, frame.vertices.length);
    }
    frame.rootMatrix.set(root);
    frame.root.set(root);
    frame.hasWeapon = weaponWorld != null && holderJoint >= 0 && holderJoint < this.rig.joints();
    frame.weaponUnheld = weaponWorld != null && !frame.hasWeapon;
    frame.holder = frame.hasWeapon ? holderJoint : -1;

    for(int j = 0; j < this.rig.joints(); j++) {
      final int a = j * PALETTE_STRIDE;
      for(int r = 0; r < 3; r++) {
        for(int c = 0; c < 3; c++) {
          this.tempLinear.set(c, r, palette[a + r * 4 + c]);
        }
      }

      frame.linear[j].set(this.tempMatrix.identity().set(this.tempLinear));
      // The joint's own position: where the source-space pivot ends up
      final Vector3f pivot = this.rig.pivot(j);
      this.tempLinear.transform(pivot, frame.position[j]).add(palette[a + 3], palette[a + 7], palette[a + 11]);
    }

    for(int j = 0; j < this.rig.joints(); j++) {
      final int parent = this.rig.parent(j);
      frame.offsetValid[j] = false;
      frame.offset[j].set(frame.position[j]);

      if(parent >= 0 && parent < this.rig.joints()) {
        this.linear3(palette, parent, this.tempLinear);
        if(this.tempLinear.isFinite() && java.lang.Math.abs(this.tempLinear.determinant()) > 1.0e-9f) {
          this.tempLinear.invert().transform(frame.position[j].sub(frame.position[parent], frame.offset[j]));
          frame.offsetValid[j] = true;
        }
      }
    }

    if(frame.hasWeapon) {
      frame.weaponWorld.set(weaponWorld);
      this.jointMatrix(frame.palette, frame.holder, this.tempJoint);
      // weapon in the body's own space, then relative to the holding hand
      this.tempRoot.set(root).invert();
      this.tempWeapon.set(this.tempRoot).mul(weaponWorld);
      this.tempRel.set(this.tempJoint).invert().mul(this.tempWeapon);
      frame.rel.set(this.tempRel);
    }

    frame.motion = this.previous.valid ? frame.root.translation.distance(this.previous.root.translation) : 0.0f;
    frame.valid = true;
    this.decide();
  }

  private void decide() {
    final Frame from = this.previous;
    final Frame to = this.current;
    this.blendable = false;

    if(!from.valid) {
      this.snapReason = "no previous tick";
    } else if(to.tick != from.tick + 1) {
      this.snapReason = "not the tick after the previous one";
    } else if(to.weaponUnheld || from.weaponUnheld) {
      this.snapReason = "weapon not held by a hand";
    } else if(from.hasWeapon != to.hasWeapon || from.holder != to.holder) {
      this.snapReason = "weapon or holding hand changed";
    } else if(FrameInterpolator.jumped(to.motion, from.motion, 300.0f, 3000.0f)) {
      this.snapReason = "body jumped";
    } else if(this.jointsJumped(from, to)) {
      this.snapReason = "pose jumped";
    } else {
      this.blendable = true;
      this.snapReason = null;
    }

    if(this.blendable) {
      this.blendedTicks++;
    } else {
      this.snappedTicks++;
      legend.core.renderer.SmoothBattleTelemetry.snap("body", this.snapReason);
    }

    this.lastFrameBlended = false;
    this.meshBlended = false;
  }

  /** The part of the body that moved the least tells how far the body went, limbs can be a lot faster. A joint that turned too far cannot be blended. */
  private boolean jointsJumped(final Frame from, final Frame to) {
    float least = Float.MAX_VALUE;

    for(int j = 0; j < this.rig.joints(); j++) {
      final Pose a = from.linear[j];
      final Pose b = to.linear[j];

      if(a.rigid && b.rigid) {
        final float angle = 2.0f * Math.safeAcos(Math.min(1.0f, Math.abs(a.rotation.dot(b.rotation))));
        if(angle > JOINT_ANGLE_MAX) {
          return true;
        }
      }

      least = Math.min(least, from.position[j].distance(to.position[j]));
    }

    // In the body's own space nothing should be able to move far, unlike in the world
    return least > 1000.0f;
  }

  @Override
  public void blend(final float ratio) {
    final long profileBlend = legend.core.renderer.BattleProfile.start();
    try {
      this.blendInner(ratio);
    } finally {
      legend.core.renderer.BattleProfile.add(legend.core.renderer.BattleProfile.BLEND, profileBlend);
    }
  }

  private void blendInner(final float ratio) {
    final Frame from = this.previous;
    final Frame to = this.current;

    if(!to.valid) {
      return;
    }

    if(ratio >= 1.0f || !this.blendable) {
      this.exact(to);
      return;
    }

    try {
      this.blendFrames(from, to, ratio);
    } catch(final RuntimeException e) {
      // A body that cannot be skinned from the blend shows the tick's own pose for the rest of the tick
      this.blendable = false;
      this.snapReason = "blend failed: " + e.getMessage();
      this.snappedTicks++;
      this.blendedTicks--;
      this.exact(to);
    }
  }

  private void exact(final Frame to) {
    if(this.onCard) {
      // Nothing to restore: the card skins from the tick's own palette
      this.output.palette(to.palette);
    } else if(this.meshBlended) {
      System.arraycopy(to.vertices, 0, this.meshVertices, 0, to.vertices.length);
      final long profileUp = legend.core.renderer.BattleProfile.start();
      this.output.upload();
      legend.core.renderer.BattleProfile.add(legend.core.renderer.BattleProfile.BLEND_UPLOAD, profileUp);
      this.meshBlended = false;
      this.uploadPending = false;
    } else {
      this.flushUpload();
    }

    this.output.body(to.rootMatrix);

    if(to.hasWeapon) {
      this.output.weapon(to.weaponWorld);
    }

    this.output.frame(to.rootMatrix, to.palette);
    this.exactFrames++;
    this.lastFrameBlended = false;
    this.lastGripDistance = to.hasWeapon ? this.grip(to.palette, to.holder, to.rootMatrix, to.weaponWorld) : Float.NaN;
    legend.core.renderer.SmoothBattleTelemetry.grip(this, this.lastGripDistance, false);
  }

  private void blendFrames(final Frame from, final Frame to, final float ratio) {
    final int joints = this.rig.joints();

    // Every joint's own turn first (slerp where it is a rotation); a joint that cannot be blended keeps the tick's own matrix
    for(int j = 0; j < joints; j++) {
      FrameInterpolator.blendPose(from.linear[j], to.linear[j], ratio, this.tempMatrix);
      this.tempMatrix.get3x3(this.blendedLin[j]);

      if(!this.blendedLin[j].isFinite() || this.blendedLin[j].determinant() < 1.0e-9f) {
        this.linear3(to.palette, j, this.blendedLin[j]);
      }
    }

    // Then where each joint sits: in the parent's blended frame, so that a swinging chain stays as long as it is
    for(final int j : this.order) {
      final int parent = this.rig.parent(j);
      final Vector3f position = this.blendedPosition[j];

      if(parent >= 0 && from.offsetValid[j] && to.offsetValid[j]) {
        from.offset[j].lerp(to.offset[j], ratio, position);
        this.blendedLin[parent].transform(position).add(this.blendedPosition[parent]);
      } else {
        from.position[j].lerp(to.position[j], ratio, position);
      }
    }

    for(int j = 0; j < joints; j++) {
      final int a = j * PALETTE_STRIDE;
      final Matrix3f lin = this.blendedLin[j];
      final Vector3f origin = lin.transform(this.rig.pivot(j), new Vector3f()).negate().add(this.blendedPosition[j]);
      this.tempNormal.set(lin).invert().transpose();

      for(int r = 0; r < 3; r++) {
        for(int c = 0; c < 3; c++) {
          this.palette[a + r * 4 + c] = lin.get(c, r);
          this.palette[a + 12 + r * 3 + c] = this.tempNormal.get(c, r);
        }

        this.palette[a + r * 4 + 3] = origin.get(r);
      }
    }

    if(this.onCard) {
      this.output.palette(this.palette);
    } else {
      final long profileSkin = legend.core.renderer.BattleProfile.start();
      this.rig.skin(this.palette, this.meshVertices);
      legend.core.renderer.BattleProfile.add(legend.core.renderer.BattleProfile.BLEND_SKIN, profileSkin);
      final long profileUp = legend.core.renderer.BattleProfile.start();
      this.output.upload();
      legend.core.renderer.BattleProfile.add(legend.core.renderer.BattleProfile.BLEND_UPLOAD, profileUp);
      this.uploadPending = false;
      this.meshBlended = true;
    }

    FrameInterpolator.blendPose(from.root, to.root, ratio, this.tempRoot);
    this.output.body(this.tempRoot);

    if(to.hasWeapon) {
      FrameInterpolator.blendPose(from.rel, to.rel, ratio, this.tempRel);
      this.jointMatrix(this.palette, to.holder, this.tempJoint);
      this.tempWeapon.set(this.tempRoot).mul(this.tempJoint).mul(this.tempRel);
      this.output.weapon(this.tempWeapon);

      final float distance = this.grip(this.palette, to.holder, this.tempRoot, this.tempWeapon);
      final float expected = Math.lerp(this.grip(from.palette, from.holder, from.rootMatrix, from.weaponWorld), this.grip(to.palette, to.holder, to.rootMatrix, to.weaponWorld), ratio);
      this.maxGripError = Math.max(this.maxGripError, java.lang.Math.abs(distance - expected));
      this.lastGripDistance = distance;
    } else {
      this.lastGripDistance = Float.NaN;
    }

    this.output.frame(this.tempRoot, this.palette);
    this.blendedFrames++;
    this.lastFrameBlended = true;
    legend.core.renderer.SmoothBattleTelemetry.grip(this, this.lastGripDistance, true);
  }

  private void linear3(final float[] palette, final int joint, final Matrix3f out) {
    final int a = joint * PALETTE_STRIDE;
    out.set(palette[a], palette[a + 4], palette[a + 8], palette[a + 1], palette[a + 5], palette[a + 9], palette[a + 2], palette[a + 6], palette[a + 10]);
  }

  /** The joint's 4x4 affine (maps source space into the body's space) from a palette */
  private void jointMatrix(final float[] palette, final int joint, final Matrix4f out) {
    final int a = joint * PALETTE_STRIDE;
    out.set(
      palette[a], palette[a + 4], palette[a + 8], 0.0f,
      palette[a + 1], palette[a + 5], palette[a + 9], 0.0f,
      palette[a + 2], palette[a + 6], palette[a + 10], 0.0f,
      palette[a + 3], palette[a + 7], palette[a + 11], 1.0f
    );
  }

  /** World distance between the holding hand's joint and the weapon's origin */
  private float grip(final float[] palette, final int joint, final Matrix4f root, final Matrix4f weaponWorld) {
    final int a = joint * PALETTE_STRIDE;
    this.tempLinear.set(palette[a], palette[a + 4], palette[a + 8], palette[a + 1], palette[a + 5], palette[a + 9], palette[a + 2], palette[a + 6], palette[a + 10]);
    final Vector3f hand = this.tempLinear.transform(this.rig.pivot(joint), new Vector3f()).add(palette[a + 3], palette[a + 7], palette[a + 11]);
    root.transformPosition(hand);
    return hand.distance(weaponWorld.m30(), weaponWorld.m31(), weaponWorld.m32());
  }
}
