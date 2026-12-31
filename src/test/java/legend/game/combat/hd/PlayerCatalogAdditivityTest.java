package legend.game.combat.hd;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.google.gson.JsonPrimitive;
import legend.game.release.ReleaseRuntime;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.HexFormat;
import java.util.Map;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Preserves the Player v0.1.2 catalog used by Studio v0.3.2 Companion, with exact expectations
 * for the intentional changes that shipped in later Player releases.
 */
class PlayerCatalogAdditivityTest {
  /** SHA-256 of release-catalog-v1.json at dart/v0.3.2-engine adc90f991 (git blob 726089fc7c16). */
  private static final String BASELINE_SHA = "08577f34f690b61e7db7d61b344b23d6d322944a30bd7ea5da465acd08a01cd9";

  // Present in public 621d9c60: Dart V3's shared field rig replaces the eight V2 selectors.
  // Their original assets and lineage remain pinned by the baseline.
  private static final Set<String> RETIRED_DART_FIELD_SELECTORS = Set.of(
    "dartfield.assetDir",
    "dartfield.detailedAssetDir",
    "dartfield.lowDetailAssetDir",
    "dartfield.cut12AssetDir",
    "dartfield.cut112AssetDir",
    "dartfield.cut227AssetDir",
    "dartfield.cut460AssetDir",
    "dartfield.axAssetDir"
  );

  // Present in public 621d9c60: the v0.1.6 built-ins moved to the nine Studio-recalibrated battle rigs. Albert (cape sway) and Dart (skin & hair v2) have since moved to v3.
  private static final Map<String, String> RECALIBRATED_BATTLE_RIGS = Map.of(
    "dart.battle.hdAssets", "assets/p219/battle-rig-v3",
    "lavitz.battle.hdAssets", "assets/p196/battle-rig-v2",
    "shana.battle.hdAssets", "assets/p198/battle-rig-v2",
    "rose.battle.hdAssets", "assets/p200/battle-rig-v2",
    "haschel.battle.hdAssets", "assets/p202/battle-rig-v2",
    "albert.battle.hdAssets", "assets/p204/battle-rig-v3",
    "meru.battle.hdAssets", "assets/p206/battle-rig-v2",
    "kongol.battle.hdAssets", "assets/p208/battle-rig-v2",
    "miranda.battle.hdAssets", "assets/p210/battle-rig-v2"
  );

  // ec255472 repinned the three packaged lit vertex shaders after the fix to write alpha as 1;
  // Phase 2 repinned battle_tmd.vsh and standard.fsh for HD battle effects.
  private static final Map<String, String> CORRECTED_SHADER_HASHES = Map.of(
    "gfx/shaders/battle_tmd.vsh", "9418e60b251a785744375866cf7b8c9f241ec68c5d7f55b167e8d04c52792231",
    "gfx/shaders/standard.fsh", "a15ca6a6967a5941d454fe3cf82f1bf1458b87837b3f534d88d95662b426b516",
    "gfx/shaders/standard.vsh", "50300e2c14b88eb304e02ab7b1187cccb36a7add497e70bb864f10fcb328e334",
    "gfx/shaders/tmd.vsh", "ec616ac1d31f6756fd9de5e0f4618ff389179750877bc889281ba5ba2a380677"
  );

  // v0.3 updated the Polish translation for a new final addition name.
  private static final Map<String, String> UPDATED_TRANSLATION_HASHES = Map.of(
    "lang/lod.pl.lang", "8c921f8881bdc860c34cd82fd3cba56b318b5cbd7b080e429ad3b2e69535b4ef"
  );

  private static byte[] read(final InputStream in, final String name) throws IOException {
    assertNotNull(in, name);
    try(in) {
      return in.readAllBytes();
    }
  }

  private static JsonObject pathProperty(final String value) {
    final JsonObject property = new JsonObject();
    property.addProperty("kind", "path");
    property.addProperty("value", value);
    return property;
  }

  @Test
  void v012CatalogChangesAreLimitedToShippedExceptions() throws Exception {
    final byte[] baselineBytes = read(PlayerCatalogAdditivityTest.class.getResourceAsStream("release-catalog-v012-baseline.json"), "baseline");
    assertEquals(BASELINE_SHA, HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(baselineBytes)));
    final JsonObject baseline = JsonParser.parseString(new String(baselineBytes, StandardCharsets.UTF_8)).getAsJsonObject();
    final JsonObject current = JsonParser.parseString(new String(read(
      ReleaseRuntime.class.getResourceAsStream("release-catalog-v1.json"), "catalog"), StandardCharsets.UTF_8)).getAsJsonObject();
    assertEquals(baseline.get("schema"), current.get("schema"));
    int kept = 0, netAdded = 0;
    for(final String section : new String[] {"assets", "state_files", "properties", "lineage"}) {
      final JsonObject before = baseline.getAsJsonObject(section), after = current.getAsJsonObject(section);
      for(final var entry : before.entrySet()) {
        final String key = entry.getKey();
        final JsonElement now = after.get(key);
        if(section.equals("properties") && RETIRED_DART_FIELD_SELECTORS.contains(key)) {
          assertFalse(after.has(key), "retired Dart V2 selector returned: " + key);
        } else if(section.equals("properties") && RECALIBRATED_BATTLE_RIGS.containsKey(key)) {
          assertEquals(pathProperty(RECALIBRATED_BATTLE_RIGS.get(key)), now, "battle rig changed: " + key);
        } else if(section.equals("state_files") && CORRECTED_SHADER_HASHES.containsKey(key)) {
          assertEquals(new JsonPrimitive(CORRECTED_SHADER_HASHES.get(key)), now, "shader pin changed: " + key);
        } else if(section.equals("state_files") && UPDATED_TRANSLATION_HASHES.containsKey(key)) {
          assertEquals(new JsonPrimitive(UPDATED_TRANSLATION_HASHES.get(key)), now, "translation pin changed: " + key);
        } else if(section.equals("properties") && key.equals("fieldparty.ignoreMask")) {
          // Preserve every previous form and permit exactly the Phantom Ship Rose118 addition.
          final JsonObject expected = entry.getValue().getAsJsonObject().deepCopy();
          expected.addProperty("value", expected.get("value").getAsString() + ",rose118");
          assertEquals(expected, now, "partial-hide forms changed beyond Rose118");
          kept++;
        } else {
          assertNotNull(now, section + " lost " + key);
          assertEquals(entry.getValue(), now, section + " changed " + key);
          kept++;
        }
      }
      netAdded += after.size() - before.size();
    }
    for(final var master : baseline.getAsJsonArray("removed_masters")) {
      assertTrue(current.getAsJsonArray("removed_masters").contains(master), "removed master dropped: " + master);
    }
    // 621d9c60 includes the cloaked Lloyd and opening Feyrbrand payloads; 4a692b0d adds the Fruegel field payload.
    // All three ship derived runtime assets and exclude the source masters.
    for(final String master : Set.of("fieldparty.lloydCloakedSource", "feyrbrand.master", "fruegel.source")) {
      assertTrue(current.getAsJsonArray("removed_masters").contains(new JsonPrimitive(master)), "removed master dropped: " + master);
    }
    assertEquals(762 + 433 + 167 + 53 - RETIRED_DART_FIELD_SELECTORS.size()
      - RECALIBRATED_BATTLE_RIGS.size() - CORRECTED_SHADER_HASHES.size()
      - UPDATED_TRANSLATION_HASHES.size(), kept);

    final JsonObject properties = current.getAsJsonObject("properties");
    assertEquals(pathProperty("assets/p218/runtime-rig-v6"), properties.get("dartfield.v3AssetDir"));
    assertEquals(pathProperty("assets/p218/runtime-rig-v6-weapon"), properties.get("dartfield.v3WeaponAssetDir"));
    assertEquals(pathProperty("assets/p217/urobolus-battle-v1"), properties.get("urobolus.battle.hdAssets"));
    assertEquals(pathProperty("assets/p217/urobolus-battle-v1"), properties.get("urobolus.field.hdAssets"));
    assertTrue(netAdded > 0);
    System.out.printf("Catalog: %d v0.1.2 entries unchanged, %d net additions%n", kept, netAdded);
  }

  @Test
  void uprightFieldHeroesUseV5AndOthersStayOnV4() throws Exception {
    final JsonObject current = JsonParser.parseString(new String(read(
      ReleaseRuntime.class.getResourceAsStream("release-catalog-v1.json"), "catalog"), StandardCharsets.UTF_8)).getAsJsonObject();
    final JsonObject properties = current.getAsJsonObject("properties");
    final JsonObject assets = current.getAsJsonObject("assets");
    final Map<String, String> v5 = Map.of(
      "builtinfield.shana.assets", "assets/p022/runtime-rig-v5",
      "builtinfield.rose.assets", "assets/p030/runtime-rig-v5",
      "builtinfield.albert.assets", "assets/p042/runtime-rig-v5",
      "builtinfield.meru.assets", "assets/p066/runtime-rig-v5",
      "builtinfield.kongol.assets", "assets/p080/runtime-rig-v5"
    );
    final Map<String, String> v4 = Map.of(
      "builtinfield.lavitz.assets", "assets/p014/runtime-rig-v4",
      "builtinfield.haschel.assets", "assets/p056/runtime-rig-v4",
      "builtinfield.miranda.assets", "assets/p086/runtime-rig-v4"
    );
    final String[] files = {"basecolor.png", "bind.json", "manifest.json", "mesh.trls", "native-weights.bin", "weight-derivative.json"};
    // Dart moved to runtime-rig-v6 / runtime-rig-v6-weapon / battle-rig-v3 for the calibrated skin & honey-gold hair texture.
    assertEquals(pathProperty("assets/p218/runtime-rig-v6"), properties.get("dartfield.v3AssetDir"));
    assertEquals(pathProperty("assets/p218/runtime-rig-v6-weapon"), properties.get("dartfield.v3WeaponAssetDir"));
    assertEquals(pathProperty("assets/p219/battle-rig-v3"), properties.get("dart.battle.hdAssets"));
    for(final String file : files) {
      assertTrue(assets.has("assets/p218/runtime-rig-v6/" + file), "missing assets/p218/runtime-rig-v6/" + file);
      assertTrue(assets.has("assets/p218/runtime-rig-v6-weapon/" + file), "missing assets/p218/runtime-rig-v6-weapon/" + file);
      assertTrue(assets.has("assets/p219/battle-rig-v3/" + file), "missing assets/p219/battle-rig-v3/" + file);
      assertFalse(assets.has("assets/p218/runtime-rig-v5/" + file), "stale assets/p218/runtime-rig-v5/" + file);
      assertFalse(assets.has("assets/p218/runtime-rig-v4/" + file), "stale assets/p218/runtime-rig-v4/" + file);
      assertFalse(assets.has("assets/p218/runtime-rig-v3/" + file), "stale assets/p218/runtime-rig-v3/" + file);
      assertFalse(assets.has("assets/p219/battle-rig-v2/" + file), "stale assets/p219/battle-rig-v2/" + file);
    }
    for(final var entry : v5.entrySet()) {
      final String dir = entry.getValue();
      final String stale = dir.replace("runtime-rig-v5", "runtime-rig-v4");
      assertEquals(pathProperty(dir), properties.get(entry.getKey()), entry.getKey());
      for(final String file : files) {
        assertTrue(assets.has(dir + "/" + file), "missing " + dir + "/" + file);
        assertFalse(assets.has(stale + "/" + file), "stale " + stale + "/" + file);
      }
    }
    for(final var entry : v4.entrySet()) {
      final String dir = entry.getValue();
      assertEquals(pathProperty(dir), properties.get(entry.getKey()), entry.getKey());
      for(final String file : files) {
        assertTrue(assets.has(dir + "/" + file), "missing " + dir + "/" + file);
      }
    }
  }
}
