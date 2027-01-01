package legend.game.submap.dartfield;

import legend.core.gte.GsCOORDINATE2;
import legend.core.gte.ModelPart10;
import legend.game.combat.hd.FieldFamilyCatalog;
import legend.game.submap.SubmapObject210;
import legend.game.tmd.TmdObjTable1c;
import legend.game.types.Model124;
import legend.game.unpacker.FileData;
import org.junit.jupiter.api.Test;

import java.util.Arrays;
import java.util.List;
import java.util.Set;

import static org.junit.jupiter.api.Assertions.*;

class FuenoBarTest {
  @Test
  void seatsRequireExactActorFormAndMask() {
    assertTrue(ImportedPartyFieldDraw.fuenoSeat(312, 1, "rose-field/rose121", 0x19818));
    assertTrue(ImportedPartyFieldDraw.fuenoSeat(312, 3, "shana-field/standing", 0x618));
    assertFalse(ImportedPartyFieldDraw.fuenoSeat(290, 1, "rose-field/rose121", 0x19818));
    assertFalse(ImportedPartyFieldDraw.fuenoSeat(312, 1, "rose-field/rose118", 0x19818));
    assertFalse(ImportedPartyFieldDraw.fuenoSeat(312, 1, "shana-field/standing", 0x618));
    assertFalse(ImportedPartyFieldDraw.fuenoSeat(312, 3, "shana-field/standing", 0x619));
    assertFalse(ImportedPartyFieldDraw.fuenoSeat(312, 1, "rose-field/rose121", -1L));
  }

  private static ModelPart10 part(final boolean planes) {
    final var data = new FileData(new byte[256]);
    if(planes) {
      data.writeInt(4, 18);
      data.writeInt(0x14, 6);
      data.writeInt(0x10, 32);
      for(int i = 0; i < 6; i++) data.writeInt(32 + 32 * i, 0x2c000000);
    }
    final var part = new ModelPart10();
    part.coord2_04 = new GsCOORDINATE2();
    part.tmd_08 = new TmdObjTable1c("synthetic", data, data);
    return part;
  }

  @Test
  void onlyAnAlreadyPosedKongolCanReplaceTheStandIn() throws Exception {
    final var family = FieldFamilyCatalog.forCharacter("kongol-field");
    final var form = family.form("standing");
    final var body = new ImportedPartyFieldDraw.Body() {
      int updates, draws, deletes;
      public void update(Model124 model, int cut, int scene, int slot) {
        assertEquals(17, model.modelParts_00.length);
        this.updates++;
      }
      public void queue(SubmapObject210 owner) { this.draws++; }
      public void delete() { this.deletes++; }
    };
    final var replacement = new ImportedPartyFieldDraw.Replacement() {
      public FieldFamilyCatalog.Family family() { return family; }
      public Set<String> forms() { return Set.of(form.id()); }
      public ImportedPartyFieldDraw.Body create(FieldFamilyCatalog.Form ignored) { return body; }
    };
    final var draw = new ImportedPartyFieldDraw(() -> List.of(replacement), tables -> form.fingerprint());
    final var owner = new SubmapObject210("Kongol");
    owner.sobjIndex_130 = owner.sobjIndex_12e = 6;
    final var model = owner.model_00;
    model.nativeModelSha256 = form.modelSha256();
    model.modelParts_00 = new ModelPart10[17];
    Arrays.setAll(model.modelParts_00, i -> part(false));
    draw.preRender(16, owner, false, 312, 4);
    draw.postRender(16);
    owner.sobjIndex_12e = 11;
    model.nativeModelSha256 = "1387775b20ad580434a3da51d72759eddb7c11eedfc4d5395d8e870cee5ea970";
    model.modelParts_00 = new ModelPart10[] {part(true)};
    for(int i = 0; i < 3; i++) {
      draw.preRender(16, owner, false, 312, 4);
      assertEquals(-1L, model.partInvisible_f4);
      draw.postRender(16);
      assertEquals(0, model.partInvisible_f4);
    }
    assertEquals(1, body.updates);
    assertEquals(4, body.draws);
    model.partInvisible_f4 = 1;
    draw.preRender(16, owner, false, 312, 4);
    draw.postRender(16);
    assertEquals(1, model.partInvisible_f4);
    model.partInvisible_f4 = 0;
    final String sha = model.nativeModelSha256;
    model.nativeModelSha256 = "other";
    draw.preRender(16, owner, false, 312, 4);
    draw.postRender(16);
    model.nativeModelSha256 = sha;
    draw.preRender(16, owner, false, 312, 4);
    draw.postRender(16);
    draw.clear();
    assertEquals(4, body.draws);
    assertEquals(1, body.deletes);
  }
}
