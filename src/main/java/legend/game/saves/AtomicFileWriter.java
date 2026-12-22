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

  private AtomicFileWriter() { }

  public static void write(final Path path, final byte[] data) throws IOException {
    write(path, out -> out.write(data));
  }

  static void write(final Path path, final Action action) throws IOException {
    final Path directory = path.toAbsolutePath().getParent();
    Files.createDirectories(directory);

    final Path temporaryFile = Files.createTempFile(directory, "write-", ".tmp");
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
    } finally {
      Files.deleteIfExists(temporaryFile);
    }
  }
}
