package legend.game.release;

import org.junit.jupiter.api.condition.EnabledOnOs;
import org.junit.jupiter.api.condition.OS;
import org.junit.jupiter.api.io.TempDir;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import java.nio.file.Path;
import java.util.concurrent.TimeUnit;

import static org.junit.jupiter.api.Assertions.*;

@EnabledOnOs(OS.WINDOWS)
class SceneryLauncherTest {
  @ParameterizedTest
  @ValueSource(strings = {"omitted", "valid", "missing", "junction", "native", "managed", "traversal", "overlap", "duplicate", "hash-match", "hash-mismatch", "hash-malformed", "disc1-only", "modules-only",
    "profile-enabled", "profile-override", "profile-disabled", "profile-version", "profile-flag", "profile-relative", "profile-native", "profile-verify", "profile-bad", "profile-missing",
    "v2-verified", "v2-changed", "v2-consent", "v2-native", "v2-interactive-play", "v2-interactive-open", "v2-missing-unattended",
    "v2-interactive-cancel", "v2-interactive-moved", "v2-interactive-changed", "v2-interactive-long", "v2-no-psmodulepath",
    "v2-old-ten", "v2-extras-only", "v2-all-eighteen", "v2-extra-changed", "v2-extras-native", "v2-excluded-catalog", "v2-fps-with-pack", "v2-fps-native", "v2-hd-menus-only", "v2-hd-menus-native", "v2-battle-text-only", "v2-battle-text-native", "v2-dialogue-only", "v2-dialogue-native",
    "v2-all-nineteen", "v2-arena-only", "v2-arena-native", "v2-arena-no-module", "v2-arena-bad-leaf", "v2-arena-no-key", "v2-arena-extra-file", "v2-arena-missing-file",
    "v2-arena-size", "v2-arena-link", "v2-arena-swap", "v2-arena-locked", "v2-arena-no-folder"})
  void launchArguments(final String scenario, @TempDir final Path fixture) throws Exception {
    final Process process = new ProcessBuilder("powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
      "-File", "tools/release/tests/Test-SceneryLauncher.ps1", scenario, fixture.toString(),
      System.getProperty("java.home"))
      .redirectErrorStream(true).start();
    try {
      assertTrue(process.waitFor(45, TimeUnit.SECONDS));
      assertEquals(0, process.exitValue(), () -> String.join("\n", process.inputReader().lines().toList()));
    } finally {
      process.destroyForcibly();
    }
  }

  /** Battle arena picture folder: full check on rescan and Save, names, sizes, links and locks at launch, consent (Windows PowerShell 5.1). */
  @org.junit.jupiter.api.Test
  void arenaFolder(@TempDir final Path fixture) throws Exception {
    final Process process = new ProcessBuilder("powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
      "-File", "tools/release/tests/Test-SceneryArena.ps1", fixture.resolve("arena").toString(),
      System.getProperty("java.home"))
      .redirectErrorStream(true).start();
    try {
      assertTrue(process.waitFor(90, TimeUnit.SECONDS));
      assertEquals(0, process.exitValue(), () -> String.join("\n", process.inputReader().lines().toList()));
    } finally {
      process.destroyForcibly();
    }
  }

  /** Boxes: catalog flags, optional skip by name, together sets, consent per module, profile format, exclusion list (Windows PowerShell 5.1). */
  @org.junit.jupiter.api.Test
  void sceneryBoxes(@TempDir final Path fixture) throws Exception {
    final Process process = new ProcessBuilder("powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
      "-File", "tools/release/tests/Test-SceneryBoxes.ps1", fixture.resolve("boxes").toString(),
      System.getProperty("java.home"))
      .redirectErrorStream(true).start();
    try {
      assertTrue(process.waitFor(120, TimeUnit.SECONDS));
      assertEquals(0, process.exitValue(), () -> String.join("\n", process.inputReader().lines().toList()));
    } finally {
      process.destroyForcibly();
    }
  }

  /** The new HD Backgrounds window and its model: eight switches, partial states, byte-identical Save, 0.1.9 profiles, new-version box (Windows PowerShell 5.1, STA). */
  @org.junit.jupiter.api.Test
  void sceneryWindow(@TempDir final Path fixture) throws Exception {
    // The test prints more than a pipe holds, so its output goes to a file that is read afterwards.
    final Path log = fixture.resolve("window-test.log");
    final Process process = new ProcessBuilder("powershell.exe", "-NoProfile", "-STA", "-ExecutionPolicy", "Bypass",
      "-File", "tools/release/tests/Test-SceneryWindow.ps1", fixture.resolve("window").toString(),
      System.getProperty("java.home"))
      .redirectErrorStream(true).redirectOutput(log.toFile()).start();
    try {
      final boolean finished = process.waitFor(120, TimeUnit.SECONDS);
      if (!finished) {
        process.destroyForcibly().waitFor();
      }
      final String output = java.nio.file.Files.readString(log);
      assertTrue(finished, () -> "The window test did not finish in 120 seconds. Output so far:\n" + output);
      assertEquals(0, process.exitValue(), () -> output);
    } finally {
      process.destroyForcibly();
    }
  }

  /** 60 FPS (Experimental) with and without a pack, Native, old profiles, and the thank-you card (Windows PowerShell 5.1). */
  @org.junit.jupiter.api.Test
  void playerExtras(@TempDir final Path fixture) throws Exception {
    final Process process = new ProcessBuilder("powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass",
      "-File", "tools/release/tests/Test-PlayerExtras.ps1", fixture.resolve("extras").toString())
      .redirectErrorStream(true).start();
    try {
      assertTrue(process.waitFor(60, TimeUnit.SECONDS));
      assertEquals(0, process.exitValue(), () -> String.join("\n", process.inputReader().lines().toList()));
    } finally {
      process.destroyForcibly();
    }
  }
}
