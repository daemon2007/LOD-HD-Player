package legend.game.submap.dartfield;

import com.google.gson.JsonParser;
import legend.game.combat.hd.FieldFamilyCatalog;
import org.junit.jupiter.api.Test;

import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;

import static org.junit.jupiter.api.Assertions.*;

class RosePartialHideTest {
  @Test
  void publishedSettingsKeepPhantomShipRoseHdWhileFullHideStillWins() throws Exception {
    final String assets = System.getProperty("builtinfield.rose.assets");
    final String masks = System.getProperty("fieldparty.ignoreMask");
    try(final var stream = getClass().getResourceAsStream("/legend/game/release/release-catalog-v1.json")) {
      final var catalog = JsonParser.parseReader(new InputStreamReader(stream, StandardCharsets.UTF_8)).getAsJsonObject();
      System.setProperty("fieldparty.ignoreMask", catalog.getAsJsonObject("properties").getAsJsonObject("fieldparty.ignoreMask").get("value").getAsString());
      System.setProperty("builtinfield.rose.assets", "synthetic-unused-assets");
      final var family = FieldFamilyCatalog.forCharacter("rose-field");
      final var replacement = BuiltInPartyField.replacement(family);
      final var form = family.form("rose118");
      assertEquals(17, form.parts());
      assertTrue(replacement.forms().contains(form.id()));
      assertTrue(replacement.keepsBodyThroughPartialHide(form));
      final long every = (1L << 17) - 1;
      final long cabinMask = (1L << 3) | (1L << 4) | (1L << 11) | (1L << 12);
      assertTrue(ImportedPartyFieldDraw.hidesBody(cabinMask, every, every, false));
      assertFalse(ImportedPartyFieldDraw.hidesBody(cabinMask, every, every, replacement.keepsBodyThroughPartialHide(form)));
      assertTrue(ImportedPartyFieldDraw.hidesBody(every, every, every, true));
      assertTrue(ImportedPartyFieldDraw.hidesBody(-1L, every, every, true));
      assertFalse(replacement.keepsBodyThroughPartialHide(family.form("rose121")));
    } finally {
      if(assets == null) System.clearProperty("builtinfield.rose.assets"); else System.setProperty("builtinfield.rose.assets", assets);
      if(masks == null) System.clearProperty("fieldparty.ignoreMask"); else System.setProperty("fieldparty.ignoreMask", masks);
    }
  }
}
