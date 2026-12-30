import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.ArrayDeque;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.Set;
import java.util.zip.CRC32;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;

/** Standalone JDK source launcher for the pinned, flat-root 4K pack. */
final class ExtractPack {
  private static final Set<String> ROOTS = Set.of("mods", "Disc1-4K", "Discs2-4-4K", "ArenaHD");

  private static void ordinary(Path dir) throws IOException {
    if (!Files.isDirectory(dir, LinkOption.NOFOLLOW_LINKS) || Files.isSymbolicLink(dir)
        || !dir.toRealPath().equals(dir)) {
      throw new IOException("Unsafe folder: " + dir);
    }
  }

  private static Path destination(Path root, ZipEntry entry) throws IOException {
    String name = entry.getName();
    if (entry.isDirectory()) name = name.substring(0, name.length() - 1);
    String[] parts = name.split("/", -1);
    if (!ROOTS.contains(parts[0]) || (!entry.isDirectory() && parts.length < 2)) {
      throw new IOException("Unexpected pack root: " + name);
    }
    for (String part : parts) {
      if (part.isEmpty() || part.endsWith(".") || part.endsWith(" ") || part.contains(":")
          || part.contains("\\") || part.matches("(?i)(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(\\..*)?")) {
        throw new IOException("Unsafe entry: " + name);
      }
    }
    Path target = root.resolve(name);
    if (!target.normalize().startsWith(root)) throw new IOException("Outside pack folder");
    return target;
  }

  private static String decode(String value) {
    return new String(Base64.getDecoder().decode(value), StandardCharsets.UTF_8);
  }

  public static void main(String[] args) throws IOException {
    Path root = Path.of(decode(args[1])).toAbsolutePath().normalize();
    for (Path dir = root; dir != null; dir = dir.getParent()) ordinary(dir);
    long expected = Long.parseLong(args[2]);
    var entries = new LinkedHashMap<Path, ZipEntry>();
    var created = new ArrayDeque<Path>();
    var directories = new HashSet<Path>();
    directories.add(root);
    try (var zip = new ZipFile(decode(args[0]))) {
      long total = 0;
      for (var all = zip.entries(); all.hasMoreElements();) {
        ZipEntry entry = all.nextElement();
        Path file = destination(root, entry);
        if (entries.putIfAbsent(file, entry) != null || entry.getSize() < 0) {
          throw new IOException("Invalid or duplicate entry: " + file);
        }
        total = Math.addExact(total, entry.getSize());
      }
      if (total != expected) throw new IOException("Incorrect unpacked size");
      for (String name : ROOTS) {
        if (!Files.notExists(root.resolve(name), LinkOption.NOFOLLOW_LINKS)) {
          throw new IOException("Choose a clean pack folder: " + name);
        }
      }
      byte[] buffer = new byte[256 * 1024];
      for (var pair : entries.entrySet()) {
        Path file = pair.getKey();
        ZipEntry entry = pair.getValue();
        Path dir = root;
        for (Path part : root.relativize(entry.isDirectory() ? file : file.getParent())) {
          dir = dir.resolve(part);
          if (directories.add(dir)) {
            Files.createDirectory(dir);
            created.push(dir);
          }
          ordinary(dir);
        }
        if (entry.isDirectory()) continue;
        var crc = new CRC32();
        long size = 0;
        try (var in = zip.getInputStream(entry);
             var out = Files.newOutputStream(file, StandardOpenOption.CREATE_NEW, StandardOpenOption.WRITE)) {
          created.push(file);
          for (int n; (n = in.read(buffer)) != -1;) {
            size += n;
            if (size > entry.getSize()) throw new IOException("Oversized entry");
            crc.update(buffer, 0, n);
            out.write(buffer, 0, n);
          }
        }
        if (size != entry.getSize() || crc.getValue() != entry.getCrc()) {
          throw new IOException("Damaged entry: " + file);
        }
      }
    } catch (IOException | RuntimeException failure) {
      for (Path path : created) {
        try {
          ordinary(path.getParent());
          Files.delete(path);
        } catch (IOException cleanup) {
          failure.addSuppressed(cleanup);
        }
      }
      throw failure;
    }
  }
}
