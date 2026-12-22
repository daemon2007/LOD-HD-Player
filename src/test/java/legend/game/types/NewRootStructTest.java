package legend.game.types;

import legend.game.unpacker.FileData;
import org.junit.jupiter.api.Test;

import java.util.concurrent.CompletableFuture;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** What the loader can hand over for NEWROOT.RDT when a read goes wrong: nothing, too little, or a real file. */
class NewRootStructTest {
  private static final int FULL_SIZE = 0x2000 + 0x63c * 4;

  @Test
  void emptyDataFailsToParse() {
    assertThrows(RuntimeException.class, () -> new NewRootStruct(new FileData(new byte[0])));
  }

  @Test
  void truncatedDataFailsToParse() {
    assertThrows(RuntimeException.class, () -> new NewRootStruct(new FileData(new byte[0x2000])));
    assertThrows(RuntimeException.class, () -> new NewRootStruct(new FileData(new byte[FULL_SIZE - 1])));
  }

  @Test
  void nullDataFailsToParse() {
    assertThrows(RuntimeException.class, () -> new NewRootStruct(null));
  }

  @Test
  void aFailedParseCompletesTheDependentFutureExceptionally() {
    // This is the shape used by the loading step: the parse failure must be visible on the future that is polled
    final CompletableFuture<NewRootStruct> future = CompletableFuture.completedFuture((FileData)null).thenApply(NewRootStruct::new);
    assertEquals(true, future.isCompletedExceptionally());
  }

  @Test
  void fullSizeDataParses() {
    final byte[] bytes = new byte[FULL_SIZE];
    bytes[0x2000] = 0x10;
    final NewRootStruct newRoot = new NewRootStruct(new FileData(bytes));
    assertEquals(0x10, newRoot.collisionAndTransitions_2000[0]);
  }
}
