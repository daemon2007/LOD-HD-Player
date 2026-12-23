package legend.game.submap;

import legend.core.renderer.Texture;

import javax.annotation.Nullable;
import java.util.function.Supplier;

final class SobjTextures {
  private SobjTextures() { }

  /**
   * Builds the replacement first and only then frees the previous texture, so a failure while creating the new one
   * leaves the actor holding its old, still valid texture. Pass {@code null} to just drop the previous texture.
   */
  @Nullable
  static Texture replace(@Nullable final Texture previous, @Nullable final Supplier<Texture> create) {
    final Texture next = create != null ? create.get() : null;

    if(previous != null) {
      previous.delete();
    }

    return next;
  }
}
