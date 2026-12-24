package legend.game.combat.hd;

import com.google.gson.JsonParser;
import legend.core.gpu.Rect4i;
import legend.core.gte.MV;
import legend.core.renderer.*;
import legend.game.combat.trellis.HdRenderContext;
import legend.game.combat.trellis.TrellisMeshData;
import legend.game.submap.fieldparty.FieldPartyRigSkin;
import legend.game.submap.fieldparty.BattleTimingTrace;
import legend.game.types.Model124;
import org.joml.AxisAngle4f;
import org.joml.Matrix3f;
import org.joml.Matrix4f;
import org.joml.Vector4f;
import org.joml.Vector3f;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Set;

import static legend.core.GameEngine.RENDERER;
import static legend.game.Graphics.GsGetLw;

/**
 * Battle Shana built from the ACCEPTED field model (Shana - v2.glb, source-rig bind v3) and, optionally, the accepted Tripo bow (Claude, 2026-11-23).
 * Body: FieldPartyRigSkin (65-joint source skeleton, source weights and proportions) driven by the native 20-part battle Shana (tools/fieldintake/prepare_shana_battle_bind.py).
 * Bow: rigid two-part prop from native limb parts 2 and 4 (prepare_shana_battle_bow.py). Native animation, timing and effects are untouched.
 */
final class RigBowBattleHdModel implements HdBattleBody {
  /** Accepted field sources (rig-v3): Shana v2 (battle 20 parts) and Miranda (battle 19 parts); the battle payloads reuse their mesh, weights and texture byte for byte. */
  static final String SHANA_SHA = "b5e794025dfd6fe98ef5e04849d4c66d516499b7fb6701b1c7d62cb1a498b5a3";
  static final String MIRANDA_SHA = "048b2883e9181a0b5419ef5d76b8374a41747e40f8f6c7a6ecb6e1633b7da225";
  private final String sourceSha;
  private final String label;
  private final int nativeParts;
  private final int charId;
  private final legend.game.devbridge.LiveTarget live;
  /** Native bow parts: limb A, grip, limb B. */
  static final long BOW_MASK = (1L << 2) | (1L << 3) | (1L << 4);
  private final Mesh mesh;
  private final MeshObj object;
  /** Graphics card skinning of this body (null: CPU skinning as before) and the way it was decided on the first draw (see RigBattleHdModel) */
  private final HdGpuSkin gpu;
  private Boolean cardMode;
  /** Smooth battles trial: blends the body, the bow and the string between ticks. Created on the first tick that is drawn more than once. */
  private HdPoseBlend poseBlend;
  private float[] palette;
  private legend.core.renderer.QueuedModelStandard bodyQueued;
  private final MV blendRoot = new MV();
  private final Matrix4f blendedBodyWorld = new Matrix4f();
  /** The bow was drawn by this tick and is blended with it */
  private boolean bowRecorded;
  /** Largest distance between the drawing-hand point computed from the palette and the one the tick used (a check of the blend's string target; test aid) */
  static volatile float drawPointDeviation;
  private final Texture texture;
  private final FieldPartyRigSkin skin;
  private final String fingerprint;
  private final HdBattleProp bow;
  private final int[] drawJoints;
  private final Vector3f[] drawPivots;
  private final MV root = new MV();
  private final Matrix4f world = new Matrix4f();
  // Bow hand (the character's left): wrist neutral, knuckle line along the bow handle, fingers curled round it, bow carried at the palm.
  private static final float[] CURL = {70f, 90f, 60f};
  private final int[] holdJoints;
  private final Vector3f[] holdPivots;
  private final boolean alignWrist;
  /** The bow hand stays open instead of curling: the user's choice, else a finger joint is missing. */
  private final boolean openHand;
  private Vector3f palmPoint;
  private boolean holding, gripCurled;
  private final String importedPackageId;
  private boolean reportedImportedDraw;

  RigBowBattleHdModel(final Path body, final Path bowDir, final String label, final String sourceSha, final int nativeParts, final int charId) throws Exception {
    this(body, bowDir, label, sourceSha, nativeParts, charId, "", java.util.List.of(), null);
  }

  RigBowBattleHdModel(final Path body, final Path bowDir, final String label, final String sourceSha, final int nativeParts, final int charId,
    final String importedPackageId, final java.util.List<legend.game.release.UserAnimationCorrections.Candidate> packaged, final Boolean openHandChoice) throws Exception {
    this.importedPackageId = importedPackageId;
    final boolean imported = !importedPackageId.isEmpty();
    this.sourceSha = sourceSha;
    this.label = label;
    this.nativeParts = nativeParts;
    this.charId = charId;
    final var manifest = JsonParser.parseString(Files.readString(body.resolve("manifest.json"))).getAsJsonObject();
    HdBattleFiles.verify(body, manifest, Set.of("mesh.trls", "basecolor.png", "native-weights.bin", "bind.json"));
    if(!sourceSha.equals(manifest.get("source_sha256").getAsString())) {
      throw new IOException("Battle HD body is not the accepted field " + label);
    }
    final var bind = JsonParser.parseString(Files.readString(body.resolve("bind.json"))).getAsJsonObject();
    if(bind.get("native_parts").getAsInt() != nativeParts || !bind.get("native_sha256").getAsString().equals(manifest.get("native_sha256").getAsString())) {
      throw new IOException("Battle HD bind is not for the " + nativeParts + "-part battle " + label);
    }
    this.fingerprint = bind.get("native_fingerprint").getAsString();
    final byte[] mesh = Files.readAllBytes(body.resolve("mesh.trls"));
    final var data = TrellisMeshData.decode(mesh);
    if(data.vertices().length / 16 != manifest.get("vertices").getAsInt() || data.indices().length / 3 != manifest.get("triangles").getAsInt()) {
      throw new IOException("Battle HD density mismatch");
    }
    this.skin = new FieldPartyRigSkin(data.vertices(), body, sourceSha, BattleCalibrationFingerprint.sha256(mesh));
    // Optional Pose Studio joint-rotation corrections (default off), body-only (weapon=null, rootAllowed=false) so bow deformation and bowstring remain untouched.
    legend.game.submap.fieldparty.BattleAnimationCorrection.Replay installed = legend.game.submap.fieldparty.BattleAnimationCorrection.installReplay(this.skin, label, sourceSha, manifest.get("native_sha256").getAsString(), null, false, packaged);
    if(legend.game.devbridge.DevBridge.ON) {
      installed = (installed == null ? legend.game.submap.fieldparty.BattleAnimationCorrection.Replay.empty() : installed).enableLive(this.skin);
      this.live = new legend.game.devbridge.LiveTarget(label, charId, 3, this.fingerprint, nativeParts, sourceSha, manifest.get("native_sha256").getAsString(), bowDir != null, false,
        legend.game.submap.fieldparty.BattleAnimationCorrection.RigSchema.forV3(this.skin), null, installed,
        new legend.game.submap.fieldparty.LivePoseCapture(this.skin, bind)::capture, importedPackageId);
    } else {
      this.live = null;
    }
    final BowJoints joints;
    try {
      joints = BowJoints.resolve(name -> this.skin.jointIndex(name) >= 0);
    } catch(final IllegalArgumentException e) {
      throw new IOException("Battle " + label + " rig " + e.getMessage());
    }
    if(!joints.substitutions().isEmpty()) {
      org.apache.logging.log4j.LogManager.getLogger(RigBowBattleHdModel.class).info("Battle {} bow joints: {}", label, String.join("; ", joints.substitutions()));
    }
    this.alignWrist = joints.alignsWrist();
    this.openHand = openHandChoice != null ? openHandChoice : joints.openByDefault();
    final var jointNames = bind.getAsJsonArray("joint_names");
    this.drawJoints = new int[joints.draw().size()];
    this.drawPivots = new Vector3f[joints.draw().size()];
    this.resolvePivots(bind, jointNames, joints.draw(), this.drawJoints, this.drawPivots);
    this.holdJoints = new int[joints.hold().size()];
    this.holdPivots = new Vector3f[joints.hold().size()];
    this.resolvePivots(bind, jointNames, joints.hold(), this.holdJoints, this.holdPivots);
    if(bowDir != null && (imported || RigBattleHdModel.isStudioCalibrated(bind))) {
      this.palmPoint = HandFit.palmCrease(this.skin, "Left");
    } else if(bowDir != null) {
      final var attach = JsonParser.parseString(Files.readString(bowDir.resolve("attach.json"))).getAsJsonObject();
      if(attach.has("hand_joint_point") && "LeftHand".equals(attach.get("hand_joint").getAsString())) {
        final var pt = attach.getAsJsonArray("hand_joint_point");
        this.palmPoint = new Vector3f(pt.get(0).getAsFloat(), pt.get(1).getAsFloat(), pt.get(2).getAsFloat());
      }
    }
    this.skin.setReach((rig, model) -> this.reach(model));
    // Everything allocated from here on is undone if a later step throws (the card mesh included)
    final ConstructionScope scope = new ConstructionScope();
    try {
      this.gpu = scope.add(HdGpuSkin.create(label, charId, this.skin, legend.game.combat.trellis.HdLighting.vertices(data), data.indices()), HdGpuSkin::delete);
      final HdBattleProp madeBow = bowDir != null
        ? scope.add(HdBattleProp.preferred(bowDir, manifest.get("native_sha256").getAsString(), -1, bind.get("scale").getAsFloat()), HdBattleProp::delete)
        : null;
      final Texture loaded = scope.add(Texture.filteredPng("Battle " + label + " base color", body.resolve("basecolor.png")), Texture::delete);
      final Mesh made = scope.add(RENDERER.api().makeMesh("Battle " + label + " HD", VertexOrder.TRIANGLES, legend.game.combat.trellis.HdLighting.vertices(data), data.indices(), true, false, null, BufferUsage.DYNAMIC), Mesh::delete);
      int offset = 0;
      final int[] sizes = {4, 3, 2, 1, 1, 4, 1};
      for(int i = 0; i < sizes.length; i++) {
        made.attribute(i, offset, sizes[i], 16);
        offset += sizes[i];
      }
      this.object = new MeshObj("Battle " + label + " HD", new Mesh[] {made}, false);
      this.mesh = made;
      this.texture = loaded;
      this.bow = madeBow;
      scope.commit();
    } catch(final Throwable t) {
      scope.rollback();
      throw t;
    }
  }

  private void resolvePivots(final com.google.gson.JsonObject bind, final com.google.gson.JsonArray jointNames, final java.util.List<String> names, final int[] joints,
    final Vector3f[] pivots) throws IOException {
    for(int i = 0; i < joints.length; i++) {
      joints[i] = this.skin.jointIndex(names.get(i));
      final var pv = bind.getAsJsonArray("source_pivots").get(joints[i]).getAsJsonArray();
      pivots[i] = new Vector3f(pv.get(0).getAsFloat(), pv.get(1).getAsFloat(), pv.get(2).getAsFloat());
      if(!jointNames.get(joints[i]).getAsString().equals(names.get(i))) {
        throw new IOException("Battle " + this.label + " rig joint order mismatch");
      }
    }
  }

  @Override
  public boolean matches(final Model124 model) throws Exception {
    return model.modelParts_00.length == this.nativeParts && HdBattleFiles.fingerprint(model).equals(this.fingerprint);
  }

  @Override
  public long propMask() {
    return BOW_MASK;
  }

  @Override
  public boolean hasProp() {
    return this.bow != null;
  }

  @Override
  public void queue(final Model124 model, final boolean useScissor, final Rect4i scissor, final boolean propVisible) {
    if(legend.game.devbridge.DevBridge.ON && this.live != null) {
      this.live.beginDraw(model);
    }
    GsGetLw(model.coord2_14, this.root);
    this.holding = this.bow != null && propVisible && this.palmPoint != null;
    if(this.holding != this.gripCurled) {
      if(this.holding && !this.openHand) {
        this.skin.setAvailableGrip("LeftHand", BowJoints.CURL_FINGERS, CURL);
      } else {
        this.skin.clearGrip();
      }
      this.gripCurled = this.holding;
    }
    if(BattleTimingTrace.ON) {
      BattleTimingTrace.record(-2, model);   // bow body (Shana/Miranda): identified by the run
    }
    if(legend.game.devbridge.DevBridge.ON) {
      legend.game.devbridge.BattleDrawPublisher.publish(this.charId, this.label, 3, this.fingerprint, this.nativeParts, model, this.bow != null, false, this.live);
    }
    final boolean useCard = this.cardSkinning();
    if(useCard) {
      this.skin.solve(model);
    } else {
      this.skin.apply(model, this.mesh.vertices());
    }
    if(legend.game.devbridge.DevBridge.ON && this.live != null) {
      this.live.afterApply();
    }
    // On an interpolated tick the first drawn frame uploads the mesh itself (blended, or exact if it cannot blend)
    final boolean deferUpload = !useCard && this.poseBlend != null && RENDERER.isInterpolating() && this.blendsPose();
    if(!useCard && !deferUpload) {
      this.mesh.update();
    }
    this.world.set(this.root).setTranslation(this.root.transfer);
    final legend.core.renderer.QueuedModelStandard queued;
    if(useCard) {
      if(this.palette == null) {
        this.palette = new float[this.skin.joints() * 21];
      }

      this.skin.capturePalette(this.palette);
      final legend.core.renderer.QueuedModelSkinned skinned = legend.game.combat.trellis.HdLighting.queueSkinned(RENDERER, this.gpu.object, this.world, this.root);
      skinned.palette(this.palette, this.skin.joints());
      queued = skinned;

      if(HdGpuSkin.COMPARE) {
        // The same pose skinned on the CPU, drawn as a second copy of the body; only one of the two shows at a time
        skinned.hideWhen(() -> !HdGpuSkin.compareShowCard);
        this.skin.skinPalette(this.palette, this.mesh.vertices());
        this.mesh.update();
        legend.game.combat.trellis.HdLighting.queueStandard(RENDERER, this.object, this.world, this.root).texture(this.texture, 0).depthOffset(HdRenderContext.depthOffset(model)).hideWhen(() -> HdGpuSkin.compareShowCard);
      }
    } else {
      queued = legend.game.combat.trellis.HdLighting.queueStandard(RENDERER, this.object, this.world, this.root);
    }
    queued.texture(this.texture, 0).depthOffset(HdRenderContext.depthOffset(model));
    if(useScissor) {
      queued.scissor(scissor);
    }
    if(!this.reportedImportedDraw && !this.importedPackageId.isEmpty()) {
      this.reportedImportedDraw = true;
      org.apache.logging.log4j.LogManager.getLogger(RigBowBattleHdModel.class).info("{} battle replacement verified on a submitted HD frame: {}; HD weapon={}; hand fitted={}",
        this.label, this.importedPackageId, this.bow != null, this.palmPoint != null);
      legend.game.release.ReleaseRuntime.recordBattleReplacementDraw(this.importedPackageId);
    }
    if(this.bow != null && propVisible) {
      this.bow.queue(model, useScissor, scissor, this.drawPoint(), this.holding ? this.palm() : null);
    }
    this.recordPoseBlend(queued, this.bow != null && propVisible && this.bow.queuedThisTick());
    if(deferUpload) {
      this.poseBlend.deferUpload();
      RENDERER.deferUpload(this.poseBlend::flushUpload);
    }
  }

  /** Decided once, on the first draw (see RigBattleHdModel.cardSkinning). The bow class has no capture or measuring telemetry; the live bridge needs the CPU vertices. */
  private boolean cardSkinning() {
    if(this.cardMode == null) {
      this.cardMode = this.gpu != null && this.live == null && this.skin.canSolveOnly() && RENDERER.enableSkinning();
      org.apache.logging.log4j.LogManager.getLogger(RigBowBattleHdModel.class).info("{}: skinned on the {}", this.label, this.cardMode ? "graphics card" : "CPU");
    }

    return this.cardMode && this.live == null;
  }

  @Override
  public boolean blendsPose() {
    return !this.skin.usesDualQuaternion();
  }

  /** The drawing-hand point of a frame from its root transform and joint palette: the same point {@link #drawPoint} finds from the rig, for a blended pose */
  private Vector3f drawPointOf(final Matrix4f root, final float[] palette) {
    return drawPointOf(root, palette, this.drawJoints, this.drawPivots);
  }

  static Vector3f drawPointOf(final Matrix4f root, final float[] palette, final int[] drawJoints, final Vector3f[] drawPivots) {
    final Vector3f sum = new Vector3f();
    for(int i = 0; i < drawJoints.length; i++) {
      final int a = drawJoints[i] * 21;
      final Vector3f p = drawPivots[i];
      sum.add(palette[a] * p.x + palette[a + 1] * p.y + palette[a + 2] * p.z + palette[a + 3],
        palette[a + 4] * p.x + palette[a + 5] * p.y + palette[a + 6] * p.z + palette[a + 7],
        palette[a + 8] * p.x + palette[a + 9] * p.y + palette[a + 10] * p.z + palette[a + 11]);
    }

    return root.transformPosition(sum.div(drawJoints.length));
  }

  /** Smooth battles trial: hands this tick's pose to the blender, which draws the in-between frames. The bow follows the holding hand and its string is rebuilt for each frame. */
  private void recordPoseBlend(final legend.core.renderer.QueuedModelStandard queued, final boolean bowDrawn) {
    if(!RENDERER.isInterpolating() || !this.blendsPose()) {
      if(this.poseBlend != null) {
        this.poseBlend.forget();
      }

      return;
    }

    if(this.palette == null) {
      this.palette = new float[this.skin.joints() * 21];
    }

    if(this.poseBlend == null) {
      this.poseBlend = new HdPoseBlend(new HdPoseBlend.Rig() {
        @Override
        public int joints() {
          return RigBowBattleHdModel.this.skin.joints();
        }

        @Override
        public Vector3f pivot(final int joint) {
          return RigBowBattleHdModel.this.skin.pivotOf(joint);
        }

        @Override
        public int parent(final int joint) {
          return RigBowBattleHdModel.this.skin.parentOf(joint);
        }

        @Override
        public int[] order() {
          return RigBowBattleHdModel.this.skin.jointOrder();
        }

        @Override
        public void skin(final float[] palette, final float[] vertices) {
          RigBowBattleHdModel.this.skin.skinPalette(palette, vertices);
        }
      }, this.mesh.vertices(), new HdPoseBlend.Output() {
        @Override
        public void upload() {
          RigBowBattleHdModel.this.mesh.update();
        }

        @Override
        public boolean skinsOnCard() {
          return RigBowBattleHdModel.this.cardMode == Boolean.TRUE;
        }

        @Override
        public void palette(final float[] palette) {
          if(RigBowBattleHdModel.this.bodyQueued instanceof final legend.core.renderer.QueuedModelSkinned skinned) {
            skinned.palette(palette, RigBowBattleHdModel.this.skin.joints());
          }

          if(HdGpuSkin.COMPARE) {
            // Test aid: the CPU twin of the body shows the same blended pose
            RigBowBattleHdModel.this.skin.skinPalette(palette, RigBowBattleHdModel.this.mesh.vertices());
            RigBowBattleHdModel.this.mesh.update();
          }
        }

        @Override
        public void body(final Matrix4f world) {
          RigBowBattleHdModel.this.blendedBodyWorld.set(world);
          RigBowBattleHdModel.this.blendRoot.set(world);
          RigBowBattleHdModel.this.blendRoot.transfer.set(world.m30(), world.m31(), world.m32());
          RigBowBattleHdModel.this.bodyQueued.blendTransform(world);
          RigBowBattleHdModel.this.bodyQueued.relight(RigBowBattleHdModel.this.blendRoot);
        }

        @Override
        public void weapon(final Matrix4f world) {
          RigBowBattleHdModel.this.bow.blendBow(world, RigBowBattleHdModel.this.blendedBodyWorld);
        }

        @Override
        public void frame(final Matrix4f root, final float[] palette) {
          if(RigBowBattleHdModel.this.bowRecorded) {
            // The string follows the drawing hand of this very frame, in this frame's bow transform
            RigBowBattleHdModel.this.bow.blendString(RigBowBattleHdModel.this.drawPointOf(root, palette));
          }
        }
      });
    }

    this.poseBlend.label = this.label;
    this.bodyQueued = queued;
    this.bowRecorded = bowDrawn;
    this.skin.capturePalette(this.palette);
    if(bowDrawn) {
      final float deviation = this.drawPointOf(this.world, this.palette).distance(this.drawPoint());
      if(deviation > drawPointDeviation) {
        drawPointDeviation = deviation;
      }
    }

    this.poseBlend.record(RENDERER.interpolationTick() + 1, this.palette, this.world, bowDrawn ? this.bow.drawnWorld() : null, bowDrawn && this.holding ? this.holdJoints[1] : -1);
    RENDERER.addPoseBlender(this.poseBlend);
  }

  private Vector3f jointPoint(final int slot) {
    final MV joint = new MV();
    this.skin.jointWorld(this.holdJoints[slot], this.root, joint);
    return joint.transform(new Vector3f(this.holdPivots[slot])).add(joint.transfer);
  }

  /** The palm (HD fist centre) in world space after the latest skin pass. */
  private Vector3f palm() {
    final MV joint = new MV();
    this.skin.jointWorld(this.holdJoints[1], this.root, joint);
    return joint.transform(new Vector3f(this.palmPoint)).add(joint.transfer);
  }

  private static float smooth(final float v, final float a, final float b) {
    final float t = Math.max(0f, Math.min(1f, (v - a) / (b - a)));
    return t * t * (3 - 2 * t);
  }

  private static Matrix3f frame(final Vector3f f, final Vector3f k) {
    final Vector3f c = new Vector3f(f).cross(k);
    return new Matrix3f(f.x, f.y, f.z, k.x, k.y, k.z, c.x, c.y, c.z);
  }

  /**
   * First-pass hook of the rig (native part rotations already applied). The native hand block is flexed and rolled for a PS1 mesh; the HD hand must instead continue the
   * forearm (neutral wrist) with its knuckle line along the bow handle, so the fist wraps the grip. Rotates the hand joint (and its fingers) about the wrist; blended
   * out when the forearm points along the handle (no defined roll). Native animation of everything else is untouched.
   */
  private Matrix3f[] reach(final Model124 model) {
    if(!this.holding || this.bow == null || !this.alignWrist) {
      return null;
    }
    final Matrix4f frame = this.bow.nativeFrame(model);
    if(frame == null) {
      return null;
    }
    final Vector3f fore = this.jointPoint(0), hand = this.jointPoint(1), index = this.jointPoint(2), middle = this.jointPoint(3), pinky = this.jointPoint(4);
    final Vector3f dir = new Vector3f(hand).sub(fore);
    final Vector3f fingers = new Vector3f(middle).sub(hand);
    final Vector3f knuckles = new Vector3f(pinky).sub(index);
    if(dir.lengthSquared() < 1e-6f || fingers.lengthSquared() < 1e-6f) {
      return null;
    }
    dir.normalize();
    fingers.normalize();
    knuckles.fma(-knuckles.dot(fingers), fingers);
    if(knuckles.lengthSquared() < 1e-8f) {
      return null;
    }
    knuckles.normalize();
    final Vector4f col = frame.getColumn(1, new Vector4f());
    final Vector3f axis = new Vector3f(col.x, col.y, col.z);
    if(!axis.isFinite() || axis.lengthSquared() < 1e-12f) {
      return null;
    }
    axis.normalize();
    if(axis.dot(knuckles) < 0f) {
      axis.negate();
    }
    final Vector3f target = new Vector3f(axis).fma(-axis.dot(dir), dir);
    final float weight = smooth(target.length(), 0.35f, 0.7f);
    if(weight <= 0f) {
      return null;
    }
    target.normalize();
    final Matrix3f rotation = new Matrix3f(frame(dir, target)).mul(new Matrix3f(frame(fingers, knuckles)).transpose());
    final AxisAngle4f aa = new AxisAngle4f().set(rotation);
    aa.angle *= weight;
    final Matrix3f blended = new Matrix3f().rotation(aa);
    final Matrix3f root3 = new Matrix3f(this.root);
    final Matrix3f inverse = new Matrix3f(root3).invert();
    final Matrix3f[] out = new Matrix3f[this.skin.joints()];
    out[this.holdJoints[1]] = new Matrix3f(inverse).mul(blended).mul(root3);
    return out;
  }

  /** Where the right (drawing) hand holds the string, in world space: mean of the second finger joints of index, middle and ring after the latest skin pass. */
  private Vector3f drawPoint() {
    final Vector3f sum = new Vector3f();
    final MV joint = new MV();
    for(int i = 0; i < this.drawJoints.length; i++) {
      this.skin.jointWorld(this.drawJoints[i], this.root, joint);
      // jointWorld maps source coordinates to world; the joint itself sits at its rest pivot.
      sum.add(joint.transform(new Vector3f(this.drawPivots[i])).add(joint.transfer));
    }
    return sum.div(this.drawJoints.length);
  }

  @Override
  public void delete() {
    if(this.poseBlend != null) {
      org.apache.logging.log4j.LogManager.getLogger(RigBowBattleHdModel.class).info("{}: smooth battles: {} ticks blended, {} snapped (last reason: {}); largest drawing-hand point deviation {} units",
        this.label, this.poseBlend.blendedTicks, this.poseBlend.snappedTicks, this.poseBlend.snapReason(), drawPointDeviation);
    }
    if(this.live != null) {
      this.live.close();
    }
    if(this.bow != null) {
      this.bow.delete();
    }
    if(this.gpu != null) {
      this.gpu.delete();
    }
    this.object.delete();
    this.texture.delete();
  }
}
