package legend.core.renderer;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import javax.annotation.Nullable;
import java.nio.ByteBuffer;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** A state change must free what the old state leaked, exactly once, and never what is persistent. */
class ResourceLifetimeTest {
  @BeforeEach
  void quiet() {
    Texture.setShouldLog(false);
    Obj.setShouldLog(false);
    // Anything left over from other tests in this JVM must not interfere
    Texture.clearTextureList(true);
    Texture.deleteTextures();
    Obj.clearObjList(true);
    Obj.deleteObjects();
  }

  @AfterEach
  void restore() {
    Texture.setShouldLog(true);
    Obj.setShouldLog(true);
  }

  @Test
  void leakedTextureIsActuallyFreedOnceAfterStateChange() {
    final CountingTexture leaked = new CountingTexture("leaked");

    Texture.clearTextureList(false);
    assertEquals(0, leaked.freed, "must wait for the render thread's delete pass");

    Texture.deleteTextures();
    assertEquals(1, leaked.freed);

    Texture.deleteTextures();
    Texture.clearTextureList(true);
    Texture.deleteTextures();
    assertEquals(1, leaked.freed, "never freed twice");
  }

  @Test
  void persistentTextureSurvivesStateChangeButNotShutdown() {
    final CountingTexture persistent = new CountingTexture("persistent");
    persistent.persistent = true;

    Texture.clearTextureList(false);
    Texture.deleteTextures();
    assertEquals(0, persistent.freed);

    Texture.clearTextureList(true);
    Texture.deleteTextures();
    assertEquals(1, persistent.freed);
  }

  @Test
  void textureDeletedByItsOwnerBeforeAndAfterTheClearIsFreedOnce() {
    final CountingTexture before = new CountingTexture("before");
    before.delete();
    final CountingTexture after = new CountingTexture("after");

    Texture.clearTextureList(false);
    after.delete(); // the old state's destroy() runs after the clear
    Texture.deleteTextures();
    Texture.deleteTextures();

    assertEquals(1, before.freed);
    assertEquals(1, after.freed);
  }

  @Test
  void leakedObjIsActuallyFreedOnceAfterStateChange() {
    final CountingObj leaked = new CountingObj("leaked");
    final CountingObj persistent = new CountingObj("persistent");
    persistent.persistent = true;

    Obj.clearObjList(false);
    assertEquals(0, leaked.freed);

    Obj.deleteObjects();
    Obj.deleteObjects();
    assertEquals(1, leaked.freed);
    assertEquals(0, persistent.freed);

    Obj.clearObjList(true);
    Obj.deleteObjects();
    assertEquals(1, persistent.freed);
    assertEquals(1, leaked.freed);
  }

  private static final class CountingTexture extends Texture {
    int freed;

    CountingTexture(final String name) {
      super(name, 1, 1);
    }

    @Override protected void performDelete() { this.freed++; }
    @Override public void data(final int x, final int y, final int w, final int h, final TextureDataType dataType, final ByteBuffer data) { }
    @Override public void data(final int x, final int y, final int w, final int h, final TextureDataType dataType, final int[] data) { }
    @Override public void use(final int activeTexture) { }
    @Override public void use() { }
    @Override public TextureInternalFormat internalFormat() { return null; }
    @Override public TextureDataFormat dataFormat() { return null; }
    @Override public TextureDataType dataType() { return null; }
    @Override public boolean minFilter() { return false; }
    @Override public boolean magFilter() { return false; }
    @Override public boolean wrapS() { return false; }
    @Override public boolean wrapT() { return false; }
  }

  private static final class CountingObj extends Obj {
    int freed;

    CountingObj(final String name) {
      super(name);
    }

    @Override protected void performDelete() { this.freed++; }
    @Override public boolean hasTexture() { return false; }
    @Override public boolean hasTexture(final int index) { return false; }
    @Override public boolean hasTranslucency() { return false; }
    @Override public boolean hasTranslucency(final int index) { return false; }
    @Override public boolean shouldRender(@Nullable final Translucency translucency) { return false; }
    @Override public boolean shouldRender(@Nullable final Translucency translucency, final int layer) { return false; }
    @Override public int getLayers() { return 0; }
    @Override public void render(final int layer, final int startVertex, final int vertexCount) { }
    @Override public void render(@Nullable final Translucency translucency, final int layer, final int startVertex, final int vertexCount) { }
  }
}
