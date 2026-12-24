package legend.core.renderer;

import legend.core.QueuePool;
import org.joml.Math;
import org.joml.Matrix3f;
import org.joml.Matrix4f;
import org.joml.Quaternionf;
import org.joml.Vector3f;

import javax.annotation.Nullable;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;

/**
 * Renders several frames for each battle tick by blending the models and camera queued by the last two ticks. Game logic isn't involved at all, it
 * keeps running at its own rate and always sees un-blended values. The last frame of each tick is drawn exactly as the tick queued it.
 * <p>
 * Adapted from {@code legend.core.renderer.FrameInterpolator} in qmqz/Limitless-Dragoon, tag release-1.0 (tip commit a0ce1c3d), AGPL-3.0, which this
 * project is also licensed under. Kept: the two-tick snapshot model, grouping, jump limits and snapping, whole-body snapping, camera blend/restore and
 * the ordering rules. Removed: field/world map support, scrolling backgrounds, texture scrolls, per-tick geometry blending and per-shader values.
 * Added: {@link PoseBlender}, which lets a body that rewrites its own vertices (the HD bodies) take part.
 */
public class FrameInterpolator {
  /** Movement below these limits is always blended (world units, radians) */
  static final float WORLD_JUMP = 300.0f;
  static final float ANGLE_JUMP = Math.toRadians(8.0f);
  /** Movement above these limits is never blended */
  static final float WORLD_JUMP_MAX = 3000.0f;
  static final float ANGLE_JUMP_MAX = Math.toRadians(45.0f);
  /** In between those limits, movement is a jump if it's this many times faster than it was during the last tick */
  private static final float JUMP_ACCELERATION = 3.0f;

  /** A body that rewrites its own vertices each tick. It blends its own pose, but is told when to do so and with what ratio. */
  public interface PoseBlender {
    /** Called once per drawn frame of a tick that queued this body, before rendering. {@code ratio} is 1 for the last frame, which must be exactly what the tick queued. */
    void blend(float ratio);
  }

  private int requestedFrames = 1;
  private int requestedFps;

  /** Number of frames to render for the current tick */
  private int frames = 1;
  private int frame;
  /** Number of ticks captured since the last reset. Blenders use it to tell whether they were also drawn during the previous tick. */
  private long tick;

  private Map<Group, List<Snapshot>> previous = new HashMap<>();
  private Map<Group, List<Snapshot>> current = new HashMap<>();
  private final List<Blend> blends = new ArrayList<>();
  private final List<RenderBatch> blendedBatches = new ArrayList<>();
  private final Map<Object, Body> bodies = new IdentityHashMap<>();
  private final List<PoseBlender> queuedBlenders = new ArrayList<>();
  private final List<PoseBlender> blenders = new ArrayList<>();

  /** The engine state that's being drawn */
  @Nullable
  private Object scene;

  private boolean hasPrevious;
  private boolean cameraCut;
  private final CameraState previousCamera = new CameraState();
  private final CameraState currentCamera = new CameraState();

  private final Quaternionf tempRotation = new Quaternionf();
  private final Vector3f tempTranslation = new Vector3f();
  private final Vector3f tempScale = new Vector3f();

  /** Must be called each tick that should be interpolated, before models are queued. {@code fps} is the frame rate required to do so. */
  void request(final int frames, final int fps) {
    this.requestedFrames = frames;
    this.requestedFps = fps;
    this.queuedBlenders.clear();
  }

  /** Forgets the last tick if it was drawn by something else */
  void setScene(@Nullable final Object scene) {
    if(this.scene != scene) {
      this.scene = scene;
      this.hasPrevious = false;
    }
  }

  boolean isRequested() {
    return this.requestedFrames > 1;
  }

  /** The tick that is being drawn. Changes each time a tick has been captured. */
  public long tick() {
    return this.tick;
  }

  /** The number of frames that this tick is drawn as (1 if nothing is blended) */
  int frames() {
    return this.frames;
  }

  /** Registers a body that queued itself this tick. Ignored unless this tick is being interpolated. */
  void addBlender(final PoseBlender blender) {
    if(this.isRequested()) {
      this.queuedBlenders.add(blender);
    }
  }

  /** True if there are frames left to render before the game needs to tick again */
  boolean hasPendingFrame() {
    return this.frame + 1 < this.frames;
  }

  void nextFrame() {
    this.frame++;
  }

  /**
   * If we can't render fast enough, drops in-between frames (those that are already late, as told by {@code late}) instead of slowing the game down.
   *
   * @return true if that used up the rest of the tick, so the game has to tick right away
   */
  boolean dropLateFrames(final java.util.function.BooleanSupplier late) {
    boolean finished = false;

    while(this.hasPendingFrame() && late.getAsBoolean()) {
      this.nextFrame();
      finished = !this.hasPendingFrame();
    }

    return finished;
  }

  /** Index of the frame that is being drawn within its tick, 0 for the one that ticked the game */
  int frameIndex() {
    return this.frame;
  }

  /** Ratio of the frame that is about to be drawn, 1 on the last one */
  float ratio() {
    return this.frames <= 1 ? 1.0f : (this.frame + 1.0f) / this.frames;
  }

  /** Stop interpolating, and don't blend from anything that was queued before this */
  void reset() {
    this.requestedFrames = 1;
    this.frames = 1;
    this.frame = 0;
    this.hasPrevious = false;
    this.previous.clear();
    this.current.clear();
    this.blends.clear();
    this.blendedBatches.clear();
    this.queuedBlenders.clear();
    this.blenders.clear();
  }

  /** Called after a tick has queued everything it's going to draw */
  void capture(final RenderBatch mainBatch, final List<RenderBatch> batches, final Camera camera, final int fps) {
    // If something else took over the frame rate during the tick (e.g. an FMV started) our timing no longer applies
    if(!this.isRequested() || fps != this.requestedFps) {
      this.reset();
      return;
    }

    this.frames = this.requestedFrames;
    this.requestedFrames = 1;
    this.frame = 0;
    this.tick++;
    this.blends.clear();
    this.blendedBatches.clear();

    this.blenders.clear();
    this.blenders.addAll(this.queuedBlenders);
    this.queuedBlenders.clear();

    final Map<Group, List<Snapshot>> oldest = this.previous;
    this.previous = this.current;
    this.current = oldest;
    this.current.clear();

    this.previousCamera.set(this.currentCamera);
    this.currentCamera.capture(camera.getView(), mainBatch.projectionDepth);
    this.cameraCut = !this.hasPrevious || this.currentCamera.jumpedFrom(this.previousCamera);

    for(int i = 0; i < batches.size(); i++) {
      this.captureBatch(batches.get(i));
    }

    this.captureBatch(mainBatch);

    this.hasPrevious = true;
  }

  private void captureBatch(final RenderBatch batch) {
    final int firstBlend = this.blends.size();
    // UI and everything else in the ortho pool is never blended, it has to show the actual state of the game
    this.capturePool(batch.modelPool);

    final List<Blend> batchBlends = this.blends.subList(firstBlend, this.blends.size());

    // Bodies either blend or snap as a whole. The part that moved the least tells us how far the body itself went, limbs can be a lot faster.
    this.bodies.clear();
    for(final Blend blend : batchBlends) {
      if(blend.model.interpolationMode == InterpolationMode.RIGID) {
        final Body body = this.bodies.computeIfAbsent(blend.model.interpolationOwner, k -> new Body());
        body.motion = Math.min(body.motion, blend.to.motion);
        body.previousMotion = Math.min(body.previousMotion, blend.from.motion);
      }
    }

    batchBlends.removeIf(blend -> {
      if(blend.model.interpolationMode == InterpolationMode.RIGID) {
        final Body body = this.bodies.get(blend.model.interpolationOwner);
        return body == null ? blend.jumped : jumped(body.motion, body.previousMotion, WORLD_JUMP, WORLD_JUMP_MAX);
      }

      return blend.jumped;
    });

    this.blendedBatches.add(batch);
  }

  private void capturePool(final QueuePool<QueuedModel<?, ?>> pool) {
    final int firstBlend = this.blends.size();

    for(int i = 0; i < pool.size(); i++) {
      final QueuedModel<?, ?> model = pool.get(i);

      if(model.interpolationMode == InterpolationMode.NONE) {
        continue;
      }

      final Group group = new Group(pool, model.interpolationOwner, model.interpolationKey, model.obj);
      final List<Snapshot> snapshots = this.current.computeIfAbsent(group, k -> new ArrayList<>(1));
      final Snapshot snapshot = new Snapshot(model);
      final Blend blend = new Blend(model, group, snapshots.size(), snapshot);
      this.blends.add(blend);
      snapshots.add(snapshot);
    }

    // If the number of identical models in a group has changed we can't tell which is which
    int kept = firstBlend;
    for(int i = firstBlend; i < this.blends.size(); i++) {
      final Blend blend = this.blends.get(i);
      final List<Snapshot> old = this.hasPrevious ? this.previous.get(blend.group) : null;

      if(old != null && old.size() == this.current.get(blend.group).size()) {
        blend.from = old.get(blend.index);
        blend.to.motion = blend.to.pose.translation.distance(blend.from.pose.translation);
        blend.jumped = jumped(blend.to.motion, blend.from.motion, WORLD_JUMP, WORLD_JUMP_MAX);
        this.blends.set(kept++, blend);
      }
    }

    this.blends.subList(kept, this.blends.size()).clear();
  }

  /** True if something moved too far (or too suddenly) for the in-between frames to be believable */
  public static boolean jumped(final float motion, final float previousMotion, final float limit, final float max) {
    // Previous motion is capped so that a jump doesn't excuse another one right after it
    return motion > max || motion > limit && motion > Math.min(previousMotion, max / JUMP_ACCELERATION) * JUMP_ACCELERATION;
  }

  /** Moves everything into place for the current frame. {@link #restoreCamera} has to be called after rendering. */
  void apply(final RenderBatch mainBatch, final Camera camera) {
    if(this.frames <= 1) {
      return;
    }

    final float ratio = this.ratio();

    for(int i = 0; i < this.blends.size(); i++) {
      this.blends.get(i).apply(ratio, this);
    }

    for(int i = 0; i < this.blenders.size(); i++) {
      this.blenders.get(i).blend(ratio);
    }

    for(int i = 0; i < this.blendedBatches.size(); i++) {
      this.blendedBatches.get(i).needsSorting = true;
    }

    if(!this.cameraCut && ratio < 1.0f) {
      this.blend(this.previousCamera.world, this.currentCamera.world, ratio, camera.getView()).invertAffine();

      if(this.previousCamera.projectionDepth != this.currentCamera.projectionDepth) {
        mainBatch.setProjectionDepth(Math.lerp(this.previousCamera.projectionDepth, this.currentCamera.projectionDepth, ratio));
      }
    }
  }

  /** The game reads the camera while ticking, so it must never see a blended one */
  void restoreCamera(final RenderBatch mainBatch, final Camera camera) {
    if(this.frames <= 1) {
      return;
    }

    camera.getView().set(this.currentCamera.view);

    if(mainBatch.projectionDepth != this.currentCamera.projectionDepth) {
      mainBatch.setProjectionDepth(this.currentCamera.projectionDepth);
    }
  }

  /** Blends two poses with the same rules that are used for models. Public so bodies that blend themselves snap and blend consistently. */
  public static Matrix4f blendPose(final Pose from, final Pose to, final float ratio, final Matrix4f out) {
    final Vector3f translation = new Vector3f();
    from.translation.lerp(to.translation, ratio, translation);

    if(from.rigid && to.rigid && from.mirrored == to.mirrored) {
      final Quaternionf rotation = new Quaternionf();
      final Vector3f scale = new Vector3f();
      from.rotation.slerp(to.rotation, ratio, rotation);
      from.scale.lerp(to.scale, ratio, scale);
      return out.translationRotateScale(translation, rotation, scale);
    }

    // Skewed or flattened, there's no rotation to speak of
    return from.matrix.lerp(to.matrix, ratio, out).setTranslation(translation);
  }

  private Matrix4f blend(final Pose from, final Pose to, final float ratio, final Matrix4f out) {
    from.translation.lerp(to.translation, ratio, this.tempTranslation);

    if(from.rigid && to.rigid && from.mirrored == to.mirrored) {
      from.rotation.slerp(to.rotation, ratio, this.tempRotation);
      from.scale.lerp(to.scale, ratio, this.tempScale);
      return out.translationRotateScale(this.tempTranslation, this.tempRotation, this.tempScale);
    }

    return from.matrix.lerp(to.matrix, ratio, out).setTranslation(this.tempTranslation);
  }

  private static class Body {
    private float motion = Float.MAX_VALUE;
    private float previousMotion = Float.MAX_VALUE;
  }

  private record Group(Object pool, @Nullable Object owner, @Nullable Object key, Object shape) {
    @Override
    public boolean equals(final Object other) {
      return other instanceof final Group g && this.pool == g.pool && this.owner == g.owner && this.key == g.key && this.shape.equals(g.shape);
    }

    @Override
    public int hashCode() {
      return ((System.identityHashCode(this.pool) * 31 + System.identityHashCode(this.owner)) * 31 + System.identityHashCode(this.key)) * 31 + this.shape.hashCode();
    }
  }

  private static class Snapshot {
    private final Pose pose = new Pose();
    @Nullable
    private final Matrix4f lightDirection;
    /** Distance travelled since the last tick */
    private float motion;

    private Snapshot(final QueuedModel<?, ?> model) {
      this.pose.set(model.transforms);
      final Matrix4f lightDirection = model.getLightDirection();
      this.lightDirection = lightDirection != null ? new Matrix4f(lightDirection) : null;
    }
  }

  private static class Blend {
    private final QueuedModel<?, ?> model;
    private final Group group;
    private final int index;
    private final Snapshot to;
    private Snapshot from;
    private boolean jumped;

    private Blend(final QueuedModel<?, ?> model, final Group group, final int index, final Snapshot to) {
      this.model = model;
      this.group = group;
      this.index = index;
      this.to = to;
    }

    private void apply(final float ratio, final FrameInterpolator interpolator) {
      if(ratio >= 1.0f) {
        this.model.transforms.set(this.to.pose.matrix);
      } else {
        interpolator.blend(this.from.pose, this.to.pose, ratio, this.model.transforms);
      }

      final Matrix4f lightDirection = this.model.getLightDirection();
      if(lightDirection != null && this.from.lightDirection != null && this.to.lightDirection != null) {
        if(ratio >= 1.0f) {
          lightDirection.set(this.to.lightDirection);
        } else {
          this.from.lightDirection.lerp(this.to.lightDirection, ratio, lightDirection);
        }
      }
    }
  }

  /** A transformation matrix split up into parts that can be blended without distorting the model */
  public static class Pose {
    public final Matrix4f matrix = new Matrix4f();
    public final Vector3f translation = new Vector3f();
    public final Quaternionf rotation = new Quaternionf();
    public final Vector3f scale = new Vector3f();
    /** False if the matrix can't be represented as a rotation and scale */
    public boolean rigid;
    public boolean mirrored;

    public void set(final Matrix4f matrix) {
      this.matrix.set(matrix);
      matrix.getTranslation(this.translation);
      matrix.getScale(this.scale);
      this.mirrored = matrix.determinant3x3() < 0.0f;
      this.rigid = false;

      if(this.scale.x < 1.0e-6f || this.scale.y < 1.0e-6f || this.scale.z < 1.0e-6f) {
        return;
      }

      if(this.mirrored) {
        this.scale.x = -this.scale.x;
      }

      final Matrix3f axes = new Matrix3f(matrix);
      axes.m00(axes.m00 / this.scale.x).m01(axes.m01 / this.scale.x).m02(axes.m02 / this.scale.x);
      axes.m10(axes.m10 / this.scale.y).m11(axes.m11 / this.scale.y).m12(axes.m12 / this.scale.y);
      axes.m20(axes.m20 / this.scale.z).m21(axes.m21 / this.scale.z).m22(axes.m22 / this.scale.z);

      final float xy = axes.m00 * axes.m10 + axes.m01 * axes.m11 + axes.m02 * axes.m12;
      final float xz = axes.m00 * axes.m20 + axes.m01 * axes.m21 + axes.m02 * axes.m22;
      final float yz = axes.m10 * axes.m20 + axes.m11 * axes.m21 + axes.m12 * axes.m22;

      if(Math.abs(xy) < 0.01f && Math.abs(xz) < 0.01f && Math.abs(yz) < 0.01f) {
        this.rotation.setFromNormalized(axes);
        this.rigid = true;
      }
    }

    public void set(final Pose other) {
      this.matrix.set(other.matrix);
      this.translation.set(other.translation);
      this.rotation.set(other.rotation);
      this.scale.set(other.scale);
      this.rigid = other.rigid;
      this.mirrored = other.mirrored;
    }
  }

  private static class CameraState {
    private final Matrix4f view = new Matrix4f();
    /** The camera's position and rotation in the world, i.e. the inverse of the view */
    private final Pose world = new Pose();
    private final Matrix4f temp = new Matrix4f();
    private float projectionDepth;
    private float motion;
    private float rotation;

    private void capture(final Matrix4f view, final float projectionDepth) {
      this.view.set(view);
      this.world.set(view.invertAffine(this.temp));
      this.projectionDepth = projectionDepth;
      this.motion = 0.0f;
      this.rotation = 0.0f;
    }

    private void set(final CameraState other) {
      this.view.set(other.view);
      this.world.set(other.world);
      this.projectionDepth = other.projectionDepth;
      this.motion = other.motion;
      this.rotation = other.rotation;
    }

    private boolean jumpedFrom(final CameraState previous) {
      this.motion = this.world.translation.distance(previous.world.translation);
      final float dot = Math.abs(this.world.rotation.dot(previous.world.rotation));
      this.rotation = 2.0f * Math.safeAcos(dot);

      return
        jumped(this.motion, previous.motion, WORLD_JUMP, WORLD_JUMP_MAX) ||
        jumped(this.rotation, previous.rotation, ANGLE_JUMP, ANGLE_JUMP_MAX);
    }
  }
}
