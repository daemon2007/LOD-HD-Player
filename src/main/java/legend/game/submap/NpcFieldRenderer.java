package legend.game.submap;

import legend.core.gte.MV;
import legend.core.renderer.BufferUsage;
import legend.core.renderer.Mesh;
import legend.core.renderer.MeshObj;
import legend.core.renderer.Obj;
import legend.core.renderer.QueuedModelTmd;
import legend.core.renderer.Texture;
import legend.core.renderer.VertexOrder;
import legend.game.combat.trellis.HdLighting;
import legend.game.npc.NpcRule;
import legend.game.npc.UserNpcReplacement;
import legend.game.submap.fieldparty.FieldPartyRigSkin;
import legend.game.types.Model124;
import legend.game.types.TmdAnimationFile;
import org.apache.logging.log4j.LogManager;

import java.io.IOException;
import java.util.HashMap;
import java.util.IdentityHashMap;
import java.util.Map;

import static legend.core.GameEngine.*;
import static legend.game.Graphics.GsGetLw;

/** Scene-local resources. Native scripts retain ownership of movement, visibility and shadows. */
final class NpcFieldRenderer {
  private final Map<String, NpcFieldBinding> assets = new HashMap<>();
  private final Map<SubmapObject210, Instance> instances = new IdentityHashMap<>();
  private final Map<SubmapObject210, NpcRule> rejected = new IdentityHashMap<>();
  private final Runnable close = this::close;

  void render(final RetailSubmap scene, final SubmapObject210 actor, final Runnable nativePass) {
    final var model = actor.model_00;
    final var target = scene.npcTarget(actor, false, false);
    final var rule = UserNpcReplacement.winner(target);
    if(rule == null) this.remove(actor);
    if(rule == null || rule.equals(this.rejected.get(actor))) {
      nativePass.run();
      return;
    }
    final Instance instance;
    try {
      final var source = scene.objects.get(actor.sobjIndex_12e);
      final var existing = this.instances.get(actor);
      if(existing != null && existing.source == source && rule.equals(existing.rule) && existing.draw.failed()) {
        this.remove(actor);
        this.rejected.put(actor, rule);
        instance = null;
      } else if(existing == null || !rule.equals(existing.rule) || existing.source != source) {
        this.remove(actor);
        var asset = this.assets.get(rule.packageSha());
        if(asset == null) {
          asset = new NpcFieldBinding(UserNpcReplacement.load(rule));
        }
        instance = new Instance(rule, source, actor.sobjIndex_12e, model, asset);
        this.assets.put(rule.packageSha(), asset);
        if(this.instances.isEmpty()) RENDERER.events().onClose(this.close);
        this.instances.put(actor, instance);
      } else {
        instance = existing;
      }
    } catch(final Exception | LinkageError failure) {
      this.rejected.put(actor, rule);
      LogManager.getLogger(NpcFieldRenderer.class).warn("NPC package {} unavailable for placement {}", rule.packageId(), actor.sobjIndex_130, failure);
      nativePass.run();
      return;
    }
    if(instance == null) {
      nativePass.run();
    } else if(instance.draw.render(model, target, () -> instance.queue(actor), nativePass)) {
      UserNpcReplacement.submitNpc(model);
      if(legend.game.devbridge.NativeActorDiscovery.enabled()) legend.game.devbridge.NativeActorDiscovery.submitHd(model);
    }
  }

  void remove(final SubmapObject210 actor) {
    this.rejected.remove(actor);
    final var instance = this.instances.remove(actor);
    if(instance == null) return;
    instance.delete();
    if(this.instances.isEmpty()) RENDERER.events().removeClose(this.close);
    if(this.instances.values().stream().noneMatch(other -> other.rule.packageSha().equals(instance.rule.packageSha()))) {
      this.assets.remove(instance.rule.packageSha());
    }
  }

  void clear() {
    if(!this.instances.isEmpty()) RENDERER.events().removeClose(this.close);
    this.dispose();
  }

  private void close() {
    this.dispose();
    Obj.deleteObjects();
    Texture.deleteTextures();
  }

  private void dispose() {
    this.instances.values().forEach(Instance::delete);
    this.instances.clear();
    this.rejected.clear();
    this.assets.clear();
  }

  static TmdAnimationFile owned(final SubmapObject source, final int index, final int slot) {
    if(slot < 0 || slot >= source.animations.size() || source.nativeActorAnimations == null
      || slot >= source.nativeActorAnimations.length) return null;
    final String locator = source.nativeActorAnimations[slot];
    if(locator == null) return null;
    final int member = Integer.parseInt(locator.substring(locator.lastIndexOf('/') + 1));
    return member > index * 33 && member < (index + 1) * 33 ? source.animations.get(slot) : null;
  }

  private static final class Body extends MeshObj implements Obj.OpaqueDrawGuard {
    private final NpcFieldDraw draw;

    Body(final String label, final Mesh mesh, final NpcFieldDraw draw) {
      super(label, new Mesh[]{mesh}, true);
      this.draw = draw;
    }

    @Override public boolean failed() { return this.draw.failed(); }
    @Override public void onDrawFailure(final Throwable cause) { this.draw.onDrawFailure(cause); }
  }

  private static final class Instance {
    final NpcRule rule;
    final SubmapObject source;
    final NpcFieldDraw draw;
    final FieldPartyRigSkin skin;
    final NpcFieldBinding binding;
    final Mesh mesh;
    final MeshObj object;
    final Texture texture;
    final MV root = new MV();

    Instance(final NpcRule rule, final SubmapObject source, final int index, final Model124 model, final NpcFieldBinding asset) throws Exception {
      this.rule = rule;
      this.binding = asset;
      this.source = source;
      this.draw = new NpcFieldDraw(asset.profile);
      TmdAnimationFile reference = null;
      for(int slot = 0; slot < source.animations.size(); slot++) {
        final var clip = owned(source, index, slot);
        if(clip != null && asset.profile.referenceClipSha().equals(clip.sourceHash())) {
          reference = clip;
          break;
        }
      }
      if(reference == null) throw new IOException("Missing owned NPC reference animation");
      this.skin = asset.bind(model, reference);
      final String label = "Field NPC " + rule.packageId();
      this.texture = Texture.filteredPngBytes(label, asset.mesh.textureBytes);
      Mesh pending = null;
      try {
        pending = RENDERER.api().makeMesh(label, VertexOrder.TRIANGLES_ADJACENCY,
          HdLighting.vertices(asset.vertices.clone()), asset.adjacency.clone(), true, false, null, BufferUsage.DYNAMIC);
        final int[] sizes = {4, 3, 2, 1, 1, 4, 1};
        int offset = 0;
        for(int i = 0; i < sizes.length; i++) {
          pending.attribute(i, offset, sizes[i], 16);
          offset += sizes[i];
        }
        this.object = new Body(label, pending, this.draw);
        this.mesh = pending;
      } catch(final RuntimeException | Error failure) {
        try {
          if(pending != null) pending.delete();
        } finally {
          this.texture.delete();
        }
        throw failure;
      }
    }

    boolean queue(final SubmapObject210 actor) {
      final var model = actor.model_00;
      final var clip = owned(this.source, actor.sobjIndex_12e, actor.animIndex_132);
      if(clip == null || clip.partTransforms_10 != model.keyframes_90 || clip.modelPartCount_0c != model.modelParts_00.length
        || !this.binding.upright(model)) return false;
      GsGetLw(model.coord2_14, this.root);
      if(!this.root.isFinite() || !this.root.transfer.isFinite() || this.root.determinant() <= 0) return false;
      this.skin.apply(model, this.mesh.vertices());
      this.mesh.update();
      HdLighting.apply(RENDERER.queueModel(this.object, this.root, QueuedModelTmd.class).texture(this.texture, 0)
        .screenspaceOffset(GPU.getOffsetX() + GTE.getScreenOffsetX() - 184, GPU.getOffsetY() + GTE.getScreenOffsetY() - 120)
        .depthOffset(model.zOffset_a0 * 4).usePs1Depth(model.usePs1Depth));
      return true;
    }

    void delete() {
      try {
        this.object.delete();
      } finally {
        this.texture.delete();
      }
    }
  }
}
