package legend.game.submap;

import legend.core.renderer.Texture;
import legend.core.renderer.TextureDataFormat;
import legend.core.renderer.TextureDataType;
import legend.core.renderer.TextureInternalFormat;
import org.junit.jupiter.api.Test;

import java.nio.ByteBuffer;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;

class SobjTexturesTest {
  @Test
  void newTextureReplacesAndPreviousIsDeleted() {
    final Fake old = new Fake();
    final Fake next = new Fake();

    assertSame(next, SobjTextures.replace(old, () -> next));
    assertEquals(1, old.deletes);
    assertEquals(0, next.deletes);
  }

  @Test
  void modelWithoutOverrideDropsTheEarlierOne() {
    final Fake old = new Fake();

    assertNull(SobjTextures.replace(old, null));
    assertEquals(1, old.deletes);
    assertNull(SobjTextures.replace(null, null));
  }

  @Test
  void failureCreatingTheNewTextureLeavesThePreviousValid() {
    final Fake old = new Fake();

    assertThrows(IllegalStateException.class, () -> SobjTextures.replace(old, () -> {
      throw new IllegalStateException("mod failed");
    }));
    assertEquals(0, old.deletes);
  }

  private static final class Fake extends Texture {
    int deletes;

    Fake() {
      super("fake", 1, 1);
    }

    @Override public void delete() { this.deletes++; super.delete(); }
    @Override protected void performDelete() { }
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
}
