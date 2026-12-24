package legend.core.renderer;

import javafx.application.Application;
import javafx.application.Platform;
import legend.core.Config;
import legend.core.LitModel;
import legend.core.MathHelper;
import legend.core.QueuePool;
import legend.core.Version;
import legend.core.gpu.Bpp;
import legend.core.gte.MV;
import legend.core.lang.RawText;
import legend.core.platform.Window;
import legend.core.platform.WindowEvents;
import legend.core.platform.input.InputAction;
import legend.core.platform.input.InputKey;
import legend.core.platform.input.InputMod;
import legend.game.EngineState;
import legend.game.combat.Battle;
import legend.game.debugger.Debugger;
import legend.game.scripting.FlowControl;
import legend.game.scripting.RunningScript;
import legend.game.scripting.ScriptDescription;
import legend.game.scripting.ScriptParam;
import legend.game.ui.GameOverlay;
import legend.turnorder.TurnOrderMod;
import org.apache.logging.log4j.LogManager;
import org.apache.logging.log4j.Logger;
import org.joml.Matrix4f;
import org.joml.Vector2f;
import org.lwjgl.BufferUtils;

import java.io.IOException;
import java.nio.FloatBuffer;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.Deque;
import java.util.EnumMap;
import java.util.LinkedList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Function;
import java.util.function.Supplier;

import static legend.core.GameEngine.CONFIG;
import static legend.core.GameEngine.EVENTS;
import static legend.core.GameEngine.GTE;
import static legend.core.GameEngine.MODS;
import static legend.core.GameEngine.PLATFORM;
import static legend.core.GameEngine.RENDERER;
import static legend.core.MathHelper.PI;
import static legend.game.EngineStates.currentEngineState_8004dd04;
import static legend.game.Graphics.worldToScreenMatrix_800c3548;
import static legend.game.modding.coremod.CoreMod.DISABLE_MOUSE_INPUT_CONFIG;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_DEBUG_FRAME_ADVANCE;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_DEBUG_FRAME_ADVANCE_HOLD;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_DEBUG_OPEN_DEBUGGER;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_DEBUG_PAUSE;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_DEBUG_RELOAD_SHADERS;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_DEBUG_TOGGLE_WIREFRAME;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_FREECAM_BACKWARD;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_FREECAM_DOWN;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_FREECAM_FORWARD;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_FREECAM_LEFT;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_FREECAM_RIGHT;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_FREECAM_TOGGLE;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_FREECAM_UP;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_GENERAL_SLOW_DOWN;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_GENERAL_SPEED_UP;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_GENERAL_TOGGLE_FULLSCREEN;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_GENERAL_TOGGLE_SPEED;
import static legend.game.modding.coremod.CoreMod.INPUT_ACTION_GENERAL_TURBO;
import static legend.game.modding.coremod.CoreMod.LEGACY_WIDESCREEN_MODE_CONFIG;
import static legend.game.modding.coremod.CoreMod.RESOLUTION_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_ABERRATION_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_BLOOM_INTENSITY_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_BLOOM_RADIUS_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_BLOOM_THRESHOLD_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_BRIGHTNESS_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_DISCOLOUR_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_EDGE_WARP_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_ENABLE_CRT_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_GRILLE_OPACITY_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_NOISE_OPACITY_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_NOISE_SPEED_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_PIXELATE_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_ROLL_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_ROLL_INTENSITY_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_ROLL_SIZE_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_ROLL_SPEED_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_ROLL_VARIATION_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_SCANLINES_OPACITY_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_STATIC_INTENSITY_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_VIGNETTE_INTENSITY_CONFIG;
import static legend.game.modding.coremod.CoreMod.SHADER_VIGNETTE_OPACITY_CONFIG;

public class RenderEngine {
  private static final boolean RECORD_QUALIFICATION_FRAMES = Boolean.getBoolean("devbridge.qualification.recordFrames");
  private final RenderEngineHooks.FrameTiming frameTiming = new RenderEngineHooks.FrameTiming();
  private static final Logger LOGGER = LogManager.getFormatterLogger(RenderEngine.class);

  public static int legacyMode;

  private final List<RenderBatch> batches = new ArrayList<>();
  private final RenderBatch mainBatch;
  public final ScissorStack scissorStack;
  private RenderApi api;

  private Camera camera2d;
  private Camera camera3d;
  private Window window;
  private ShaderUniformBuffer transformsUniform;
  private ShaderUniformBuffer transforms2Uniform;
  private ShaderUniformBuffer lightUniform;
  private ShaderUniformBuffer projectionUniform;
  ShaderUniformBuffer scissorUniform;
  private ShaderUniformBuffer clutAnimationUniform;
  private final FloatBuffer transformsBuffer = BufferUtils.createFloatBuffer(4 * 4 * 2);
  private final FloatBuffer transforms2Buffer = BufferUtils.createFloatBuffer((4 * 4 + 4) * 128);
  private final FloatBuffer lightBuffer = BufferUtils.createFloatBuffer((4 * 4 + 3 * 4 + 4) * 128); // 3*4 since glsl std140 means mat3's are basically 3 vec4s
  private final FloatBuffer projectionBuffer = BufferUtils.createFloatBuffer(4);
  final FloatBuffer scissorBuffer = BufferUtils.createFloatBuffer(4);
  private final FloatBuffer clutAnimationBuffer = BufferUtils.createFloatBuffer(2 * 2 * 1024); // 2 sets of 2 vectors
  private int clutAnimationBufferIndex;
  private boolean frameSkip = true;
  private TurnOrderMod turnOrderMod;
  private boolean turnOrderModSearched;

  public static final ShaderType<SimpleShaderOptions> SIMPLE_SHADER = new ShaderType<>(
    options -> loadShader("Simple", "simple", "simple", options),
    shader -> {
      shader.bindUniformBlock("transforms", ShaderUniformBuffer.TRANSFORM);
      shader.bindUniformBlock("transforms2", ShaderUniformBuffer.TRANSFORM2);
      final ShaderUniformVec2 shiftUv = shader.uniformVec2("shiftUv");
      final ShaderUniformVec4 recolour = shader.uniformVec4("recolour");
      return () -> new SimpleShaderOptions(shiftUv, recolour);
    }
  );

  public static final ShaderType<CopyShaderOptions> COPY_SHADER = new ShaderType<>(
    options -> loadShader("Copy", "copy", "copy", options),
    shader -> {
      final ShaderUniformMat4 projection = shader.uniformMat4("projection");
      return () -> new CopyShaderOptions(projection);
    }
  );

  public static final ShaderType<ShaderOptionsStandard> STANDARD_SHADER = new ShaderType<>(
    options -> loadShader("Standard", "standard", "standard", options),
    shader -> {
      shader.use();
      shader.uniformInt("tex24").set(0);
      shader.uniformInt("tex15").set(1);
      shader.bindUniformBlock("transforms", ShaderUniformBuffer.TRANSFORM);
      shader.bindUniformBlock("transforms2", ShaderUniformBuffer.TRANSFORM2);
      shader.bindUniformBlock("lighting", ShaderUniformBuffer.LIGHTING);
      shader.bindUniformBlock("projectionInfo", ShaderUniformBuffer.PROJECTION_INFO);
      shader.bindUniformBlock("scissor", ShaderUniformBuffer.SCISSOR);
      shader.bindUniformBlock("clutAnimation", ShaderUniformBuffer.CLUT_ANIMATION);
      final ShaderUniformFloat modelIndex = shader.uniformFloat("modelIndex");
      final ShaderUniformVec3 recolour = shader.uniformVec3("recolour");
      final ShaderUniformVec2 uvOffset = shader.uniformVec2("uvOffset");
      final ShaderUniformVec2 clutOverride = shader.uniformVec2("clutOverride");
      final ShaderUniformVec2 tpageOverride = shader.uniformVec2("tpageOverride");
      final ShaderUniformFloat discardTranslucency = shader.uniformFloat("discardTranslucency");
      final ShaderUniformFloat translucency = shader.uniformFloat("translucency");
      final ShaderUniformFloat alpha = shader.uniformFloat("alpha");
      final ShaderUniformFloat useTextureAlpha = shader.uniformFloat("useTextureAlpha");
      return () -> new ShaderOptionsStandard(modelIndex, recolour, uvOffset, clutOverride, tpageOverride, discardTranslucency, translucency, alpha, useTextureAlpha);
    }
  );

  /** Graphics card skinning (skinned.vsh): standard.fsh with a vertex shader that skins from a joint palette. Only made when a body asks for it. */
  public static final ShaderType<ShaderOptionsStandard> SKINNED_SHADER = new ShaderType<>(
    options -> loadShader("Skinned", "skinned", "standard", options),
    shader -> {
      // A program that did not compile or link is never set up (every call would be a graphics error); enableSkinning refuses and discards it
      if(!shader.usable()) {
        return () -> null;
      }

      shader.use();
      shader.uniformInt("tex24").set(0);
      shader.uniformInt("tex15").set(1);
      shader.bindUniformBlock("transforms", ShaderUniformBuffer.TRANSFORM);
      shader.bindUniformBlock("transforms2", ShaderUniformBuffer.TRANSFORM2);
      shader.bindUniformBlock("lighting", ShaderUniformBuffer.LIGHTING);
      shader.bindUniformBlock("projectionInfo", ShaderUniformBuffer.PROJECTION_INFO);
      shader.bindUniformBlock("scissor", ShaderUniformBuffer.SCISSOR);
      shader.bindUniformBlock("clutAnimation", ShaderUniformBuffer.CLUT_ANIMATION);
      final ShaderUniformFloat modelIndex = shader.uniformFloat("modelIndex");
      final ShaderUniformVec3 recolour = shader.uniformVec3("recolour");
      final ShaderUniformVec2 uvOffset = shader.uniformVec2("uvOffset");
      final ShaderUniformVec2 clutOverride = shader.uniformVec2("clutOverride");
      final ShaderUniformVec2 tpageOverride = shader.uniformVec2("tpageOverride");
      final ShaderUniformFloat discardTranslucency = shader.uniformFloat("discardTranslucency");
      final ShaderUniformFloat translucency = shader.uniformFloat("translucency");
      final ShaderUniformFloat alpha = shader.uniformFloat("alpha");
      final ShaderUniformFloat useTextureAlpha = shader.uniformFloat("useTextureAlpha");
      final ShaderUniformVec4 jointPalette = shader.uniformVec4("jointPalette");
      return () -> new ShaderOptionsSkinned(modelIndex, recolour, uvOffset, clutOverride, tpageOverride, discardTranslucency, translucency, alpha, useTextureAlpha, jointPalette);
    }
  );

  public static final ShaderType<ShaderOptionsTmd> TMD_SHADER = new ShaderType<>(
    options -> loadShader("TMD", "tmd", "tmd", "tmd", options),
    shader -> {
      shader.use();
      shader.uniformInt("tex24").set(0);
      shader.uniformInt("tex15").set(1);
      shader.bindUniformBlock("transforms", ShaderUniformBuffer.TRANSFORM);
      shader.bindUniformBlock("transforms2", ShaderUniformBuffer.TRANSFORM2);
      shader.bindUniformBlock("lighting", ShaderUniformBuffer.LIGHTING);
      shader.bindUniformBlock("projectionInfo", ShaderUniformBuffer.PROJECTION_INFO);
      shader.bindUniformBlock("scissor", ShaderUniformBuffer.SCISSOR);
      shader.bindUniformBlock("clutAnimation", ShaderUniformBuffer.CLUT_ANIMATION);
      final ShaderUniformFloat modelIndex = shader.uniformFloat("modelIndex");
      final ShaderUniformVec3 recolour = shader.uniformVec3("recolour");
      final ShaderUniformVec2 uvOffset = shader.uniformVec2("uvOffset");
      final ShaderUniformVec2 clutOverride = shader.uniformVec2("clutOverride");
      final ShaderUniformVec2 tpageOverride = shader.uniformVec2("tpageOverride");
      final ShaderUniformFloat discardTranslucency = shader.uniformFloat("discardTranslucency");
      final ShaderUniformInt tmdTranslucency = shader.uniformInt("tmdTranslucency");
      final ShaderUniformInt usePs1Depth = shader.uniformInt("usePs1Depth");
      return () -> new ShaderOptionsTmd(modelIndex, recolour, uvOffset, clutOverride, tpageOverride, discardTranslucency, tmdTranslucency, usePs1Depth);
    }
  );

  public static final ShaderType<ShaderOptionsBattleTmd> BATTLE_TMD_SHADER = new ShaderType<>(
    options -> loadShader("Battle TMD", "battle_tmd", "tmd", "battle_tmd", options),
    shader -> {
      shader.use();
      shader.uniformInt("tex24").set(0);
      shader.uniformInt("tex15").set(1);
      shader.bindUniformBlock("transforms", ShaderUniformBuffer.TRANSFORM);
      shader.bindUniformBlock("transforms2", ShaderUniformBuffer.TRANSFORM2);
      shader.bindUniformBlock("lighting", ShaderUniformBuffer.LIGHTING);
      shader.bindUniformBlock("projectionInfo", ShaderUniformBuffer.PROJECTION_INFO);
      shader.bindUniformBlock("scissor", ShaderUniformBuffer.SCISSOR);
      shader.bindUniformBlock("clutAnimation", ShaderUniformBuffer.CLUT_ANIMATION);
      final ShaderUniformFloat modelIndex = shader.uniformFloat("modelIndex");
      final ShaderUniformVec3 recolour = shader.uniformVec3("recolour");
      final ShaderUniformVec2 uvOffset = shader.uniformVec2("uvOffset");
      final ShaderUniformVec2 clutOverride = shader.uniformVec2("clutOverride");
      final ShaderUniformVec2 tpageOverride = shader.uniformVec2("tpageOverride");
      final ShaderUniformFloat discardTranslucency = shader.uniformFloat("discardTranslucency");
      final ShaderUniformInt tmdTranslucency = shader.uniformInt("tmdTranslucency");
      final ShaderUniformInt usePs1Depth = shader.uniformInt("usePs1Depth");
      final ShaderUniformInt ctmdFlags = shader.uniformInt("ctmdFlags");
      final ShaderUniformVec3 battleColour = shader.uniformVec3("battleColour");
      return () -> new ShaderOptionsBattleTmd(modelIndex, recolour, uvOffset, clutOverride, tpageOverride, discardTranslucency, tmdTranslucency, usePs1Depth, ctmdFlags, battleColour);
    }
  );

  public static final ShaderType<ShaderOptionsScreen> SCREEN_SHADER = new ShaderType<>(
    options -> loadShader("Post", "post", "screen", options),
    shader -> {
      final ShaderUniformInt enableCrt = shader.uniformInt("enableCrt");
      final ShaderUniformFloat time = shader.uniformFloat("time");
      final ShaderUniformFloat scanlinesOpacity = shader.uniformFloat("scanlines_opacity");
      final ShaderUniformFloat scanlinesWidth = shader.uniformFloat("scanlines_width");
      final ShaderUniformFloat grilleOpacity = shader.uniformFloat("grille_opacity");
      final ShaderUniformVec2 resolution = shader.uniformVec2("resolution");
      final ShaderUniformInt pixelate = shader.uniformInt("pixelate");
      final ShaderUniformInt roll = shader.uniformInt("roll");
      final ShaderUniformFloat rollSpeed = shader.uniformFloat("roll_speed");
      final ShaderUniformFloat rollSize = shader.uniformFloat("roll_size");
      final ShaderUniformFloat rollVariation = shader.uniformFloat("roll_variation");
      final ShaderUniformFloat distortIntensity = shader.uniformFloat("distort_intensity");
      final ShaderUniformFloat noiseOpacity = shader.uniformFloat("noise_opacity");
      final ShaderUniformFloat noiseSpeed = shader.uniformFloat("noise_speed");
      final ShaderUniformFloat staticNoiseIntensity = shader.uniformFloat("static_noise_intensity");
      final ShaderUniformFloat aberration = shader.uniformFloat("aberration");
      final ShaderUniformFloat brightness = shader.uniformFloat("brightness");
      final ShaderUniformInt discolour = shader.uniformInt("discolor");
      final ShaderUniformFloat warpAmount = shader.uniformFloat("warp_amount");
      final ShaderUniformFloat vignetteIntensity = shader.uniformFloat("vignette_intensity");
      final ShaderUniformFloat vignetteOpacity = shader.uniformFloat("vignette_opacity");
      final ShaderUniformFloat bloomIntensity = shader.uniformFloat("bloom_intensity");
      final ShaderUniformFloat bloomThreshold = shader.uniformFloat("bloom_threshold");
      final ShaderUniformFloat bloomRadius = shader.uniformFloat("bloom_radius");
      final ShaderUniformVec4 turnOrderBounds = shader.uniformVec4("turn_order_bounds");
      return () -> new ShaderOptionsScreen(enableCrt, time, scanlinesOpacity, scanlinesWidth, grilleOpacity, resolution, pixelate, roll, rollSpeed, rollSize, rollVariation, distortIntensity, noiseOpacity, noiseSpeed, staticNoiseIntensity, aberration, brightness, discolour, warpAmount, vignetteIntensity, vignetteOpacity, bloomIntensity, bloomThreshold, bloomRadius, turnOrderBounds);
    }
  );

  private static final int RENDER_BUFFER_COUNT = 2;
  Shader<ShaderOptionsStandard> standardShader;
  ShaderOptionsStandard standardShaderOptions;
  Shader<ShaderOptionsStandard> skinnedShader;
  ShaderOptionsStandard skinnedShaderOptions;
  private boolean skinningTried;
  Shader<ShaderOptionsTmd> tmdShader;
  ShaderOptionsTmd tmdShaderOptions;
  Shader<ShaderOptionsBattleTmd> battleTmdShader;
  ShaderOptionsBattleTmd battleTmdShaderOptions;
  private final FrameBuffer[] renderBuffers = new FrameBuffer[RENDER_BUFFER_COUNT];
  private final Texture[] renderTextures = new Texture[RENDER_BUFFER_COUNT];
  private Texture depthTexture;
  private int renderBufferIndex;
  /** Set when resizing the window so that the render buffers will be resized on the next frame */
  private boolean resizeRenderBuffers;

  // Plain quads
  public final Map<Translucency, Obj> plainQuads = new EnumMap<>(Translucency.class);
  public Obj opaqueQuad;
  // Simple quads
  public Obj centredQuadOpaque;
  public Obj centredQuadBPlusF;
  public Obj centredQuadBMinusF;
  // Line box (reticles)
  public Obj lineBox;
  public Obj lineBoxBPlusF;
  // Render buffer
  public Obj renderBufferQuad;

  /** The actual width for rendering (taking into account resolution config) */
  private int renderWidth;
  /** The actual height for rendering (taking into account resolution config) */
  private int renderHeight;
  private float renderAspectRatio;

  private long lastFrame;
  private final VsyncClock vsync = new VsyncClock();
  /** One second of frame times for the fps counter: 60 slots overflowed at a draw rate above 60 (found when trying 120 FPS battles) */
  private final long[] frameTimes = new long[240];
  private int fpsIndex;
  private float currentFps;

  private Runnable renderCallback = () -> { };

  private static final float MOVE_SPEED = 0.96f;
  private static final float MOUSE_SPEED = 0.00175f;

  private float yaw;
  private float pitch;

  private boolean allowMovement;

  private boolean movingLeft;
  private boolean movingRight;
  private boolean movingForward;
  private boolean movingBackward;
  private boolean movingUp;
  private boolean movingDown;

  private boolean wireframeMode;

  /** Test aid for the smooth battles trial (null unless a test sets it) */
  public interface CompareHook {
    /** Runs after an in-between frame was drawn, with the blend ratio of that frame. The result is ignored. */
    boolean pass(int pass, int width, int height, float ratio);
  }

  public static volatile CompareHook compareHook;
  /** Test aid: while true an in-between frame is drawn again instead of going on to the next one */
  public static volatile boolean freezeInterpolation;

  private boolean togglePause;
  private boolean paused;
  private boolean frameAdvanceSingle;
  private boolean frameAdvance;
  private boolean reloadShaders;

  private int frameSkipIndex;

  private final Deque<Runnable> tasks = new LinkedList<>();

  /** Smooth battles trial: blends the last two ticks so that a tick can be drawn several times. See {@link FrameInterpolator}. */
  private final FrameInterpolator interpolator = new FrameInterpolator();
  /** True if the frame being drawn is an in-between frame, i.e. the game isn't ticked and the queue from the last tick is drawn again */
  private boolean interpolatedFrame;
  private final java.util.List<Runnable> deferredUploads = new java.util.ArrayList<>();

  public RenderEngine() {
    this.mainBatch = new RenderBatch(this, this.lightBuffer);
    this.scissorStack = new ScissorStack(this, this.mainBatch);
  }

  public RenderApi api() {
    return this.api;
  }

  /**
   * Adds a new render batch. Batches will be rendered in the order that they are
   * added. Depth buffer is cleared between batches, so each batch will be rendered
   * on top of the previous one. Use the returned {@link RenderBatch} to queue
   * models into this batch. Render batches have their own projections, widescreen
   * config, etc. and will need to be configured separately if desired. They start
   * out with a copy of the main render batch's config when they are created.
   */
  public RenderBatch addBatch() {
    final RenderBatch batch = new RenderBatch(this, this.mainBatch, this.lightBuffer);
    this.batches.add(batch);
    return batch;
  }

  private void resetBatches() {
    this.mainBatch.reset();

    for(int i = 0; i < this.batches.size(); i++) {
      this.batches.get(i).reset();
    }
  }

  public float getNativeAspectRatio() {
    return this.mainBatch.aspectRatio;
  }

  public void setRenderMode(final EngineState.RenderMode renderMode) {
    this.mainBatch.setRenderMode(renderMode);
  }

  public EngineState.RenderMode getRenderMode() {
    return this.mainBatch.getRenderMode();
  }

  public float getWidescreenOrthoOffsetX() {
    return this.mainBatch.widescreenOrthoOffsetX;
  }

  public void setProjectionSize(final int width, final int height) {
    this.mainBatch.setProjectionSize(width, height);
    this.updateResolution();
  }

  public int getNativeWidth() {
    return this.mainBatch.getNativeWidth();
  }

  public int getNativeHeight() {
    return this.mainBatch.getNativeHeight();
  }

  public int getRenderWidth() {
    return this.renderWidth;
  }

  public int getRenderHeight() {
    return this.renderHeight;
  }

  public float getRenderAspectRatio() {
    return this.renderAspectRatio;
  }

  public void setProjectionDepth(final float depth) {
    this.mainBatch.setProjectionDepth(depth);
  }

  public void updateProjections() {
    this.mainBatch.updateProjections();
  }

  public Matrix4f getPerspectiveProjection() {
    return this.mainBatch.perspectiveProjection;
  }

  public WindowEvents events() {
    return this.window.events();
  }

  public Window window() {
    return this.window;
  }

  public Camera camera() {
    return this.camera3d;
  }

  /** False if something needs each frame to be exactly what the game drew */
  public boolean canInterpolate() {
    return !this.paused && !this.togglePause && !this.frameAdvance && !this.frameAdvanceSingle && !this.allowMovement;
  }

  /**
   * Draw this tick as several frames, blending from what was drawn last tick. Has to be called every tick, before anything is queued.
   *
   * @param fps the frame rate that the window has been set to in order to fit this many frames into a tick
   */
  public void interpolateTick(final int frames, final int fps) {
    this.interpolator.request(frames, fps);
  }

  /** True if the last frame didn't tick the game, meaning that input hasn't been seen by it yet */
  public boolean isInterpolatedFrame() {
    return this.interpolatedFrame;
  }

  /** The number of the tick being drawn. It changes each time the game ticks while interpolating. */
  public long interpolationTick() {
    return this.interpolator.tick();
  }

  /** True while the current tick is being drawn several times */
  public boolean isInterpolating() {
    return this.interpolator.isRequested();
  }

  /** Marks everything queued by {@code render} as belonging to {@code owner}, blended as {@code mode}. Does nothing special unless this tick is being interpolated. */
  public void renderInterpolated(final Object owner, final InterpolationMode mode, final Runnable render) {
    if(!this.interpolator.isRequested()) {
      render.run();
      return;
    }

    final int mark = this.mainBatch.modelPool.size();
    render.run();
    this.tagInterpolation(mark, owner, mode);
  }

  /** The number of models queued so far, to hand to {@link #tagInterpolation} */
  public int interpolationMark() {
    return this.mainBatch.modelPool.size();
  }

  /** Marks everything queued since {@code mark} as belonging to {@code owner}, blended as {@code mode} */
  public void tagInterpolation(final int mark, final Object owner, final InterpolationMode mode) {
    if(!this.interpolator.isRequested()) {
      return;
    }

    final QueuePool<QueuedModel<?, ?>> pool = this.mainBatch.modelPool;
    for(int i = mark; i < pool.size(); i++) {
      final QueuedModel<?, ?> model = pool.get(i);
      model.interpolationOwner = owner;
      model.interpolationMode = mode;
    }
  }

  /** Lets a body that rewrites its own vertices blend its pose on each in-between frame. Has to be called for each tick that the body is queued. */
  /** Runs once, just before the next batches are rendered, after the in-between frame has been blended. For work that an in-between frame normally makes redundant. */
  public void deferUpload(final Runnable upload) {
    this.deferredUploads.add(upload);
  }

  private void flushDeferredUploads() {
    for(int i = 0; i < this.deferredUploads.size(); i++) {
      this.deferredUploads.get(i).run();
    }

    this.deferredUploads.clear();
  }

  /**
   * Graphics card skinning: makes the skinned shader the first time it is asked for. False (and the body keeps skinning on the CPU) on any backend
   * other than desktop OpenGL, when the card has too few uniforms for the joint palette, or when the shader does not compile or link.
   */
  /** What skinned.vsh must have for card skinning to work */
  private static final java.util.List<String> SKINNING_REQUIRED = java.util.List.of("jointPalette", "modelIndex", "transforms", "transforms2", "lighting");

  public boolean enableSkinning() {
    if(this.skinningTried) {
      return this.skinnedShaderOptions != null;
    }

    this.skinningTried = true;
    Shader<ShaderOptionsStandard> shader = null;

    try {
      if(!(this.api instanceof legend.core.renderer.opengl.GlApi)) {
        LOGGER.info("Graphics card skinning needs desktop OpenGL: using CPU skinning");
        return false;
      }

      final int components = org.lwjgl.opengl.GL11C.glGetInteger(org.lwjgl.opengl.GL20C.GL_MAX_VERTEX_UNIFORM_COMPONENTS);
      final int needed = QueuedModelSkinned.MAX_JOINTS * QueuedModelSkinned.VEC4_PER_JOINT * 4 + 512;

      if(components < needed) {
        LOGGER.warn("Graphics card skinning needs %d vertex uniform components and this card has %d: using CPU skinning", needed, components);
        return false;
      }

      shader = ShaderManager.addShader(SKINNED_SHADER);

      if(!shader.usable()) {
        // The API only logs a compile or link failure and still returns a program: never advertise one, and give its objects back
        LOGGER.warn("Graphics card skinning shader is not usable: using CPU skinning");
        this.discardSkinnedShader(shader);
        return false;
      }

      // A program that links but lacks what card skinning needs (the joint palette above all) would draw wrongly: refuse it. Other shaders may lack uniforms legitimately
      final java.util.List<String> lacking = new java.util.ArrayList<>();

      for(final String required : SKINNING_REQUIRED) {
        if(shader.missingUniforms().contains(required)) {
          lacking.add(required);
        }
      }

      if(!lacking.isEmpty()) {
        LOGGER.warn("Graphics card skinning shader lacks %s: using CPU skinning", lacking);
        this.discardSkinnedShader(shader);
        return false;
      }

      final ShaderOptionsStandard options = shader.makeOptions();

      if(!(options instanceof ShaderOptionsSkinned)) {
        this.discardSkinnedShader(shader);
        return false;
      }

      while(org.lwjgl.opengl.GL11C.glGetError() != org.lwjgl.opengl.GL11C.GL_NO_ERROR) {
        // Errors from creating it are not the game's
      }

      this.skinnedShader = shader;
      this.skinnedShaderOptions = options;
      LOGGER.info("Graphics card skinning is available (%d vertex uniform components)", components);
      return true;
    } catch(final Throwable t) {
      LOGGER.warn("Graphics card skinning is not available, using CPU skinning", t);

      if(shader != null) {
        // It was made and something after that threw: give it back like a refusal does
        this.discardSkinnedShader(shader);
      }

      this.skinnedShader = null;
      this.skinnedShaderOptions = null;
      return false;
    }
  }

  private void discardSkinnedShader(final Shader<ShaderOptionsStandard> shader) {
    try {
      shader.delete();
    } catch(final Throwable t) {
      LOGGER.warn("Could not delete the unusable skinning shader", t);
    }

    ShaderManager.removeShader(SKINNED_SHADER);

    // Errors from the failed build are not the game's
    while(org.lwjgl.opengl.GL11C.glGetError() != org.lwjgl.opengl.GL11C.GL_NO_ERROR) {
      // drain
    }

    this.skinnedShader = null;
    this.skinnedShaderOptions = null;
  }

  public void addPoseBlender(final FrameInterpolator.PoseBlender blender) {
    this.interpolator.addBlender(blender);
  }

  public int getVsyncCount() {
    return this.vsync.value();
  }

  public float getCurrentFps() {
    return this.currentFps;
  }

  public Runnable setRenderCallback(final Runnable renderCallback) {
    final Runnable oldCallback = this.renderCallback;
    this.renderCallback = renderCallback;
    return oldCallback;
  }

  public void delete() {
    ShaderManager.delete();
    Obj.setShouldLog(false);
    Obj.clearObjList(true);
    Obj.setShouldLog(true);
    Texture.setShouldLog(false);
    Texture.clearTextureList(true);
    Texture.setShouldLog(true);
  }

  public static <Options extends ShaderOptions> Shader<Options> loadShader(final String name, final String vsh, final String fsh, final Function<Shader<Options>, Supplier<Options>> options) {
    try {
      return RENDERER.api.makeShader(name, Paths.get("gfx/shaders/" + vsh + ".vsh"), Paths.get("gfx/shaders/" + fsh + ".fsh"), options);
    } catch(final IOException e) {
      throw new RuntimeException(e);
    }
  }

  public static <Options extends ShaderOptions> Shader<Options> loadShader(final String name, final String vsh, final String gsh, final String fsh, final Function<Shader<Options>, Supplier<Options>> options) {
    try {
      return RENDERER.api.makeShader(name, Paths.get("gfx/shaders/" + vsh + ".vsh"), Paths.get("gfx/shaders/" + gsh + ".gsh"), Paths.get("gfx/shaders/" + fsh + ".fsh"), options);
    } catch(final IOException e) {
      throw new RuntimeException(e);
    }
  }

  public Texture getLastFrame() {
    return this.renderTextures[Math.floorMod(this.renderBufferIndex - 1, RENDER_BUFFER_COUNT)];
  }

  /** Submit a task to be run at the start of the next frame */
  public void addTask(final Runnable task) {
    synchronized(this.tasks) {
      this.tasks.push(task);
    }
  }

  public void init() {
    this.camera2d = new BasicCamera(0.0f, 0.0f);
    this.camera3d = new QuaternionCamera(0.0f, 0.0f, 0.0f);
    this.window = PLATFORM.addWindow("Severed Chains " + Version.FULL_VERSION, Config.windowWidth(), Config.windowHeight());
    this.window.events().onClose(PLATFORM::stop);
    this.window.setFpsLimit(60);
    PLATFORM.setInputTickRate(60);

    this.api = this.window.getRenderApi();
    this.api.init();

    this.window.events().onResize(this::onResize);

    this.window.events().onMouseMove(this::onMouseMove);
    this.window.events().onKeyPress(this::onKeyPress);
    this.window.events().onInputActionPressed(this::onInputActionPressed);
    this.window.events().onInputActionReleased(this::onInputActionReleased);

    ShaderManager.addShader(SIMPLE_SHADER);
    ShaderManager.addShader(COPY_SHADER);
    final Shader<ShaderOptionsScreen> screenShader = ShaderManager.addShader(SCREEN_SHADER);
    final ShaderOptionsScreen screenShaderOptions = screenShader.makeOptions();
    this.standardShader = ShaderManager.addShader(STANDARD_SHADER);
    this.standardShaderOptions = this.standardShader.makeOptions();
    this.tmdShader = ShaderManager.addShader(TMD_SHADER);
    this.tmdShaderOptions = this.tmdShader.makeOptions();
    this.battleTmdShader = ShaderManager.addShader(BATTLE_TMD_SHADER);
    this.battleTmdShaderOptions = this.battleTmdShader.makeOptions();

    this.transformsUniform = this.api.makeUniformBuffer((long)this.transformsBuffer.capacity() * Float.BYTES, ShaderUniformBuffer.TRANSFORM);
    this.transforms2Uniform = ShaderManager.addUniformBuffer("transforms2", this.api.makeUniformBuffer((long)this.transforms2Buffer.capacity() * Float.BYTES, ShaderUniformBuffer.TRANSFORM2));
    this.lightUniform = ShaderManager.addUniformBuffer("lighting", this.api.makeUniformBuffer((long)this.lightBuffer.capacity() * Float.BYTES, ShaderUniformBuffer.LIGHTING));
    this.projectionUniform = ShaderManager.addUniformBuffer("projectionInfo", this.api.makeUniformBuffer((long)this.projectionBuffer.capacity() * Float.BYTES, ShaderUniformBuffer.PROJECTION_INFO));
    this.scissorUniform = ShaderManager.addUniformBuffer("scissor", this.api.makeUniformBuffer((long)this.scissorBuffer.capacity() * Float.BYTES, ShaderUniformBuffer.SCISSOR));
    this.clutAnimationUniform = ShaderManager.addUniformBuffer("clutAnimation", this.api.makeUniformBuffer((long)this.clutAnimationBuffer.capacity() * Float.BYTES, ShaderUniformBuffer.CLUT_ANIMATION));

    final Mesh postQuad = this.api.makeMesh("Screen quad", VertexOrder.TRIANGLES, new float[] {
      -1.0f, -1.0f,  0.0f, 0.0f,
       1.0f, -1.0f,  1.0f, 0.0f,
      -1.0f,  1.0f,  0.0f, 1.0f,
       1.0f,  1.0f,  1.0f, 1.0f,
    }, new int[] {
      0, 3, 2,
      0, 1, 3,
    });

    postQuad.attribute(0, 0L, 2, 4);
    postQuad.attribute(1, 2L, 2, 4);

    // Build fullscreen fade quads
    for(final Translucency translucency : Translucency.FOR_RENDERING) {
      final Obj obj = new QuadBuilder("Plain Quad " + translucency)
        .translucency(translucency)
        .size(1.0f, 1.0f)
        .build();
      obj.persistent = true;

      this.plainQuads.put(translucency, obj);
    }

    this.opaqueQuad = new QuadBuilder("Plain Quad Opaque")
      .monochrome(1.0f)
      .size(1.0f, 1.0f)
      .build();
    this.opaqueQuad.persistent = true;

    this.centredQuadOpaque = new QuadBuilder("Centred Quad Opaque")
      .monochrome(1.0f)
      .pos(-0.5f, -0.5f, 0.0f)
      .size(1.0f, 1.0f)
      .build();
    this.centredQuadOpaque.persistent = true;

    this.centredQuadBPlusF = new QuadBuilder("Centred Quad B+F")
      .translucency(Translucency.B_PLUS_F)
      .monochrome(1.0f)
      .pos(-0.5f, -0.5f, 0.0f)
      .size(1.0f, 1.0f)
      .build();
    this.centredQuadBPlusF.persistent = true;

    this.centredQuadBMinusF = new QuadBuilder("Centred Quad B-F")
      .translucency(Translucency.B_MINUS_F)
      .monochrome(1.0f)
      .pos(-0.5f, -0.5f, 0.0f)
      .size(1.0f, 1.0f)
      .build();
    this.centredQuadBMinusF.persistent = true;

    this.lineBox = new LineBuilder("Line Box")
      .pos(-0.5f, -0.5f, 0.0f)
      .pos( 0.5f, -0.5f, 0.0f)
      .pos( 0.5f,  0.5f, 0.0f)
      .pos(-0.5f,  0.5f, 0.0f)
      .closed()
      .build();
    this.lineBox.persistent = true;

    this.lineBoxBPlusF = new LineBuilder("Line Box (B+F)")
      .translucency(Translucency.B_PLUS_F)
      .pos(-0.5f, -0.5f, 0.0f)
      .pos( 0.5f, -0.5f, 0.0f)
      .pos( 0.5f,  0.5f, 0.0f)
      .pos(-0.5f,  0.5f, 0.0f)
      .closed()
      .build();
    this.lineBoxBPlusF.persistent = true;

    this.renderBufferQuad = new QuadBuilder("Render buffer")
      .bpp(Bpp.BITS_24)
      .size(1.0f, 1.0f)
      .uv(0.0f, 1.0f)
      .uvSize(1.0f, -1.0f)
      .build();
    this.renderBufferQuad.persistent = true;

    this.window.events().onDraw(() -> {
      final var measurement = this.frameTiming.begin(RECORD_QUALIFICATION_FRAMES);
      final long drawStartNanos = System.nanoTime();
      BattleProfile.frameStart();

      // Anything that needs to show or step through exactly what the game drew gives up the rest of the tick
      if(this.interpolator.hasPendingFrame() && !this.canInterpolate()) {
        this.interpolator.reset();
        this.endTick();
      }

      this.dropLateFrames();
      this.interpolatedFrame = !this.paused && this.interpolator.hasPendingFrame();
      this.window.setKeepPressed(this.interpolatedFrame);

      // Tasks may change things that are still queued for rendering
      if(!this.interpolatedFrame) {
        synchronized(this.tasks) {
          Runnable task;
          while((task = this.tasks.poll()) != null) {
            task.run();
          }
        }
      }

      if(this.resizeRenderBuffers) {
        this.resizeRenderBuffers = false;
        this.resizeRenderBuffers();
      }

      if(this.frameSkipIndex == 0) {
        this.pre();
      }

      EVENTS.clearStaleRefs();

      if(this.togglePause) {
        this.togglePause = false;
        this.paused = !this.paused;

        if(!this.paused) {
          this.frameAdvanceSingle = false;
          this.frameAdvance = false;
          this.resetBatches();

          // Delete stuff marked for deletion
          Obj.deleteObjects();
          Texture.deleteTextures();

          this.scissorStack.reset();
        } else {
          this.renderFrame();
        }
      }

      if(this.frameAdvanceSingle || this.frameAdvance) {
        // Delete stuff marked for deletion
        Obj.deleteObjects();
        Texture.deleteTextures();

        this.scissorStack.reset();

        this.renderBufferIndex = (this.renderBufferIndex + 1) % RENDER_BUFFER_COUNT;
        this.resetBatches();
        this.renderFrame();

        if(this.frameAdvanceSingle) {
          this.frameAdvanceSingle = false;
        }
      }

      // The in-between frame scheduling below (draw the same queue again blended, apply the blend, restore the camera and the exact values afterwards,
      // drop late frames) is adapted from the renderer of qmqz/Limitless-Dragoon, tag release-1.0 (tip commit a0ce1c3d), AGPL-3.0, which this project is
      // also licensed under; see FrameInterpolator for what was kept and changed.
      if(this.interpolatedFrame) {
        // Same queue as the last tick, blended differently (a test can hold one in-between frame still)
        if(!freezeInterpolation) {
          this.interpolator.nextFrame();
        }
      } else if(!this.paused) {
        if(this.frameSkipIndex == 0) {
          for(int i = 0; i < this.batches.size(); i++) {
            this.batches.get(i).modelPool.ignoreQueues = false;
            this.batches.get(i).orthoPool.ignoreQueues = false;
          }

          this.mainBatch.modelPool.ignoreQueues = false;
          this.mainBatch.orthoPool.ignoreQueues = false;
        } else {
          for(int i = 0; i < this.batches.size(); i++) {
            this.batches.get(i).modelPool.ignoreQueues = true;
            this.batches.get(i).orthoPool.ignoreQueues = true;
          }

          this.mainBatch.modelPool.ignoreQueues = true;
          this.mainBatch.orthoPool.ignoreQueues = true;
        }

        this.renderFrame();
        GameOverlay.drawNotifications();
        GameOverlay.drawFps();

        this.interpolator.setScene(currentEngineState_8004dd04);
        this.interpolator.capture(this.mainBatch, this.batches, this.camera3d, this.window.getFpsLimit());
      } else {
        this.interpolator.reset();
      }

      if(legacyMode == 0) {
        // Gross hack bro
        if(currentEngineState_8004dd04 instanceof final Battle battle && battle._800c6930 != null) {
          this.battleTmdShader.use();
          this.battleTmdShaderOptions.battleColour(battle._800c6930.colour_00);
        }

        this.renderBuffers[this.renderBufferIndex].bind();

        if(this.frameSkipIndex == 0) {
          this.api.clear(true, false, false);

          // Adapted from qmqz/Limitless-Dragoon, tag release-1.0 (tip commit a0ce1c3d), AGPL-3.0 (see above)
          this.interpolator.apply(this.mainBatch, this.camera3d);
          this.flushDeferredUploads();

          // Render batches
          final long profileRender = BattleProfile.start();
          BattleProfile.gpuBegin();
          for(int i = 0; i < this.batches.size(); i++) {
            final RenderBatch batch = this.batches.get(i);
            this.renderBatch(batch);
          }

          this.renderBatch(this.mainBatch);
          BattleProfile.gpuEnd();
          BattleProfile.add(BattleProfile.RENDER, profileRender);

          // Test aid: tells a test which in-between frame (and which blend ratio) was just drawn
          final CompareHook compare = compareHook;
          if(compare != null && this.interpolatedFrame) {
            compare.pass(0, this.renderWidth, this.renderHeight, this.interpolator.ratio());
          }

          // The game reads the camera while ticking, so it must never see a blended one
          this.interpolator.restoreCamera(this.mainBatch, this.camera3d);
        }

        this.api.wireframe(false);

        // set render states
        this.api.disableDepthTest();
        this.api.translucency(null);

        // bind backbuffer
        this.api.unbindFramebuffer();
        this.api.clear(false, true, false);

        // use screen shader
        screenShader.use();

        final boolean enableCrt = CONFIG.getConfig(SHADER_ENABLE_CRT_CONFIG.get());
        screenShaderOptions.enableCrt(enableCrt);

        if(enableCrt) {
          screenShaderOptions.enableCrt(true);
          screenShaderOptions.time((float)this.vsync.exact() / 1000.0f);
          screenShaderOptions.scanlinesOpacity(CONFIG.getConfig(SHADER_SCANLINES_OPACITY_CONFIG.get()));
          screenShaderOptions.grilleOpacity(CONFIG.getConfig(SHADER_GRILLE_OPACITY_CONFIG.get()));
          final PixelateMode pixelateMode = CONFIG.getConfig(SHADER_PIXELATE_CONFIG.get());
          screenShaderOptions.pixelate(pixelateMode != PixelateMode.NONE);

          final float resWidth;
          final float resHeight;
          switch(pixelateMode) {
            case P240 -> {
              resHeight = 240.0f;
              resWidth = resHeight * ((float)this.window.getWidth() / Math.max(1, this.window.getHeight()));
            }
            case P480 -> {
              resHeight = 480.0f;
              resWidth = resHeight * ((float)this.window.getWidth() / Math.max(1, this.window.getHeight()));
            }
            case P720 -> {
              resHeight = 720.0f;
              resWidth = resHeight * ((float)this.window.getWidth() / Math.max(1, this.window.getHeight()));
            }
            case NATIVE_1_4 -> {
              resWidth = this.window.getWidth() / 4.0f;
              resHeight = this.window.getHeight() / 4.0f;
            }
            case NATIVE_1_3 -> {
              resWidth = this.window.getWidth() / 3.0f;
              resHeight = this.window.getHeight() / 3.0f;
            }
            case NATIVE_1_2 -> {
              resWidth = this.window.getWidth() / 2.0f;
              resHeight = this.window.getHeight() / 2.0f;
            }
            default -> {
              resWidth = this.window.getWidth() / 2.0f;
              resHeight = this.window.getHeight() / 1.5f;
            }
          }
          screenShaderOptions.resolution(resWidth, resHeight);
          screenShaderOptions.roll(CONFIG.getConfig(SHADER_ROLL_CONFIG.get()));
          screenShaderOptions.rollSpeed(CONFIG.getConfig(SHADER_ROLL_SPEED_CONFIG.get()));
          screenShaderOptions.rollSize(CONFIG.getConfig(SHADER_ROLL_SIZE_CONFIG.get()));
          screenShaderOptions.rollVariation(CONFIG.getConfig(SHADER_ROLL_VARIATION_CONFIG.get()));
          screenShaderOptions.distortionIntensity(CONFIG.getConfig(SHADER_ROLL_INTENSITY_CONFIG.get()) / 10.0f);
          screenShaderOptions.noiseOpacity(CONFIG.getConfig(SHADER_NOISE_OPACITY_CONFIG.get()));
          screenShaderOptions.noiseSpeed(CONFIG.getConfig(SHADER_NOISE_SPEED_CONFIG.get()));
          screenShaderOptions.staticIntensity(CONFIG.getConfig(SHADER_STATIC_INTENSITY_CONFIG.get()) / 10.0f);
          screenShaderOptions.aberration(CONFIG.getConfig(SHADER_ABERRATION_CONFIG.get()) / 10.0f);
          screenShaderOptions.brightness(CONFIG.getConfig(SHADER_BRIGHTNESS_CONFIG.get()));
          screenShaderOptions.discolour(CONFIG.getConfig(SHADER_DISCOLOUR_CONFIG.get()));
          screenShaderOptions.warpAmount(CONFIG.getConfig(SHADER_EDGE_WARP_CONFIG.get()));
          screenShaderOptions.vignetteIntensity(CONFIG.getConfig(SHADER_VIGNETTE_INTENSITY_CONFIG.get()));
          screenShaderOptions.vignetteOpacity(CONFIG.getConfig(SHADER_VIGNETTE_OPACITY_CONFIG.get()));
          screenShaderOptions.bloomIntensity(CONFIG.getConfig(SHADER_BLOOM_INTENSITY_CONFIG.get()));
          screenShaderOptions.bloomThreshold(CONFIG.getConfig(SHADER_BLOOM_THRESHOLD_CONFIG.get()));
          screenShaderOptions.bloomRadius(CONFIG.getConfig(SHADER_BLOOM_RADIUS_CONFIG.get()));
          if(this.turnOrderMod == null && !this.turnOrderModSearched && currentEngineState_8004dd04 instanceof legend.game.combat.Battle) {
            this.turnOrderModSearched = true;
            for(final var container : MODS.getLoadedMods()) {
              if(container.mod instanceof TurnOrderMod) {
                this.turnOrderMod = (TurnOrderMod)container.mod;
                break;
              }
            }
          }

          if(this.turnOrderMod != null && this.turnOrderMod.isVisible() && currentEngineState_8004dd04 instanceof final legend.game.combat.Battle battle && !battle.isBattleDisabled() && CONFIG.getConfig(legend.turnorder.TurnOrderConfigs.SHOW_TURN_ORDER.get())) {
            final float xOffset = this.getWidescreenOrthoOffsetX();
            final float minX = 3.5f / (320.0f + xOffset);
            final float maxX = (3.5f + this.turnOrderMod.getCurrentWidth()) / (320.0f + xOffset);
            final float minY = (240.0f - 4.0f - this.turnOrderMod.getCurrentHeight()) / 240.0f;
            final float maxY = (240.0f - 4.0f) / 240.0f;
            screenShaderOptions.turnOrderBounds(minX, minY, maxX, maxY);
          } else {
            screenShaderOptions.turnOrderBounds(0.0f, 0.0f, 0.0f, 0.0f);
          }
        }

        // draw final screen quad
        this.api.viewport(0, 0, this.window.getWidth(), this.window.getHeight());
        this.renderTextures[this.renderBufferIndex].use();
        postQuad.draw();

        // If we don't unbind the framebuffer textures, window resizing will crash since it has to resize the framebuffer
        this.api.unbindTexture();
      }

      // If we're paused, don't reset the pool so that we keep rendering the same scene over and over again
      if(!this.paused) {
        // If there are more frames to render for this tick, everything that was queued has to stay around, and the render buffer doesn't change
        // either, both because what's queued may be using the other one as a texture and so that getLastFrame always returns a finished tick.
        if(!this.interpolator.hasPendingFrame()) {
          this.endTick();

          if(this.frameSkip) {
            if(this.frameSkipIndex == Config.getGameSpeedMultiplier() - 1) {
              this.renderBufferIndex = (this.renderBufferIndex + 1) % RENDER_BUFFER_COUNT;
            }

            this.frameSkipIndex = (this.frameSkipIndex + 1) % Config.getGameSpeedMultiplier();
          } else {
            this.renderBufferIndex = (this.renderBufferIndex + 1) % RENDER_BUFFER_COUNT;
            this.frameSkipIndex = 0;
          }
        }

        BattleProfile.frameEnd(!this.interpolatedFrame, drawStartNanos);

        if(SmoothBattleTelemetry.ON) {
          SmoothBattleTelemetry.frame(!this.interpolatedFrame, this.interpolator.tick(), this.interpolator.frameIndex(), this.interpolator.frames(), drawStartNanos);
        }

        final long frameTime = System.nanoTime() - this.lastFrame;
        this.lastFrame = System.nanoTime();
        this.vsync.drawn(this.syncsPerFrame());

        final int fpsLimit = Math.max(1, Math.min(this.frameTimes.length, RENDERER.window().getFpsLimit() / Config.getGameSpeedMultiplier()));
        this.frameTimes[this.fpsIndex] = frameTime;
        this.fpsIndex = (this.fpsIndex + 1) % fpsLimit;

        if(this.fpsIndex == 0) {
          long avg = 0L;
          for(int i = 0; i < fpsLimit; i++) {
            avg += this.frameTimes[i];
          }

          this.currentFps = 1_000_000_000.0f * fpsLimit / avg;

          if(!Version.isRelease()) {
            RENDERER.window().setTitle("Severed Chains %s - FPS: %.2f/%d scale: %.2f res: %dx%d".formatted(Version.FULL_VERSION, this.currentFps, fpsLimit, RENDERER.getRenderHeight() / 240.0f, this.getNativeWidth(), this.getNativeHeight()));
          }
        }
      }

      if(this.reloadShaders) {
        this.reloadShaders = false;
        LOGGER.info("Reloading shaders");

        try {
          ShaderManager.reload();
        } catch(final IOException e) {
          LOGGER.error("Failed to reload shaders", e);
        }
      }

      this.handleMovement();
      this.frameTiming.commit(measurement);
    });
  }

  /**
   * If we can't render fast enough, drop in-between frames instead of slowing down the game.
   * <p>
   * Adapted from qmqz/Limitless-Dragoon, tag release-1.0 (tip commit a0ce1c3d), AGPL-3.0, which this project is also licensed under.
   */
  private void dropLateFrames() {
    if(!this.paused && this.vsync.dropLate(this.interpolator, this.window::skipLateFrame, this.syncsPerFrame())) {
      // That was the rest of the tick, so this draw starts the next one
      this.endTick();
    }
  }

  /** How many vertical syncs one drawn frame is worth */
  private double syncsPerFrame() {
    return 60.0d * Config.getGameSpeedMultiplier() / this.window.getFpsLimit();
  }

  /** Throws away everything that was queued by the last tick once it's been rendered */
  private void endTick() {
    if(this.frameSkipIndex == 0) {
      this.resetBatches();

      // Delete stuff marked for deletion
      Obj.deleteObjects();
      Texture.deleteTextures();

      this.scissorStack.reset();
    }
  }

  private void renderFrame() {
    // Reset CLUT animations
    this.clutAnimationBufferIndex = 0;

    // Run game callback
    final long profileTick = BattleProfile.start();
    this.renderCallback.run();
    BattleProfile.add(BattleProfile.TICK, profileTick);

    // Upload CLUT animations
    this.clutAnimationBuffer.put(this.clutAnimationBufferIndex, -1);
    this.clutAnimationUniform.set(this.clutAnimationBuffer);
  }

  private void renderBatch(final RenderBatch batch) {
    if(batch.needsSorting) {
      this.sortPerspectivePool(batch.modelPool);
      this.sortOrthoPool(batch.orthoPool);
      batch.needsSorting = false;
    }

    this.api.initBatch(batch);
    this.api.clear(false, true, false);

    this.api.wireframe(this.wireframeMode);
    this.setProjectionMode(batch, ProjectionMode._3D);
    this.renderPool(batch.modelPool, true);

    this.api.wireframe(false);
    this.setProjectionMode(batch, ProjectionMode._2D);
    this.renderPool(batch.orthoPool, false);

    this.api.wireframe(this.wireframeMode);
    this.setProjectionMode(batch, ProjectionMode._3D);
    this.renderPoolTranslucent(batch.modelPool);

    this.api.wireframe(false);
    this.setProjectionMode(batch, ProjectionMode._2D);
    this.renderPoolTranslucent(batch.orthoPool);
  }

  private void renderPool(final QueuePool<QueuedModel<?, ?>> pool, final boolean backFaceCulling) {
    if(pool.isEmpty()) {
      return;
    }

    this.api.translucency(null);
    this.api.backfaceCulling(backFaceCulling);

    for(int i = 0; i < pool.size(); i++) {
      final int modelIndex = i & 0x7f;

      // Load the next 128 model transforms into the buffers
      if(modelIndex == 0) {
        for(int storeIndex = 0; storeIndex < Math.min(128, pool.size() - i); storeIndex++) {
          pool.get(i + storeIndex).storeTransforms(storeIndex, this.transforms2Buffer);
        }

        this.transforms2Uniform.set(this.transforms2Buffer);
        this.lightUniform.set(this.lightBuffer);
      }

      final QueuedModel<?, ?> entry = pool.get(i);
      entry.useShader(modelIndex, 1);
      this.api.enableDepthTest(entry.opaqueDepthComparator);

      this.api.scissor(entry, this.scissorBuffer, this.scissorUniform);

      for(int layer = 0; layer < entry.getLayers(); layer++) {
        if(entry.shouldRender(null, layer)) {
          if(backFaceCulling) {
            this.api.backfaceCulling(entry.obj.useBackfaceCulling());
          }

          RenderEngineHooks.drawOpaque(entry, layer);
        }

        // First pass of translucency rendering - renders opaque pixels with translucency bit not set for translucent primitives (note: does not apply to 24bpp textures)
        if(entry.hasTranslucency(layer)) {
          for(int translucencyIndex = 0; translucencyIndex < Translucency.FOR_RENDERING.length; translucencyIndex++) {
            final Translucency translucency = Translucency.FOR_RENDERING[translucencyIndex];

            if(entry.shouldRender(translucency, layer)) {
              this.api.backfaceCulling(false);
              entry.useTexture();
              entry.render(translucency, layer);
            }
          }
        }
      }
    }
  }

  private void renderPoolTranslucent(final QueuePool<QueuedModel<?, ?>> pool) {
    if(pool.isEmpty()) {
      return;
    }

    this.api.backfaceCulling(false);

    for(int i = 0; i < pool.size(); i++) {
      final int modelIndex = i & 0x7f;

      // Load the next 128 model transforms into the buffers
      if(modelIndex == 0) {
        for(int storeIndex = 0; storeIndex < Math.min(128, pool.size() - i); storeIndex++) {
          pool.get(i + storeIndex).storeTransforms(storeIndex, this.transforms2Buffer);
        }

        this.transforms2Uniform.set(this.transforms2Buffer);
        this.lightUniform.set(this.lightBuffer);
      }

      final QueuedModel<?, ?> entry = pool.get(i);

      if(entry.hasTranslucency()) {
        entry.useShader(modelIndex, 2);
        this.api.enableDepthTest(entry.translucentDepthComparator);
        this.api.scissor(entry, this.scissorBuffer, this.scissorUniform);
        entry.useTexture();

        for(int layer = 0; layer < entry.getLayers(); layer++) {
          if(entry.shouldRender(Translucency.HALF_B_PLUS_HALF_F, layer)) {
            this.api.translucency(Translucency.HALF_B_PLUS_HALF_F);
            entry.render(Translucency.HALF_B_PLUS_HALF_F, layer);
          }

          if(entry.shouldRender(Translucency.B_PLUS_F, layer)) {
            this.api.translucency(Translucency.B_PLUS_F);
            entry.render(Translucency.B_PLUS_F, layer);
          }

          if(entry.shouldRender(Translucency.B_MINUS_F, layer)) {
            this.api.translucency(Translucency.B_MINUS_F);
            entry.render(Translucency.B_MINUS_F, layer);
          }

          if(entry.shouldRender(Translucency.B_PLUS_QUARTER_F, layer)) {
            this.api.translucency(Translucency.B_PLUS_F);
            entry.render(Translucency.B_PLUS_QUARTER_F, layer);
          }
        }
      }
    }
  }

  public void addClutAnimation(final int originalX, final int originalY, final int replacementX, final int replacementY) {
    this.clutAnimationBuffer.put(this.clutAnimationBufferIndex++, originalX);
    this.clutAnimationBuffer.put(this.clutAnimationBufferIndex++, originalY);
    this.clutAnimationBuffer.put(this.clutAnimationBufferIndex++, replacementX);
    this.clutAnimationBuffer.put(this.clutAnimationBufferIndex++, replacementY);
  }

  /** Duplicates the passed in texture into a new texture. New texture must be deleted by the caller. Can only be called on the render thread. */
  public Texture copyTexture(final String copyName, final Texture texture) {
    final String name = "Texture copier " + texture.name + " -> " + copyName;
    final Texture copy = Texture.copyAttributesFrom(copyName, texture);
    final FrameBuffer buffer = FrameBuffer.create(name, builder -> builder.attachment(FrameBufferAttachmentType.COLOUR, copy));
    final Shader<CopyShaderOptions> shader = ShaderManager.getShader(COPY_SHADER);
    final CopyShaderOptions options = shader.makeOptions();

    final int w = texture.width;
    final int h = texture.height;

    this.api.translucency(null);
    this.api.backfaceCulling(false);
    this.api.disableDepthTest();

    buffer.bind();
    texture.use();

    this.api.viewport(0, 0, w, h);
    options.projection.ortho2DLH(0.0f, w, 0.0f, h);
    shader.use();
    options.apply();

    final Mesh mesh = this.api.makeMesh(name, VertexOrder.TRIANGLE_STRIP, new float[] {
      0, 0, 0, 0,
      0, h, 0, 1,
      w, 0, 1, 0,
      w, h, 1, 1,
    }, 4);
    mesh.attribute(0, 0L, 2, 4);
    mesh.attribute(1, 2L, 2, 4);
    mesh.draw();
    mesh.delete();
    buffer.delete();

    return copy;
  }

  private void handleMovement() {
    if(this.movingLeft) {
      this.camera3d.strafe(-MOVE_SPEED * 200);
      this.camera3d.getView().get3x3(worldToScreenMatrix_800c3548);
      this.camera3d.getView().getTranslation(worldToScreenMatrix_800c3548.transfer);
    }

    if(this.movingRight) {
      this.camera3d.strafe(MOVE_SPEED * 200);
      this.camera3d.getView().get3x3(worldToScreenMatrix_800c3548);
      this.camera3d.getView().getTranslation(worldToScreenMatrix_800c3548.transfer);
    }

    if(this.movingForward) {
      this.camera3d.move(-MOVE_SPEED * 200);
      this.camera3d.getView().get3x3(worldToScreenMatrix_800c3548);
      this.camera3d.getView().getTranslation(worldToScreenMatrix_800c3548.transfer);
    }

    if(this.movingBackward) {
      this.camera3d.move(MOVE_SPEED * 200);
      this.camera3d.getView().get3x3(worldToScreenMatrix_800c3548);
      this.camera3d.getView().getTranslation(worldToScreenMatrix_800c3548.transfer);
    }

    if(this.movingUp) {
      this.camera3d.jump(-MOVE_SPEED * 200);
      this.camera3d.getView().get3x3(worldToScreenMatrix_800c3548);
      this.camera3d.getView().getTranslation(worldToScreenMatrix_800c3548.transfer);
    }

    if(this.movingDown) {
      this.camera3d.jump(MOVE_SPEED * 200);
      this.camera3d.getView().get3x3(worldToScreenMatrix_800c3548);
      this.camera3d.getView().getTranslation(worldToScreenMatrix_800c3548.transfer);
    }
  }

  /**
   * @param transforms Matrix used for transforms, contents will be overwritten
   */
  public QueuedModelStandard queueLine(final Matrix4f transforms, final float z, final Vector2f p0, final Vector2f p1) {
    return this.queueLine(this.opaqueQuad, transforms, z, p0, p1);
  }

  /**
   * @param transforms Matrix used for transforms, contents will be overwritten
   */
  public QueuedModelStandard queueLine(final Obj obj, final Matrix4f transforms, final float z, final Vector2f p0, final Vector2f p1) {
    final float dx = p0.x - p1.x;
    final float dy = p0.y - p1.y;
    final float angle = MathHelper.HALF_PI + MathHelper.atan2(dy, dx);
    final float length = (float)Math.sqrt(dx * dx + dy * dy);

    transforms.translation(p0.x + this.mainBatch.widescreenOrthoOffsetX, p0.y, z);
    transforms.rotateZ(angle);
    transforms.scale(1.0f, length, 1.0f);
    return this.queueOrthoModel(obj, transforms, QueuedModelStandard.class);
  }

  public void setProjectionMode(final ProjectionMode projectionMode) {
    this.setProjectionMode(this.mainBatch, projectionMode);
  }

  public void setProjectionMode(final RenderBatch batch, final ProjectionMode projectionMode) {
    final boolean highQualityProjection = batch.renderMode == EngineState.RenderMode.PERSPECTIVE;

    // znear
    this.projectionBuffer.put(0, 0.0f);

    // zfar
    this.projectionBuffer.put(1, GTE.getProjectionPlaneDistance());

    // zdiff
    if(highQualityProjection) {
      this.projectionBuffer.put(2, 1.0f / 1000000.0f);
    } else {
      this.projectionBuffer.put(2, 1.0f / GTE.getProjectionPlaneDistance());
    }

    switch(projectionMode) {
      case _2D -> {
        this.api.backfaceCulling(false);
        this.setTransforms(this.camera2d, batch.orthographicProjection);
        this.projectionBuffer.put(3, 0.0f); // Projection mode: ortho
      }

      case _3D -> {
        this.api.backfaceCulling(true);
        this.setTransforms(this.camera3d, batch.perspectiveProjection);

        if(highQualityProjection) {
          this.projectionBuffer.put(3, 2.0f); // projection mode: high quality perspective
        } else {
          this.projectionBuffer.put(3, 1.0f); // projection mode: PS1 perspective
        }
      }
    }

    this.projectionUniform.set(this.projectionBuffer);
  }

  private void setTransforms(final Camera camera, final Matrix4f projection) {
    camera.get(this.transformsBuffer);
    projection.get(16, this.transformsBuffer);
    this.transformsUniform.set(this.transformsBuffer);
  }

  private final Comparator<QueuedModel<?, ?>> perspectiveTranslucencySorter = Comparator.comparingDouble((QueuedModel<?, ?> model) -> model.modelView.m32() + model.screenspaceOffset.z).reversed().thenComparingInt(model -> model.sequence);

  private final Comparator<QueuedModel<?, ?>> orthoTranslucencySorter = (a, b) -> {
    final float depthA = a.transforms.m32() + a.screenspaceOffset.z;
    final float depthB = b.transforms.m32() + b.screenspaceOffset.z;

    final int depthComparison = Float.compare(depthB, depthA);

    if(depthComparison == 0) {
      return Integer.compare(b.sequence, a.sequence);
    }

    return depthComparison;
  };

  private void sortPerspectivePool(final QueuePool<QueuedModel<?, ?>> pool) {
    // Cache modelview for sorting
    for(int i = 0; i < pool.size(); i++) {
      final QueuedModel<?, ?> model = pool.get(i);
      this.camera3d.getView().mul(model.transforms, model.modelView);
    }

    pool.sort(this.perspectiveTranslucencySorter);
  }

  private void sortOrthoPool(final QueuePool<QueuedModel<?, ?>> pool) {
    pool.sort(this.orthoTranslucencySorter);
  }

  public <T extends QueuedModel<?, ?>> T queueModel(final Obj obj, final Class<T> type) {
    return this.mainBatch.queueModel(obj, type);
  }

  public <T extends QueuedModel<?, ?>> T queueModel(final Obj obj, final MV mv, final Class<T> type) {
    return this.mainBatch.queueModel(obj, mv, type);
  }

  public <T extends QueuedModel<?, ?> & LitModel> T queueModel(final Obj obj, final MV mv, final MV lightMv, final Class<T> type) {
    return this.mainBatch.queueModel(obj, mv, lightMv, type);
  }

  public <T extends QueuedModel<?, ?>> T queueModel(final Obj obj, final Matrix4f mv, final Class<T> type) {
    return this.mainBatch.queueModel(obj, mv, type);
  }

  public <T extends QueuedModel<?, ?> & LitModel> T queueModel(final Obj obj, final Matrix4f mv, final MV lightMv, final Class<T> type) {
    return this.mainBatch.queueModel(obj, mv, lightMv, type);
  }

  public <T extends QueuedModel<?, ?>> T queueOrthoModel(final Obj obj, final Class<T> type) {
    return this.mainBatch.queueOrthoModel(obj, type);
  }

  public <T extends QueuedModel<?, ?>> T queueOrthoModel(final Obj obj, final MV mv, final Class<T> type) {
    return this.mainBatch.queueOrthoModel(obj, mv, type);
  }

  /** NOTE: you have to add widescreenOrthoOffsetX yourself */
  public <T extends QueuedModel<?, ?>> T queueOrthoModel(final Obj obj, final Matrix4f transforms, final Class<T> type) {
    return this.mainBatch.queueOrthoModel(obj, transforms, type);
  }

  private void pre() {
    if(this.mainBatch.renderMode == EngineState.RenderMode.LEGACY && CONFIG.getConfig(LEGACY_WIDESCREEN_MODE_CONFIG.get()) == SubmapWidescreenMode.FORCED_4_3) {
      final float expectedAspect = (float)this.mainBatch.nativeWidth / this.mainBatch.nativeHeight;
      final int expectedHeight = this.renderHeight;
      final int expectedWidth = Math.round(expectedHeight * expectedAspect);
      final int offset = (this.renderWidth - expectedWidth) / 2;

      this.api.viewport(offset, 0, expectedWidth, expectedHeight);
    } else {
      this.api.viewport(0, 0, this.renderWidth, this.renderHeight);
    }

    // Update global transforms (default to 3D)
    this.setProjectionMode(ProjectionMode._3D);

    // Render scene
    this.api.clear(true, true, false);
  }

  public void run() {
    this.window.show();

    this.lastFrame = System.nanoTime();

    try {
      PLATFORM.run();
    } catch(final Throwable t) {
      this.window.close();
      throw t;
    } finally {
      LOGGER.info("Shutting down...");

      try {
        Config.save();
      } catch(final IOException e) {
        System.err.println("Failed to save config");
      }
    }
  }

  public void updateResolution() {
    this.onResize(this.window, this.window.getWidth(), this.window.getHeight());
  }

  private void onResize(final Window window, final int width, final int height) {
    if(width == 0 && height == 0) {
      return;
    }

    LOGGER.info("Resizing window to %dx%d", width, height);

    final Resolution res = CONFIG.getConfig(RESOLUTION_CONFIG.get());
    if(res == Resolution.NATIVE) {
      this.renderWidth = (int)(width * (this.mainBatch.nativeWidth / 320.0f));
      this.renderHeight = height;
    } else {
      this.renderWidth = (int)((float)res.verticalResolution / height * width * (this.mainBatch.nativeWidth / 320.0f));
      this.renderHeight = res.verticalResolution;
    }

    this.renderAspectRatio = (float)this.renderWidth / (float)this.renderHeight;

    // Force the internal resolution to an even multiple of 240 to fix lines in the UI
    this.renderHeight = MathHelper.nextMultiple(this.renderHeight, 240);
    this.renderWidth = (int)(this.renderHeight * this.renderAspectRatio);

    this.api.resize(this.renderWidth, this.renderHeight);

    // Projections
    this.updateProjections();

    this.resizeRenderBuffers = true;
  }

  private void resizeRenderBuffers() {
    for(int i = 0; i < this.batches.size(); i++) {
      this.batches.get(i).updateProjections();
    }

    // Textures
    for(int i = 0; i < this.renderTextures.length; i++) {
      if(this.renderTextures[i] != null) {
        this.renderTextures[i].delete();
      }

      this.renderTextures[i] = Texture.create("Render buffer " + i, builder -> {
        builder.size(this.renderWidth, this.renderHeight);
        builder.internalFormat(TextureInternalFormat.RGBA_8);
        builder.dataFormat(TextureDataFormat.RGBA);
        builder.dataType(TextureDataType.UBYTE);
        builder.minFilter(true);
      });
      this.renderTextures[i].persistent = true;
    }

    if(this.depthTexture != null) {
      this.depthTexture.delete();
    }

    this.depthTexture = Texture.create("Depth buffer", builder -> {
      builder.size(this.renderWidth, this.renderHeight);
      builder.internalFormat(TextureInternalFormat.DEPTH_COMPONENT);
      builder.dataFormat(TextureDataFormat.DEPTH_COMPONENT);
      builder.dataType(TextureDataType.FLOAT);
    });
    this.depthTexture.persistent = true;

    // Render buffers
    for(int i = 0; i < this.renderBuffers.length; i++) {
      if(this.renderBuffers[i] != null) {
        this.renderBuffers[i].delete();
      }

      final int finalI = i;
      this.renderBuffers[i] = FrameBuffer.create("Render buffer " + i, builder -> {
        builder.attachment(FrameBufferAttachmentType.COLOUR, this.renderTextures[finalI]);
        builder.attachment(FrameBufferAttachmentType.DEPTH, this.depthTexture);
      });
    }
  }

  private void onMouseMove(final Window window, final double x, final double y) {
    if(this.allowMovement) {
      this.yaw += x * MOUSE_SPEED;
      this.pitch -= y * MOUSE_SPEED;

      this.pitch = Math.clamp(this.pitch, -PI / 2, PI / 2);

      this.camera3d.look(-this.yaw, -this.pitch);
      this.camera3d.getView().get3x3(worldToScreenMatrix_800c3548);
      this.camera3d.getView().getTranslation(worldToScreenMatrix_800c3548.transfer);
    }
  }

  private void onKeyPress(final Window window, final InputKey key, final InputKey scancode, final Set<InputMod> mods, final boolean repeat) {
    if(!Version.isRelease() && !this.allowMovement) {
      if(key == InputKey.TAB) {
        if(mods.contains(InputMod.SHIFT)) {
          legacyMode = Math.floorMod(legacyMode - 1, 3);
        } else {
          legacyMode = (legacyMode + 1) % 3;
        }

        this.updateProjections();

        switch(legacyMode) {
          case 0 -> GameOverlay.addNotification(3, new RawText("Switched to OpenGL rendering"));
          case 1 -> GameOverlay.addNotification(3, new RawText("Switched to legacy rendering"));
          case 2 -> GameOverlay.addNotification(3, new RawText("Switched to VRAM rendering"));
        }
      } else if(key == InputKey.F4 && mods.contains(InputMod.CTRL) && mods.contains(InputMod.SHIFT)) {
        throw new RuntimeException("Can't say I didn't warn you");
      }
    }
  }

  private void onInputActionPressed(final Window window, final InputAction action, final boolean repeat) {
    if(repeat) {
      return;
    }

    if(action == INPUT_ACTION_FREECAM_TOGGLE.get()) {
      this.allowMovement = !this.allowMovement;
      LOGGER.info("Allow movement: %b", this.allowMovement);

      if(this.allowMovement) {
        this.window.disableCursor();
      } else if(CONFIG.getConfig(DISABLE_MOUSE_INPUT_CONFIG.get()) && PLATFORM.hasGamepad()) {
        this.window.hideCursor();
      } else {
        this.window.showCursor();
      }

      return;
    }

    if(this.allowMovement) {
      if(action == INPUT_ACTION_FREECAM_FORWARD.get()) {
        this.movingForward = true;
      } else if(action == INPUT_ACTION_FREECAM_BACKWARD.get()) {
        this.movingBackward = true;
      } else if(action == INPUT_ACTION_FREECAM_LEFT.get()) {
        this.movingLeft = true;
      } else if(action == INPUT_ACTION_FREECAM_RIGHT.get()) {
        this.movingRight = true;
      } else if(action == INPUT_ACTION_FREECAM_UP.get()) {
        this.movingUp = true;
      } else if(action == INPUT_ACTION_FREECAM_DOWN.get()) {
        this.movingDown = true;
      }

      return;
    }

    if(action == INPUT_ACTION_DEBUG_OPEN_DEBUGGER.get()) {
      if(!Debugger.isRunning()) {
        try {
          Platform.setImplicitExit(false);
          new Thread(() -> Application.launch(Debugger.class)).start();
        } catch(final Exception e) {
          LOGGER.info("Failed to start debugger", e);
        }
      } else {
        Platform.runLater(Debugger::show);
      }
    } else if(action == INPUT_ACTION_GENERAL_TOGGLE_FULLSCREEN.get()) {
      Config.switchFullScreen();
    } else if(action == INPUT_ACTION_GENERAL_SPEED_UP.get()) {
      Config.setGameSpeedMultiplier(Math.min(Config.getGameSpeedMultiplier() + 1, 16));
      Config.setLoadedGameSpeedMultiplier(Config.getGameSpeedMultiplier());
    } else if(action == INPUT_ACTION_GENERAL_SLOW_DOWN.get()) {
      Config.setGameSpeedMultiplier(Math.max(Config.getGameSpeedMultiplier() - 1, 1));
      Config.setLoadedGameSpeedMultiplier(Config.getGameSpeedMultiplier());
    } else if(action == INPUT_ACTION_GENERAL_TOGGLE_SPEED.get()) {
      if(Config.getGameSpeedMultiplier() == 1) {
        Config.setGameSpeedMultiplier(Config.getLoadedGameSpeedMultiplier());
      } else {
        Config.setGameSpeedMultiplier(1);
      }
    } else if(action == INPUT_ACTION_GENERAL_TURBO.get()) {
      Config.setGameSpeedMultiplier(3);
    } else if(action == INPUT_ACTION_DEBUG_PAUSE.get()) {
      this.togglePause = !this.togglePause;
    } else if(action == INPUT_ACTION_DEBUG_FRAME_ADVANCE.get()) {
      if(this.paused) {
        this.frameAdvanceSingle = true;
      }
    } else if(action == INPUT_ACTION_DEBUG_FRAME_ADVANCE_HOLD.get()) {
      if(this.paused) {
        this.frameAdvance = true;
      }
    } else if(action == INPUT_ACTION_DEBUG_TOGGLE_WIREFRAME.get()) {
      this.wireframeMode = !this.wireframeMode;
    } else if(action == INPUT_ACTION_DEBUG_RELOAD_SHADERS.get()) {
      this.reloadShaders = true;
    }
  }

  private void onInputActionReleased(final Window window, final InputAction action) {
    if(this.allowMovement) {
      if(action == INPUT_ACTION_FREECAM_FORWARD.get()) {
        this.movingForward = false;
      } else if(action == INPUT_ACTION_FREECAM_BACKWARD.get()) {
        this.movingBackward = false;
      } else if(action == INPUT_ACTION_FREECAM_LEFT.get()) {
        this.movingLeft = false;
      } else if(action == INPUT_ACTION_FREECAM_RIGHT.get()) {
        this.movingRight = false;
      } else if(action == INPUT_ACTION_FREECAM_UP.get()) {
        this.movingUp = false;
      } else if(action == INPUT_ACTION_FREECAM_DOWN.get()) {
        this.movingDown = false;
      }

      return;
    }

    if(action == INPUT_ACTION_DEBUG_FRAME_ADVANCE_HOLD.get()) {
      this.frameAdvance = false;
    } else if(action == INPUT_ACTION_GENERAL_TURBO.get()) {
      Config.setGameSpeedMultiplier(1);
    }
  }

  @ScriptDescription("Returns a .12 aspect ratio multiplier for adjusting widths for widescreen")
  @ScriptParam(direction = ScriptParam.Direction.OUT, type = ScriptParam.Type.INT, name = "multiplier", description = "The width multiplier (.12)")
  public static FlowControl scriptGetRenderAspectMultiplier(final RunningScript<?> script) {
    script.params_20[0].set((int)(RENDERER.getRenderAspectRatio() / RENDERER.getNativeAspectRatio() * 0x1000));
    return FlowControl.CONTINUE;
  }

  public void setFrameSkipOption(final boolean frameSkip) {
    this.frameSkip = frameSkip;
  }
}
