package legend.game.submap;

import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;

/**
 * Tracks one asynchronous load that is polled from the render loop. Unlike polling a nullable field, a failed load is reported
 * instead of leaving the caller waiting forever, and starting a new load discards any earlier one so a stale result cannot pass.
 */
final class PendingLoad<T> {
  private final String name;
  private volatile CompletableFuture<T> future;

  PendingLoad(final String name) {
    this.name = name;
  }

  void start(final CompletableFuture<T> future) {
    this.future = future;
  }

  void clear() {
    this.future = null;
  }

  /**
   * @return the result, or null while the load is still running
   * @throws IllegalStateException if the load was never started or failed
   */
  T poll() {
    final CompletableFuture<T> future = this.future;

    if(future == null) {
      throw new IllegalStateException(this.name + " was never started loading");
    }

    if(!future.isDone()) {
      return null;
    }

    try {
      final T result = future.join();

      if(result == null) {
        throw new IllegalStateException("Failed to load " + this.name);
      }

      return result;
    } catch(final CompletionException e) {
      throw new IllegalStateException("Failed to load " + this.name, e.getCause());
    }
  }
}
