package legend.game.submap;

import org.junit.jupiter.api.Test;

import java.util.concurrent.CompletableFuture;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;

class PendingLoadTest {
  @Test
  void waitsWhileRunningThenReturnsResult() {
    final PendingLoad<String> load = new PendingLoad<>("X");
    final CompletableFuture<String> future = new CompletableFuture<>();
    load.start(future);

    assertNull(load.poll());
    future.complete("done");
    assertEquals("done", load.poll());
  }

  @Test
  void failedParseIsReportedWithItsCause() {
    final PendingLoad<String> load = new PendingLoad<>("NEWROOT.RDT");
    final IllegalArgumentException cause = new IllegalArgumentException("truncated");
    load.start(CompletableFuture.<String>failedFuture(cause));

    final IllegalStateException e = assertThrows(IllegalStateException.class, load::poll);
    assertSame(cause, e.getCause());
    assertEquals("Failed to load NEWROOT.RDT", e.getMessage());
  }

  @Test
  void nullDataFromTheLoaderIsAFailureNotAResult() {
    final PendingLoad<String> load = new PendingLoad<>("NEWROOT.RDT");
    // Loader returns null data when a read fails, and the parse then throws; both ways must fail rather than wait forever
    load.start(CompletableFuture.<String>completedFuture(null).thenApply(s -> s.trim()));
    assertThrows(IllegalStateException.class, load::poll);

    load.start(CompletableFuture.completedFuture(null));
    assertThrows(IllegalStateException.class, load::poll);
  }

  @Test
  void startingAgainDiscardsAnEarlierResult() {
    final PendingLoad<String> load = new PendingLoad<>("X");
    load.start(CompletableFuture.completedFuture("old"));
    assertEquals("old", load.poll());

    load.start(new CompletableFuture<>());
    assertNull(load.poll());
  }

  @Test
  void pollingBeforeStartingFails() {
    assertThrows(IllegalStateException.class, () -> new PendingLoad<String>("X").poll());
  }
}
