package legend.game.release;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.stream.Stream;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Every file the engine ships under gfx/ must be pinned by the release catalog, and the pin must match the committed file, so a
 * release package cannot leave one out or carry an old copy (for example a changed shader). Line endings are ignored.
 * Idea taken from feature/pack-menus dbcd12f2 (ReleaseGfxCoverageTest).
 */
final class ReleaseGfxCoverageTest {
  private static final Path GFX = Path.of("gfx");

  private static String sha256(final byte[] data) throws Exception {
    return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(data));
  }

  private static byte[] withLineEnding(final byte[] data, final boolean crlf) {
    final String text = new String(data, StandardCharsets.ISO_8859_1).replace("\r\n", "\n");
    return (crlf ? text.replace("\n", "\r\n") : text).getBytes(StandardCharsets.ISO_8859_1);
  }

  private static JsonObject stateFiles() throws IOException {
    try(final InputStream input = ReleaseGfxCoverageTest.class.getResourceAsStream("/legend/game/release/release-catalog-v1.json")) {
      assertTrue(input != null, "release catalog resource");
      return JsonParser.parseString(new String(input.readAllBytes(), StandardCharsets.UTF_8)).getAsJsonObject().getAsJsonObject("state_files");
    }
  }

  @Test
  void everyEngineGfxFileIsPinnedByTheReleaseCatalog() throws Exception {
    assertTrue(Files.isDirectory(GFX), "Run from the project folder: " + GFX.toAbsolutePath());
    final JsonObject pinned = stateFiles();
    final List<String> problems = new ArrayList<>();
    final List<Path> files;
    try(final Stream<Path> walk = Files.walk(GFX)) {
      files = walk.filter(Files::isRegularFile).sorted().toList();
    }
    assertTrue(files.size() > 50, "gfx scan found " + files.size() + " files");
    for(final Path file : files) {
      final String name = file.toString().replace('\\', '/');
      if(!pinned.has(name)) {
        problems.add("not in the release catalog: " + name);
        continue;
      }
      final byte[] data = Files.readAllBytes(file);
      final String want = pinned.get(name).getAsString();
      // Only text files may differ in line endings; a binary file (png, mp4) must match byte for byte.
      final boolean text = name.endsWith(".vsh") || name.endsWith(".fsh") || name.endsWith(".gsh") || name.endsWith(".json");
      if(!want.equals(sha256(data)) && !(text && (want.equals(sha256(withLineEnding(data, false))) || want.equals(sha256(withLineEnding(data, true)))))) {
        problems.add("differs from the catalog pin: " + name);
      }
    }
    assertEquals(List.of(), problems);
  }

  @Test
  void theCardSkinningShaderIsPinned() throws IOException {
    assertTrue(stateFiles().has("gfx/shaders/skinned.vsh"), "gfx/shaders/skinned.vsh must be in the release catalog");
  }
}
