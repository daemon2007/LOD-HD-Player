package legend.core;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.Map;
import java.util.Set;
import java.util.function.Function;

/** Session-only providers. Never write into the user's mod directory or campaign preferences. */
final class SceneryMods {
  private final Map<String, Path> sources;

  SceneryMods(final Map<String, Path> sources) {
    this.sources = Map.copyOf(sources);
  }

  static SceneryMods fromLauncher() {
    final Map<String, Path> sources = new HashMap<>();
    final String ids = System.getProperty("scenery.managed", "");
    if(!ids.isEmpty()) {
      for(final String id : ids.split(",", -1)) {
        if(!id.matches("[a-z][a-z0-9_]*") || sources.containsKey(id)) {
          throw new IllegalArgumentException("Invalid managed scenery ID");
        }
        sources.put(id, Path.of(System.getProperty("scenery.module." + id)));
      }
    }
    return new SceneryMods(sources);
  }

  // The mod loader clears its registry on every findMods call. Give it a single per-process
  // directory, leaving the ordinary directory untouched even on an interrupted launch.
  Path discoveryRoot(final Path ordinary) throws IOException {
    if(this.sources.isEmpty()) {
      return ordinary;
    }
    final Path root = Files.createTempDirectory("scenery-");
    root.toFile().deleteOnExit();
    if(Files.exists(ordinary)) {
      try(var files = Files.newDirectoryStream(ordinary, "*.jar")) {
        for(final Path file : files) {
          copy(file, root);
        }
      }
    }
    for(final Path source : this.sources.values()) {
      copy(source, root);
    }
    return root;
  }

  private static void copy(final Path source, final Path root) throws IOException {
    // Never overwrite a same-named ordinary mod.
    Files.copy(source, root.resolve(source.getFileName())).toFile().deleteOnExit();
  }

  void verify(final Path root, final Function<String, Set<String>> idsByUrl) throws IOException {
    for(final var entry : this.sources.entrySet()) {
      final String url = root.resolve(entry.getValue().getFileName()).toUri().toURL().toString();
      if(!Set.of(entry.getKey()).equals(idsByUrl.apply(url))) {
        throw new IOException("Unexpected scenery provider for " + entry.getKey());
      }
    }
  }

  Set<String> campaign(final Set<String> ids) {
    if(this.sources.isEmpty()) {
      return ids;
    }
    final Set<String> selected = new LinkedHashSet<>(ids);
    selected.removeAll(this.sources.keySet());
    return selected;
  }

  Set<String> launch(final Set<String> ids) {
    if(this.sources.isEmpty()) {
      return ids;
    }
    final Set<String> selected = new LinkedHashSet<>(ids);
    selected.addAll(this.sources.keySet());
    return selected;
  }
}
