package legend.game.saves;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.stream.Stream;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class AtomicFileWriterTest {
  private static final byte[] OLD = "old save".getBytes(StandardCharsets.UTF_8);

  @Test
  void replacesExistingFileAndLeavesNoTemporaryFile(@TempDir final Path dir) throws IOException {
    final Path save = dir.resolve("campaign").resolve("slot.dsav");
    AtomicFileWriter.write(save, OLD);
    AtomicFileWriter.write(save, "new save".getBytes(StandardCharsets.UTF_8));

    assertArrayEquals("new save".getBytes(StandardCharsets.UTF_8), Files.readAllBytes(save));
    assertEquals(1, listing(save.getParent()).length);
  }

  @Test
  void failedWriteLeavesOldSaveIntactAndNoTemporaryFile(@TempDir final Path dir) throws IOException {
    final Path save = dir.resolve("slot.dsav");
    Files.write(save, OLD);

    assertThrows(IOException.class, () -> AtomicFileWriter.write(save, out -> {
      out.write("half a new sa".getBytes(StandardCharsets.UTF_8));
      throw new IOException("disk full");
    }));

    assertArrayEquals(OLD, Files.readAllBytes(save));
    assertEquals(1, listing(dir).length, "no leftover temporary file");
  }

  @Test
  void temporaryFileIsNeverListedAsASave(@TempDir final Path dir) throws IOException {
    final Path save = dir.resolve("slot.dsav");
    Files.write(save, OLD);

    final boolean[] checked = {false};
    AtomicFileWriter.write(save, out -> {
      out.write(1);
      // While the write is in flight, the only save visible is the old one
      for(final Path p : listing(dir)) {
        if(p.getFileName().toString().endsWith(".tmp")) {
          assertTrue(!SaveManager.SAVE_MATCHER.matches(p.getFileName()));
          checked[0] = true;
        }
      }
    });
    assertTrue(checked[0], "temporary file was observed");
  }

  @Test
  void originalFailureSurvivesACleanupFailure(@TempDir final Path dir) throws IOException {
    final Path save = dir.resolve("slot.dsav");
    Files.write(save, OLD);

    final IOException thrown = assertThrows(IOException.class, () -> AtomicFileWriter.write(save, out -> {
      throw new IOException("disk full");
    }, path -> {
      throw new IOException("cleanup failed");
    }));

    assertEquals("disk full", thrown.getMessage());
    assertEquals(1, thrown.getSuppressed().length);
    assertEquals("cleanup failed", thrown.getSuppressed()[0].getMessage());
    assertArrayEquals(OLD, Files.readAllBytes(save));
  }

  @Test
  void cleanupFailureAfterASuccessfulMoveDoesNotFailTheSave(@TempDir final Path dir) throws IOException {
    final Path save = dir.resolve("slot.dsav");
    Files.write(save, OLD);

    AtomicFileWriter.write(save, out -> out.write("new save".getBytes(StandardCharsets.UTF_8)), path -> {
      throw new IOException("cleanup failed");
    });

    assertArrayEquals("new save".getBytes(StandardCharsets.UTF_8), Files.readAllBytes(save));
  }

  @Test
  void failedMoveLeavesTheExistingTargetIntactAndNoTemporaryFile(@TempDir final Path dir) throws IOException {
    // A non-empty directory cannot be replaced by a file, so the move fails after the temp file was fully written
    final Path target = dir.resolve("slot.dsav");
    Files.createDirectory(target);
    final Path inside = target.resolve("keep.bin");
    Files.write(inside, OLD);

    assertThrows(IOException.class, () -> AtomicFileWriter.write(target, "new".getBytes(StandardCharsets.UTF_8)));

    assertArrayEquals(OLD, Files.readAllBytes(inside));
    assertEquals(1, listing(dir).length, "no leftover temporary file");
  }

  private static Path[] listing(final Path dir) throws IOException {
    try(final Stream<Path> s = Files.list(dir)) {
      return s.toArray(Path[]::new);
    }
  }
}
