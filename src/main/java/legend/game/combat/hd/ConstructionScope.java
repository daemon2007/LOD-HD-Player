package legend.game.combat.hd;

import java.util.ArrayDeque;
import java.util.Deque;

/**
 * Releases what a constructor already allocated when a later step throws. Register each resource's release as soon as it exists; call
 * {@link #commit()} when the object is complete, or let {@link #rollback()} run in the failure path. Releases run newest first and one that
 * throws does not stop the others.
 */
final class ConstructionScope {
  private final Deque<Runnable> releases = new ArrayDeque<>();

  /** Registers the release and returns the resource, so an allocation reads {@code x = scope.add(make(), X::delete)} */
  <T> T add(final T resource, final java.util.function.Consumer<T> release) {
    if(resource != null) {
      this.releases.push(() -> release.accept(resource));
    }

    return resource;
  }

  void commit() {
    this.releases.clear();
  }

  void rollback() {
    while(!this.releases.isEmpty()) {
      try {
        this.releases.pop().run();
      } catch(final Throwable t) {
        org.apache.logging.log4j.LogManager.getLogger(ConstructionScope.class).warn("A resource could not be released while undoing a failed construction", t);
      }
    }
  }
}
