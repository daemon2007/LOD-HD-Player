package legend.game.posestudio;

import com.google.gson.Gson;
import com.google.gson.GsonBuilder;
import com.google.gson.Strictness;
import legend.core.gte.ModelPart10;
import legend.game.npc.NpcAnalysisProfile;
import legend.game.npc.NpcTargetSnapshot;
import legend.game.submap.NpcFieldDraw;
import legend.game.types.Model124;
import org.joml.Matrix3d;
import org.joml.Vector3d;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import static legend.game.npc.NpcTargetSnapshot.Provenance.VERIFIED_RETAIL;
import static org.junit.jupiter.api.Assertions.*;

/**
 * The confirmed-by-inspection route, two-clip bodies, covered parts, extra reference clips and declared missing roles.
 * The synthetic skeleton is rigid in every clip unless a test slides one link on purpose.
 */
class NpcAcceptanceTest {
  private static final String[] ROLES = {"Hips", "Spine1", "Neck",
    "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot",
    "LeftArm", "LeftForeArm", "LeftHand", "RightArm", "RightForeArm", "RightHand"};
  private static final int[] PARENT = {-1, 0, 1, 0, 3, 4, 0, 6, 7, 1, 9, 10, 1, 12, 13};
  /** Rest positions (x, y) with native up being -y, times SCALE so that rounding to shorts is negligible. */
  private static final int[][] REST = {{0, -50}, {0, -65}, {0, -80}, {8, -48}, {8, -28}, {8, -8}, {-8, -48}, {-8, -28},
    {-8, -8}, {14, -76}, {20, -62}, {24, -48}, {-14, -76}, {-20, -62}, {-24, -48}};
  private static final int SCALE = 10;
  private static final double HEIGHT = 72.0 * SCALE;
  private static final String SHA = "0".repeat(64);
  private static final String MODEL = "212dfd5f315dc3a7bf20519bb16f6519e98ff799f8e09a3037ff190521321d4f";
  private static final String TIM = "219e053286081147855f85bebf357173963dd433db4ced89577a15f7e9ad06b1";
  private static final String SCRIPT = "c".repeat(64);
  private static final Gson JSON = new GsonBuilder().setStrictness(Strictness.STRICT).create();
  private static final Map<String, String> FEET = Map.of("LeftFoot", "LeftLeg", "RightFoot", "RightLeg");

  // ---- synthetic body

  /** A skeleton with some roles missing. Part numbers follow role order among the present roles. */
  private record Body(Map<String, String> missing, int[] partOf, int parts) {
    static Body of(final Map<String, String> missing) {
      final int[] partOf = new int[ROLES.length];
      int next = 0;
      for(int role = 0; role < ROLES.length; role++) partOf[role] = missing.containsKey(ROLES[role]) ? -1 : next++;
      return new Body(missing, partOf, next);
    }

    Map<String, Integer> drivers() {
      final var map = new HashMap<String, Integer>();
      for(int role = 0; role < ROLES.length; role++) if(this.partOf[role] >= 0) map.put(ROLES[role], this.partOf[role]);
      return map;
    }

    double[][][] vertices() {
      final var vertices = new double[this.parts][][];
      for(int part = 0; part < this.parts; part++) vertices[part] = new double[][]{{0, 0, 0}};
      return vertices;
    }

    int effectiveParent(final int role) {
      int parent = PARENT[role];
      while(parent >= 0 && this.partOf[parent] < 0) parent = PARENT[parent];
      return parent;
    }

    /**
     * One clip. {@code angles[key][role]} are the local z turns in 1/4096 of a turn. {@code slide} moves a role's origin
     * in its parent's frame by that many units on every key but the first (0 for none).
     */
    StudioNativeReference.NativeClip clip(final int slot, final int[][] angles, final Map<String, Double> slide) {
      final var clip = new StudioNativeReference.NativeClip();
      clip.slot = slot;
      clip.sha256 = String.format("%064x", slot + 1);
      clip.partCount = this.parts;
      clip.poses = new short[angles.length][this.parts][6];
      for(int key = 0; key < angles.length; key++) {
        final double[] absolute = new double[ROLES.length];
        final var position = new Vector3d[ROLES.length];
        for(int role = 0; role < ROLES.length; role++) {
          if(this.partOf[role] < 0) continue;
          final int parent = this.effectiveParent(role);
          final double local = angles[key][role] * 2 * Math.PI / 4096;
          if(parent < 0) {
            absolute[role] = local;
            position[role] = new Vector3d(REST[role][0] * SCALE, REST[role][1] * SCALE, 0);
          } else {
            absolute[role] = absolute[parent] + local;
            final var offset = new Vector3d((REST[role][0] - REST[parent][0]) * SCALE, (REST[role][1] - REST[parent][1]) * SCALE, 0);
            // A torso fused down to the elbows has low forearm pivots at the belt.
            if(parent == 0 && ROLES[role].endsWith("ForeArm")) offset.y = 0;
            if(key > 0 && slide.containsKey(ROLES[role])) offset.x += slide.get(ROLES[role]);
            position[role] = new Matrix3d().rotationZ(absolute[parent]).transform(offset).add(position[parent]);
          }
          final short[] transform = clip.poses[key][this.partOf[role]];
          transform[2] = (short)Math.round(absolute[role] * 4096 / (2 * Math.PI));
          transform[3] = (short)Math.round(position[role].x);
          transform[4] = (short)Math.round(position[role].y);
        }
      }
      return clip;
    }
  }

  private static int[][] swing(final int arm, final int elbow, final int thigh, final int knee) {
    final int[][] angles = new int[2][ROLES.length];
    final int[] key = angles[1];
    key[9] = arm; key[10] = elbow; key[3] = thigh; key[4] = knee;
    key[12] = -arm; key[13] = -elbow; key[6] = -thigh; key[7] = knee;
    return angles;
  }

  private static StudioNativeReference.NativeClip walk(final Body body, final int slot, final Map<String, Double> slide) {
    return body.clip(slot, swing(300, 400, -300, 400), slide);
  }

  private static StudioNativeReference.NativeClip run(final Body body, final int slot, final Map<String, Double> slide) {
    return body.clip(slot, swing(-250, 350, 280, 380), slide);
  }

  private static StudioNativeReference.NativeClip idle(final Body body, final int slot, final Map<String, Double> slide) {
    return body.clip(slot, swing(150, 260, 140, 260), slide);
  }

  private static final Body FULL = Body.of(Map.of());

  // ---- gap 1: confirmed by inspection

  @Test void inspectionAcceptsARigidBodyAndNeverReturnsAutomatic() {
    final var result = StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), List.of(walk(FULL, 1, Map.of()), run(FULL, 0, Map.of())),
      List.of(idle(FULL, 2, Map.of())), 0, true, FULL.drivers(), null);
    assertEquals(StudioNpcAnalyzer.Outcome.MANUAL_CONFIRMATION, result.outcome(), result.reasons().toString());
    final var inspection = result.inspection();
    assertEquals(NpcAnalysisProfile.INSPECTION_ROUTE, inspection.route());
    assertEquals(StudioNpcAnalyzer.ppm(StudioNpcAnalyzer.INSPECTED_MAX_RESIDUAL), inspection.limitPpm());
    assertTrue(inspection.heldOutClip());
    assertEquals(3, inspection.clipCount());
    assertTrue(inspection.maxResidualPpm() < 20_000, "a rigid body measures nearly nothing: " + inspection.maxResidualPpm());
    assertEquals(14, inspection.residualsPpm().size());
  }

  @Test void aResidualAboveTheAutomaticLimitIsRecordedNotRefused() {
    final double slide = 0.5 * (StudioNpcAttachmentEvidence.MAX_AUTOMATIC_RESIDUAL + StudioNpcAnalyzer.INSPECTED_MAX_RESIDUAL) * HEIGHT;
    final var held = walk(FULL, 2, Map.of("LeftFoot", slide));
    final var fit = List.of(walk(FULL, 1, Map.of()), run(FULL, 0, Map.of()));
    final var inspected = StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), fit, List.of(held), 0, true, FULL.drivers(), null);
    assertEquals(StudioNpcAnalyzer.Outcome.MANUAL_CONFIRMATION, inspected.outcome(), inspected.reasons().toString());
    assertTrue(inspected.inspection().maxResidualPpm() > 30_000);
    assertTrue(inspected.reasons().stream().anyMatch(r -> r.contains("LeftFoot") && r.contains("0.03H")));
    // The automatic limit for the ordinary routes did not move: the same data and map still abstain there.
    final var ordinary = StudioNpcAnalyzer.analyze(FULL.vertices(), fit, List.of(held), 0, true, true, FULL.drivers());
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN, ordinary.outcome());
    assertEquals(0.03, StudioNpcAttachmentEvidence.MAX_AUTOMATIC_RESIDUAL);
    assertTrue(ordinary.reasons().stream().anyMatch(r -> r.contains("0.03H for LeftFoot")));
  }

  @Test void inspectionReportsBothSlidingFeet() {
    final double slide = 0.15 * HEIGHT;
    final var result = StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), List.of(walk(FULL, 1, Map.of()), run(FULL, 0, Map.of())),
      List.of(walk(FULL, 2, Map.of("LeftFoot", slide, "RightFoot", slide))), 0, true, FULL.drivers(), null);
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN, result.outcome());
    for(final String foot : FEET.keySet()) assertTrue(result.reasons().stream().anyMatch(reason -> reason.contains(foot)));
    assertNull(result.inspection());
  }

  @Test void aResidualAboveTheHardLimitIsRefused() {
    final double slide = 1.5 * StudioNpcAnalyzer.INSPECTED_MAX_RESIDUAL * HEIGHT;
    final var result = StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), List.of(walk(FULL, 1, Map.of()), run(FULL, 0, Map.of())),
      List.of(walk(FULL, 2, Map.of("RightFoot", slide))), 0, true, FULL.drivers(), null);
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN, result.outcome());
    assertNull(result.inspection());
    assertTrue(result.reasons().getFirst().contains("RightFoot"), result.reasons().toString());
    assertTrue(result.reasons().getFirst().contains("inspection limit"));
  }

  @Test void strictInspectionEvidence() {
    final var values = new HashMap<String, Integer>();
    final String route = NpcAnalysisProfile.INSPECTION_ROUTE;
    assertThrows(IllegalArgumentException.class, () -> new NpcAnalysisProfile.Inspection(route, 80000, 0, 2, false, values));
    FULL.drivers().keySet().forEach(role -> values.put(role, 3));
    values.remove("Hips");
    assertThrows(IllegalArgumentException.class, () -> new NpcAnalysisProfile.Inspection(route, 80001, 3, 2, false, values));
    assertThrows(IllegalArgumentException.class, () -> new NpcAnalysisProfile.Inspection(route, 80000, 2, 2, false, values));
    values.put("Unknown", 1);
    assertThrows(IllegalArgumentException.class, () -> new NpcAnalysisProfile.Inspection(route, 80000, 3, 2, false, values));
    values.remove("Unknown");
    final var profile = JSON.toJsonTree(profile(FULL, List.of(), Map.of(), null, null)).getAsJsonObject();
    profile.add("inspection", JSON.toJsonTree(new NpcAnalysisProfile.Inspection(route, 80000, 3, 2, false, values)));
    profile.getAsJsonObject("inspection").getAsJsonObject("residualsPpm").remove("Neck");
    assertThrows(RuntimeException.class, () -> JSON.fromJson(profile, NpcAnalysisProfile.class));
  }

  @Test void automaticDisallowsManualFields() {
    final var body = Body.of(FEET);
    final var evidence = StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), List.of(walk(FULL, 1, Map.of()),
      run(FULL, 0, Map.of())), List.of(), 0, true, FULL.drivers(), null).inspection();
    for(final var candidate : List.of(profile(body, List.of(), FEET, null, null),
      profile(FULL, List.of(15), Map.of(), List.of(15), null),
      profile(FULL, List.of(), Map.of(), null, List.of(new NpcAnalysisProfile.ReferenceClip("a".repeat(64), 1))),
      profile(FULL, List.of(), Map.of(), null, null))) {
      final var json = JSON.toJsonTree(candidate).getAsJsonObject();
      if(candidate.missingRoles() == null && candidate.coveredParts() == null && candidate.extraReferences() == null)
        json.add("inspection", JSON.toJsonTree(evidence));
      json.addProperty("disposition", "AUTOMATIC");
      assertThrows(RuntimeException.class, () -> JSON.fromJson(json, NpcAnalysisProfile.class));
    }
  }

  @Test void theLimitIsHardAndSeparateFromTheAutomaticOne() {
    assertTrue(StudioNpcAnalyzer.INSPECTED_MAX_RESIDUAL > StudioNpcAttachmentEvidence.MAX_AUTOMATIC_RESIDUAL);
    assertTrue(StudioNpcAnalyzer.INSPECTED_MAX_RESIDUAL <= 0.10, "a link that wanders a tenth of the body is not a skeleton link");
    // An inspection record claiming more than its own limit cannot exist.
    assertThrows(IllegalArgumentException.class, () -> new NpcAnalysisProfile.Inspection(NpcAnalysisProfile.INSPECTION_ROUTE,
      80_000, 90_000, 3, true, Map.of("LeftFoot", 90_000)));
    assertThrows(IllegalArgumentException.class, () -> new NpcAnalysisProfile.Inspection("manual", 80_000, 50_000, 3, true, Map.of()));
  }

  @Test void wrongPartMapsAreRefused() {
    final var fit = List.of(walk(FULL, 1, Map.of()), run(FULL, 0, Map.of()));
    final var held = List.of(idle(FULL, 2, Map.of()));
    final var swapped = new HashMap<>(FULL.drivers());
    swapped.put("LeftArm", FULL.drivers().get("RightArm"));
    swapped.put("RightArm", FULL.drivers().get("LeftArm"));
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), fit, held, 0, true, swapped, null).outcome());
    // The same map with the sides the wrong way round.
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), fit, held, 0, false, FULL.drivers(), null).outcome());
    // A repeated part, an out-of-range part and an incomplete map.
    final var repeated = new HashMap<>(FULL.drivers());
    repeated.put("LeftHand", repeated.get("LeftForeArm"));
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), fit, held, 0, true, repeated, null).outcome());
    final var outside = new HashMap<>(FULL.drivers());
    outside.put("Neck", 99);
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), fit, held, 0, true, outside, null).outcome());
    final var incomplete = new HashMap<>(FULL.drivers());
    incomplete.remove("Neck");
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), fit, held, 0, true, incomplete, null).outcome());
    // A leg that shows no independent movement is not an articulated biped.
    final var stiff = new int[2][ROLES.length];
    final var stillLegs = StudioNpcAnalyzer.analyzeInspected(FULL.vertices(),
      List.of(FULL.clip(1, stiff, Map.of()), FULL.clip(0, stiff.clone(), Map.of("Hips", 0.0))), List.of(), 0, true, FULL.drivers(), null);
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN, stillLegs.outcome());
  }

  // ---- gap 2: two clips

  @Test void twoClipsAreEnoughAndTheRecordSaysThereWasNoHeldOutClip() {
    final var two = List.of(walk(FULL, 1, Map.of()), run(FULL, 0, Map.of()));
    final var result = StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), two, List.of(), 0, true, FULL.drivers(), null);
    assertEquals(StudioNpcAnalyzer.Outcome.MANUAL_CONFIRMATION, result.outcome(), result.reasons().toString());
    assertFalse(result.inspection().heldOutClip());
    assertEquals(2, result.inspection().clipCount());
    assertTrue(result.reasons().contains("No held-out clip existed"));
    // The ordinary routes still need a held-out clip.
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyze(FULL.vertices(), two, List.of(), 0, true, true, FULL.drivers()).outcome());
    // One clip is never enough, and the two must be distinct motions.
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), List.of(two.getFirst()), List.of(), 0, true, FULL.drivers(), null).outcome());
    final var twin = walk(FULL, 7, Map.of());
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), List.of(two.getFirst(), twin), List.of(), 0, true, FULL.drivers(), null).outcome());
  }

  @Test void twoClipsStillRefuseALinkThatSlidesBetweenThem() {
    final var slid = run(FULL, 0, Map.of("LeftHand", 1.5 * StudioNpcAnalyzer.INSPECTED_MAX_RESIDUAL * HEIGHT));
    final var result = StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), List.of(walk(FULL, 1, Map.of()), slid), List.of(), 0, true,
      FULL.drivers(), null);
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN, result.outcome());
  }

  // ---- missing roles from Studio

  @Test void aShortBodyIsAnalyzedOnlyWithDeclaredMissingRoles() {
    final var robed = Body.of(FEET);
    assertEquals(13, robed.parts());
    final var fit = List.of(walk(robed, 1, Map.of()), run(robed, 0, Map.of()));
    final var held = List.of(idle(robed, 2, Map.of()));
    final var declared = StudioNpcAnalyzer.analyze(robed.vertices(), fit, held, 0, true, true, robed.drivers(), FEET);
    assertEquals(StudioNpcAnalyzer.Outcome.MANUAL_CONFIRMATION, declared.outcome(), declared.reasons().toString());
    assertEquals(robed.partOf[4], declared.proposal().drivers().get("LeftFoot"), "the foot moves with its shin");
    assertFalse(declared.reasons().contains("Confirm retention of each unassigned part"));
    // Undeclared, or declared without a part map, or by the old signature: refused as before.
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyze(robed.vertices(), fit, held, 0, true, true, robed.drivers()).outcome());
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyze(robed.vertices(), fit, held, 0, true, true, null, FEET).outcome());
    // A role a body may never lack cannot be declared missing.
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN, StudioNpcAnalyzer.analyze(robed.vertices(), fit, held, 0, true, true,
      robed.drivers(), Map.of("Neck", "Hips")).outcome());
    // The inspection route takes the same declaration.
    final var inspected = StudioNpcAnalyzer.analyzeInspected(robed.vertices(), fit, List.of(), 0, true, robed.drivers(), FEET);
    assertEquals(StudioNpcAnalyzer.Outcome.MANUAL_CONFIRMATION, inspected.outcome(), inspected.reasons().toString());
  }

  @Test void missingArmsFollowNearestPresentTorso() {
    final var invalid = Map.of("LeftArm", "Hips", "RightArm", "Hips");
    assertFalse(NpcAnalysisProfile.validMissingRoles(invalid));
    assertThrows(IllegalArgumentException.class, () -> profile(Body.of(invalid), List.of(), invalid, null, null));
    for(final var missing : List.of(Map.of("LeftArm", "Spine1", "RightArm", "Spine1"),
      Map.of("LeftArm", "Hips", "RightArm", "Hips", "Spine1", "Hips",
        "LeftHand", "LeftForeArm", "RightHand", "RightForeArm"))) {
      final var body = Body.of(missing);
      final var result = StudioNpcAnalyzer.analyzeInspected(body.vertices(),
        List.of(walk(body, 1, Map.of()), run(body, 0, Map.of())), List.of(), 0, true, body.drivers(), missing);
      assertEquals(StudioNpcAnalyzer.Outcome.MANUAL_CONFIRMATION, result.outcome(), result.reasons().toString());
      assertEquals(result.proposal().drivers().get(missing.get("LeftArm")), result.proposal().drivers().get("LeftArm"));
      assertFalse(result.inspection().residualsPpm().containsKey("LeftArm"));
      assertTrue(result.inspection().residualsPpm().containsKey("LeftForeArm"));
    }
  }

  @Test void aMissingSpineIsCarriedByTheHips() {
    final var missing = Map.of("Spine1", "Hips");
    final var body = Body.of(missing);
    assertEquals(14, body.parts());
    final var result = StudioNpcAnalyzer.analyze(body.vertices(), List.of(walk(body, 1, Map.of()), run(body, 0, Map.of())),
      List.of(idle(body, 2, Map.of())), 0, true, true, body.drivers(), missing);
    assertEquals(StudioNpcAnalyzer.Outcome.MANUAL_CONFIRMATION, result.outcome(), result.reasons().toString());
    assertEquals(result.proposal().drivers().get("Hips"), result.proposal().drivers().get("Spine1"));
  }

  private static void raiseLegs(final Body body, final StudioNativeReference.NativeClip clip, final int units) {
    for(final var key : clip.poses) {
      for(final int role : new int[]{3, 4, 5, 6, 7, 8}) {
        if(body.partOf[role] >= 0) key[body.partOf[role]][4] -= (short)units;
      }
    }
  }

  @Test void aLegPivotJustAboveTheHipsIsAcceptedOnlyForADeclaredMap() {
    // The grey-robe woman: the leg pivot sits a little above the hip pivot (here 0.019H above it).
    final int raise = (int)Math.round(0.045 * HEIGHT);
    final var fit = List.of(walk(FULL, 1, Map.of()), run(FULL, 0, Map.of()));
    final var held = List.of(idle(FULL, 2, Map.of()));
    for(final var clip : List.of(fit.get(0), fit.get(1), held.get(0))) raiseLegs(FULL, clip, raise);
    // The ordinary manual route keeps the strict original test and refuses it.
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyze(FULL.vertices(), fit, held, 0, true, true, FULL.drivers()).outcome());
    // A declared map (inspection) or a declared missing role gets a little slack.
    assertEquals(StudioNpcAnalyzer.Outcome.MANUAL_CONFIRMATION,
      StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), fit, held, 0, true, FULL.drivers(), null).outcome());
    final var missing = Map.of("Spine1", "Hips");
    final var robed = Body.of(missing);
    final var robedFit = List.of(walk(robed, 1, Map.of()), run(robed, 0, Map.of()));
    final var robedHeld = List.of(idle(robed, 2, Map.of()));
    for(final var clip : List.of(robedFit.get(0), robedFit.get(1), robedHeld.get(0))) raiseLegs(robed, clip, raise);
    final var declared = StudioNpcAnalyzer.analyze(robed.vertices(), robedFit, robedHeld, 0, true, true, robed.drivers(), missing);
    assertEquals(StudioNpcAnalyzer.Outcome.MANUAL_CONFIRMATION, declared.outcome(), declared.reasons().toString());
    // But not a leg that sits far above the hips.
    final var far = List.of(walk(FULL, 1, Map.of()), run(FULL, 0, Map.of()));
    for(final var clip : far) raiseLegs(FULL, clip, (int)Math.round(0.2 * HEIGHT));
    assertEquals(StudioNpcAnalyzer.Outcome.ABSTAIN,
      StudioNpcAnalyzer.analyzeInspected(FULL.vertices(), far, List.of(), 0, true, FULL.drivers(), null).outcome());
  }

  // ---- profile fields

  private static StudioCharacterMapper.Mapping joints() {
    final var mapping = new StudioCharacterMapper.Mapping();
    mapping.role = new int[40];
    for(int j = 0; j < 40; j++) mapping.role[j] = j % 15;
    return mapping;
  }

  private static NpcAnalysisProfile profile(final Body body, final List<Integer> retained, final Map<String, String> missing,
                                            final List<Integer> covered,
                                            final List<NpcAnalysisProfile.ReferenceClip> extra) {
    final var drivers = body.drivers();
    return new NpcAnalysisProfile(NpcAnalysisProfile.VERSION, SHA, SHA, body.parts() + retained.size(), SHA, SHA, 0,
      NpcAnalysisProfile.Disposition.MANUALLY_CONFIRMED, drivers, retained, Collections.nCopies(40, 0),
      missing.isEmpty() ? null : missing, covered, extra, null);
  }

  @Test void profileBuilderCarriesEveryDeclarationAndComputesJointDriversThroughCarriers() throws IOException {
    final var robed = Body.of(FEET);
    final var fit = List.of(walk(robed, 1, Map.of()), run(robed, 0, Map.of()));
    final var result = StudioNpcAnalyzer.analyzeInspected(robed.vertices(), fit, List.of(idle(robed, 2, Map.of())), 0, true,
      robed.drivers(), FEET);
    final var extra = List.of(new NpcAnalysisProfile.ReferenceClip("a".repeat(64), 3));
    final var profile = StudioNpcAnalyzer.profile(new byte[]{1}, robed.vertices(), fit.getFirst(), 0, result, robed.drivers(), List.of(),
      SHA, joints(), FEET, null, extra);
    assertEquals(FEET, profile.missing());
    assertEquals(NpcAnalysisProfile.Disposition.MANUALLY_CONFIRMED, profile.disposition());
    assertEquals(result.inspection(), profile.inspection());
    assertEquals(extra, profile.extraReferences());
    // The joints of a role the body lacks follow its carrier's part.
    for(int j = 0; j < 40; j++) assertEquals(profile.driverOf(StudioCharacterMapper.ROLES[j % 15]), profile.jointDrivers().get(j));
    final int leftFoot = java.util.Arrays.asList(StudioCharacterMapper.ROLES).indexOf("LeftFoot");
    assertEquals(robed.partOf[4], profile.jointDrivers().get(leftFoot), "a missing foot's joint follows the shin's part");
    assertEquals(profile, JSON.fromJson(JSON.toJson(profile), NpcAnalysisProfile.class));
    // An automatic profile can declare none of these, and a refused result makes no profile at all.
    assertThrows(IOException.class, () -> StudioNpcAnalyzer.profile(new byte[]{1}, robed.vertices(), fit.getFirst(), 0,
      new StudioNpcAnalyzer.Result(StudioNpcAnalyzer.Outcome.AUTOMATIC, result.proposal(), null, List.of(), Map.of()), null,
      List.of(), SHA, joints(), FEET, null, null));
    final var refused = StudioNpcAnalyzer.analyzeInspected(robed.vertices(), fit, List.of(), 0, false, robed.drivers(), FEET);
    assertThrows(IOException.class, () -> StudioNpcAnalyzer.profile(new byte[]{1}, robed.vertices(), fit.getFirst(), 0, refused,
      robed.drivers(), List.of(), SHA, joints(), FEET, null, null));
  }

  // Strict v1 readers compare the original JSON with the fields they can re-serialize.
  private record LegacyProfile(String version, String modelSha, String layoutSha, int partCount,
                               String evidenceSha, String referenceClipSha, int referenceKey, String disposition,
                               Map<String, Integer> drivers, List<Integer> retainedParts, List<Integer> jointDrivers) { }

  @Test void olderReaderRejectsNewFieldsWithoutVersionChange() throws Exception {
    final var parse = legend.game.npc.NpcRegistry.class.getDeclaredMethod("parse", byte[].class, Class.class);
    parse.setAccessible(true);
    final var plain = profile(FULL, List.of(15), Map.of(), null, null);
    final var extended = profile(FULL, List.of(15), Map.of(), List.of(15), null);
    assertEquals("npc-biped-analysis-v1", plain.version());
    assertEquals(plain.version(), extended.version());
    assertNotNull(parse.invoke(null, JSON.toJson(plain).getBytes(java.nio.charset.StandardCharsets.UTF_8), LegacyProfile.class));
    final var bytes = JSON.toJson(extended).getBytes(java.nio.charset.StandardCharsets.UTF_8);
    assertEquals(extended, parse.invoke(null, bytes, NpcAnalysisProfile.class));
    final var error = assertThrows(java.lang.reflect.InvocationTargetException.class,
      () -> parse.invoke(null, bytes, LegacyProfile.class));
    assertInstanceOf(IOException.class, error.getCause());
    assertTrue(error.getCause().getMessage().contains("Unexpected or missing"));
  }

  @Test void oldProfilesKeepTheirBytesAndMeaning() {
    final var old = profile(FULL, List.of(), Map.of(), null, null);
    final String text = JSON.toJson(old);
    for(final String field : List.of("coveredParts", "extraReferences", "inspection", "missingRoles")) {
      assertFalse(text.contains(field), field + " must not appear in an old-style profile");
    }
    assertEquals(old, JSON.fromJson(text, NpcAnalysisProfile.class));
    assertTrue(old.covered().isEmpty());
    assertEquals(List.of(new NpcAnalysisProfile.ReferenceClip(SHA, 0)), old.references());
    assertEquals(0, old.referenceKeyFor(SHA));
    assertEquals(-1, old.referenceKeyFor("b".repeat(64)));
    // Empty lists mean "none" and write nothing.
    assertEquals(old, profile(FULL, List.of(), Map.of(), List.of(), List.of()));
    // The eleven- and twelve-argument constructors still build the same profile.
    assertEquals(old, new NpcAnalysisProfile(NpcAnalysisProfile.VERSION, SHA, SHA, 15, SHA, SHA, 0,
      NpcAnalysisProfile.Disposition.MANUALLY_CONFIRMED, FULL.drivers(), List.of(), Collections.nCopies(40, 0)));
  }

  @Test void coveredPartsMustBeDistinctRetainedParts() {
    assertEquals(List.of(15), profile(FULL, List.of(15, 16), Map.of(), List.of(15), null).covered());
    assertThrows(IllegalArgumentException.class, () -> profile(FULL, List.of(15, 16), Map.of(), List.of(17), null));
    assertThrows(IllegalArgumentException.class, () -> profile(FULL, List.of(15, 16), Map.of(), List.of(15, 15), null));
    // A driver is not a retained part, so it cannot be listed as covered.
    assertThrows(IllegalArgumentException.class, () -> profile(FULL, List.of(15, 16), Map.of(), List.of(3), null));
  }

  @Test void extraReferencesMustBeDistinctValidAndFew() {
    final var one = new NpcAnalysisProfile.ReferenceClip("a".repeat(64), 2);
    final var profile = profile(FULL, List.of(), Map.of(), null, List.of(one));
    assertEquals(List.of(new NpcAnalysisProfile.ReferenceClip(SHA, 0), one), profile.references());
    assertEquals(2, profile.referenceKeyFor("a".repeat(64)));
    assertThrows(IllegalArgumentException.class, () -> profile(FULL, List.of(), Map.of(), null, List.of(one, one)));
    assertThrows(IllegalArgumentException.class, () -> profile(FULL, List.of(), Map.of(), null,
      List.of(new NpcAnalysisProfile.ReferenceClip(SHA, 1))));
    assertThrows(IllegalArgumentException.class, () -> profile(FULL, List.of(), Map.of(), null,
      List.of(new NpcAnalysisProfile.ReferenceClip("short", 1))));
    assertThrows(IllegalArgumentException.class, () -> profile(FULL, List.of(), Map.of(), null,
      List.of(new NpcAnalysisProfile.ReferenceClip("a".repeat(64), -1))));
    final var many = new ArrayList<NpcAnalysisProfile.ReferenceClip>();
    for(int i = 0; i <= NpcAnalysisProfile.MAX_EXTRA_REFERENCES; i++) many.add(new NpcAnalysisProfile.ReferenceClip(String.format("%064x", i + 1), 0));
    assertThrows(IllegalArgumentException.class, () -> profile(FULL, List.of(), Map.of(), null, many));
  }

  // ---- gap 4: extra reference clips

  @Test void anExtraReferenceMustBeUprightAndCloseToTheFirst() {
    final var primary = walk(FULL, 1, Map.of());
    final var other = run(FULL, 0, Map.of());
    final var drivers = FULL.drivers();
    assertNull(StudioNpcAnalyzer.checkExtraReference(primary, 0, other, 0, drivers, null, FULL.vertices()));
    // A key far into a swing differs too much from the primary rest pose.
    assertNotNull(StudioNpcAnalyzer.checkExtraReference(primary, 0, other, 1, drivers, null, FULL.vertices()));
    // Not upright: the neck below the hips.
    final var fallen = FULL.clip(5, new int[2][ROLES.length], Map.of());
    fallen.poses[0][FULL.partOf[2]][4] = (short)(fallen.poses[0][FULL.partOf[0]][4] + 100);
    assertEquals("Extra reference pose is not upright with both feet below the hips",
      StudioNpcAnalyzer.checkExtraReference(primary, 0, fallen, 0, drivers, null, FULL.vertices()));
    // Wrong body, bad key, bpe clip.
    final var robed = Body.of(FEET);
    assertNotNull(StudioNpcAnalyzer.checkExtraReference(primary, 0, walk(robed, 3, Map.of()), 0, drivers, null, FULL.vertices()));
    assertNotNull(StudioNpcAnalyzer.checkExtraReference(primary, 0, other, 9, drivers, null, FULL.vertices()));
    other.bpe = true;
    assertNotNull(StudioNpcAnalyzer.checkExtraReference(primary, 0, other, 0, drivers, null, FULL.vertices()));
    // A shifted pose passes only within the limit.
    final var shifted = run(FULL, 4, Map.of());
    for(final var part : shifted.poses[0]) part[3] += (short)(0.5 * StudioNpcAnalyzer.EXTRA_REFERENCE_MAX_SHIFT * HEIGHT);
    assertNull(StudioNpcAnalyzer.checkExtraReference(primary, 0, shifted, 0, drivers, null, FULL.vertices()));
    for(final var part : shifted.poses[0]) part[3] += (short)(2 * StudioNpcAnalyzer.EXTRA_REFERENCE_MAX_SHIFT * HEIGHT);
    assertNotNull(StudioNpcAnalyzer.checkExtraReference(primary, 0, shifted, 0, drivers, null, FULL.vertices()));
  }

  // ---- gap 3: leftover parts

  private static Model124 model(final long invisible, final int parts) {
    final var model = new Model124("npc");
    model.nativeModelSha256 = MODEL;
    model.modelParts_00 = new ModelPart10[parts];
    model.partInvisible_f4 = invisible;
    return model;
  }

  private static final NpcTargetSnapshot LIVE =
    new NpcTargetSnapshot(3, 3, 1, 203, 0, 66, 0, SCRIPT, MODEL, TIM, VERIFIED_RETAIL, false, false, false);

  private static NpcAnalysisProfile withRetained(final List<Integer> covered) {
    final var drivers = FULL.drivers();
    return new NpcAnalysisProfile(NpcAnalysisProfile.VERSION, MODEL, MODEL, 17, MODEL, MODEL, 0,
      NpcAnalysisProfile.Disposition.MANUALLY_CONFIRMED, drivers, List.of(15, 16), Collections.nCopies(40, 0),
      null, covered, null, null);
  }

  @Test void aCoveredPartIsHiddenOnlyWhileTheHdBodyIsDrawnAndAnUndeclaredPropStaysVisible() {
    final var draw = new NpcFieldDraw(withRetained(List.of(15)));
    final var model = model(0, 17);
    // Part 15 (cape) is covered, part 16 (a held prop) is not: it keeps drawing natively beside the HD body.
    assertTrue(draw.render(model, LIVE, () -> true, () -> assertEquals(0xffffL, model.partInvisible_f4)));
    assertEquals(0, model.partInvisible_f4, "the native mask is restored afterwards");
    // When the HD body is not drawn, the covered part is drawn natively with the rest of the original.
    assertFalse(draw.render(model, LIVE, () -> false, () -> assertEquals(0, model.partInvisible_f4)));
    assertFalse(draw.render(model, null, () -> fail("no target"), () -> assertEquals(0, model.partInvisible_f4)));
    // A covered part that the script already hid does not stop the HD body, and stays hidden.
    final var scripted = model(1L << 15, 17);
    assertTrue(draw.render(scripted, LIVE, () -> true, () -> assertEquals(0xffffL, scripted.partInvisible_f4)));
    assertEquals(1L << 15, scripted.partInvisible_f4);
    // A driver the script hid still stops the HD body, as before.
    final var partial = model(1, 17);
    assertFalse(draw.render(partial, LIVE, () -> fail("Partial hide"), () -> assertEquals(1, partial.partInvisible_f4)));
    // A failure while the native pass runs restores the mask.
    assertFalse(new NpcFieldDraw(withRetained(List.of(15))).render(scripted, LIVE, () -> { throw new IllegalStateException(); },
      () -> assertEquals(1L << 15, scripted.partInvisible_f4)));
    assertEquals(1L << 15, scripted.partInvisible_f4);
    assertThrows(IllegalStateException.class, () -> draw.render(model, LIVE, () -> true, () -> { throw new IllegalStateException(); }));
    assertEquals(0, model.partInvisible_f4);
  }

  @Test void profilesWithoutCoveredPartsStillDrawEveryRetainedPart() {
    final var draw = new NpcFieldDraw(withRetained(null));
    final var model = model(0, 17);
    assertTrue(draw.render(model, LIVE, () -> true, () -> assertEquals(0x7fffL, model.partInvisible_f4)));
    final var empty = new NpcFieldDraw(withRetained(List.of()));
    assertTrue(empty.render(model, LIVE, () -> true, () -> assertEquals(0x7fffL, model.partInvisible_f4)));
  }

  // ---- confirmation file

  @Test void reportOnlyUnselectedOwnedClips() {
    final var clips = List.of(0, 1, 5, 8, 9, 10).stream().map(slot -> idle(FULL, slot, Map.of())).toList();
    assertEquals(List.of(5, 9), StudioNpcAnalysisCommand.omittedSlots(clips, clips.subList(0, 2),
      List.of(clips.get(3), clips.get(5))));
    assertTrue(StudioNpcAnalysisCommand.omittedSlots(clips, clips, List.of()).isEmpty());
  }

  @Test void registryVerifiesExtendedPackage(@org.junit.jupiter.api.io.TempDir final java.nio.file.Path state) throws Exception {
    final var p = profile(Body.of(FEET), List.of(13), FEET, List.of(13),
      List.of(new NpcAnalysisProfile.ReferenceClip("a".repeat(64), 1)));
    final var installed = legend.game.npc.NpcRegistry.installAnalysis(state, "test-npc", p, new byte[]{1,2,3});
    assertEquals(List.of(installed), legend.game.npc.NpcRegistry.packages(state));
    assertEquals(p, installed.profile());
    java.nio.file.Files.writeString(state.resolve(legend.game.npc.NpcRegistry.DIRECTORY).resolve("test-npc/profile.json"), "{}");
    assertThrows(IOException.class, () -> legend.game.npc.NpcRegistry.packages(state));
  }

  @Test void commandConfirmationRoutes(@org.junit.jupiter.api.io.TempDir final java.nio.file.Path dir) throws IOException {
    final var file = dir.resolve("confirmation.json");
    final String axis = "left-positive-x";
    assertNull(StudioNpcAnalysisCommand.readConfirmation("-", SHA, axis, JSON));
    final var input = JSON.toJsonTree(new StudioNpcAnalysisCommand.Confirmation(SHA, axis, FULL.drivers(), List.of(),
      null, null, null, null)).getAsJsonObject();
    java.nio.file.Files.writeString(file, input.toString());
    assertFalse(StudioNpcAnalysisCommand.readConfirmation(file.toString(), SHA, axis, JSON).inspected());
    input.addProperty("route", "inspection");
    java.nio.file.Files.writeString(file, input.toString());
    assertTrue(StudioNpcAnalysisCommand.readConfirmation(file.toString(), SHA, axis, JSON).inspected());
    assertThrows(IOException.class, () -> StudioNpcAnalysisCommand.readConfirmation(file.toString(), SHA, "left-negative-x", JSON));
    assertThrows(IOException.class, () -> StudioNpcAnalysisCommand.readConfirmation(file.toString(), MODEL, axis, JSON));
    input.addProperty("route", "confirmed-by-inspection");
    java.nio.file.Files.writeString(file, input.toString());
    assertThrows(IOException.class, () -> StudioNpcAnalysisCommand.readConfirmation(file.toString(), SHA, axis, JSON));
    input.addProperty("route", "inspection");
    input.add("extraReferences", com.google.gson.JsonParser.parseString("[null]"));
    java.nio.file.Files.writeString(file, input.toString());
    assertTrue(assertThrows(IOException.class, () -> StudioNpcAnalysisCommand.readConfirmation(file.toString(), SHA, axis, JSON))
      .getMessage().contains("extraReferences"));
  }

  @Test void confirmationFilesKeepTheirFormatAndAcceptTheNewFields() {
    final String old = "{\"evidenceSha\":\"e\",\"leftAxis\":\"left-positive-x\",\"drivers\":{\"Hips\":1},\"retainedParts\":[2]}";
    final var parsed = JSON.fromJson(old, StudioNpcAnalysisCommand.Confirmation.class);
    assertNull(parsed.route());
    assertFalse(parsed.inspected());
    assertNull(parsed.missingRoles());
    assertNull(parsed.coveredParts());
    assertNull(parsed.extraReferences());
    final String fresh = "{\"evidenceSha\":\"e\",\"drivers\":{\"Hips\":1},\"retainedParts\":[2],\"route\":\"inspection\","
      + "\"missingRoles\":{\"LeftFoot\":\"LeftLeg\"},\"coveredParts\":[2],\"extraReferences\":[{\"slot\":3,\"key\":0}]}";
    final var next = JSON.fromJson(fresh, StudioNpcAnalysisCommand.Confirmation.class);
    assertTrue(next.inspected());
    assertEquals(List.of(new StudioNpcAnalysisCommand.ExtraReference(3, 0)), next.extraReferences());
  }

  @Test void profilesTheAutomaticRouteMakesAreUnchanged() {
    // The ordinary search over a rigid full body still lands on the same map with the same cost as before.
    final var fit = List.of(walk(FULL, 1, Map.of()), run(FULL, 0, Map.of()));
    final var held = List.of(idle(FULL, 2, Map.of()));
    final var first = StudioNpcAnalyzer.analyze(FULL.vertices(), fit, held, 0, true, true);
    final var again = StudioNpcAnalyzer.analyze(FULL.vertices(), fit, held, 0, true, true, null, Map.of());
    assertEquals(first.outcome(), again.outcome());
    assertEquals(first.proposal().drivers(), again.proposal().drivers());
    assertEquals(first.proposal().cost(), again.proposal().cost());
    assertNull(first.inspection());
    assertNull(again.inspection());
  }
}
