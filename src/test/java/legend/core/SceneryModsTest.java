package legend.core;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Map;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.*;

class SceneryModsTest {
  private final SceneryMods plain = new SceneryMods(Map.of());
  private final SceneryMods scenery = new SceneryMods(Map.of("extra", Path.of("example.jar")));

  @ParameterizedTest
  @CsvSource({"true, true", "true, false", "false, true", "false, false"})
  void sharedCampaign(final boolean existing, final boolean reverse) {
    final var ordinary = Set.of("required", "optional");
    Set<String> known = existing ? ordinary : null;
    Set<String> enabled = existing ? Set.of("required") : null;
    final SceneryMods[] order = reverse ? new SceneryMods[]{this.plain, this.plain, this.scenery}
      : new SceneryMods[]{this.scenery, this.plain, this.plain};
    for(final var session : order) {
      final var installed = session == this.scenery ? Set.of("extra", "required", "optional") : ordinary;
      final var current = session.campaign(installed);
      if(known != null) {
        assertEquals(current, session.campaign(known));
      } else {
        enabled = current;
      }
      known = current;
      final var active = session.launch(enabled);
      assertTrue(installed.containsAll(active));
      assertEquals(session == this.scenery, active.contains("extra"));
      assertEquals(!existing, active.contains("optional"));
      assertFalse(enabled.contains("extra"));
      assertFalse(known.contains("extra"));
    }
  }

  @Test void ordinaryChangesRemainVisible() {
    assertNotEquals(Set.of("required"), this.scenery.campaign(Set.of("required", "optional", "extra")));
    assertTrue(this.scenery.launch(Set.of("missing")).contains("missing"));
    assertEquals(Set.of("optional"), this.scenery.campaign(Set.of("extra", "optional")));
    final var selection = Set.of("example");
    assertSame(selection, this.plain.launch(selection));
    assertSame(selection, this.plain.campaign(selection));
  }

  @Test void discoveryIsSessionLocal(@TempDir final Path root) throws IOException {
    final Path ordinary = Files.createDirectory(root.resolve("ordinary"));
    Files.writeString(ordinary.resolve("user.jar"), "unchanged");
    final Path extra = Files.writeString(root.resolve("example.jar"), "external");
    final var managed = new SceneryMods(Map.of("extra", extra));
    final Path isolated = managed.discoveryRoot(ordinary);
    assertEquals("external", Files.readString(isolated.resolve("example.jar")));
    assertEquals("unchanged", Files.readString(isolated.resolve("user.jar")));
    assertFalse(Files.exists(ordinary.resolve("example.jar")));
    assertEquals(ordinary, this.plain.discoveryRoot(ordinary));
    assertThrows(IOException.class, () -> managed.verify(isolated, url -> Set.of("other")));
    assertThrows(IOException.class, () -> managed.verify(isolated, url -> Set.of("extra", "other")));
    managed.verify(isolated, url -> Set.of("extra"));
    Files.writeString(ordinary.resolve("example.jar"), "user");
    assertThrows(IOException.class, () -> managed.discoveryRoot(ordinary));
    assertEquals("user", Files.readString(ordinary.resolve("example.jar")));
  }
}
