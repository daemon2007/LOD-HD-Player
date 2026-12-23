package legend.game.saves;

import java.io.IOException;
import java.io.OutputStream;
import java.nio.channels.Channels;
import java.nio.channels.FileChannel;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;

/**
 * Writes a file by writing a temporary sibling first and then moving it into place, so that a crash,
 * power loss or failed write leaves the previous file untouched. The temporary file ends in
 * {@code .tmp}, so it is never mistaken for a save.
 */
public final class AtomicFileWriter {
  @FunctionalInterface
  interface Action {
    void write(OutputStream out) throws IOException;
  }

  @FunctionalInterface
  interface Cleanup {
    void delete(Path path) throws IOException;
  }

  private AtomicFileWriter() { }

  public static void write(final Path path, final byte[] data) throws IOException {
    write(path, out -> out.write(data));
  }

  static void write(final Path path, final Action action) throws IOException {
    write(path, action, Files::deleteIfExists);
  }

  static void write(final Path path, final Action action, final Cleanup cleanup) throws IOException {
    final Path directory = path.toAbsolutePath().getParent();
    Files.createDirectories(directory);

    final Path temporaryFile = Files.createTempFile(directory, "write-", ".tmp");
    Throwable failure = null;
    try {
      try(final FileChannel channel = FileChannel.open(temporaryFile, StandardOpenOption.WRITE, StandardOpenOption.TRUNCATE_EXISTING)) {
        final OutputStream out = Channels.newOutputStream(channel);
        action.write(out);
        out.flush();
        channel.force(true);
      }

      try {
        Files.move(temporaryFile, path, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
      } catch(final AtomicMoveNotSupportedException e) {
        Files.move(temporaryFile, path, StandardCopyOption.REPLACE_EXISTING);
      }
    } catch(final IOException | RuntimeException | Error e) {
      failure = e;
      throw e;
    } finally {
      try {
        cleanup.delete(temporaryFile);
      } catch(final IOException e) {
        // The real failure stays the one thrown. After a successful move a leftover temp file is harmless
        // (it is never a save) and must not make a completed write look failed.
        if(failure != null) {
          failure.addSuppressed(e);
        }
      }
    }
  }
}
