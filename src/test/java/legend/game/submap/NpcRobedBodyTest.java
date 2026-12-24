package legend.game.submap;

import com.google.gson.Gson;
import com.google.gson.GsonBuilder;
import com.google.gson.Strictness;
import legend.core.gte.GsCOORDINATE2;
import legend.core.gte.ModelPart10;
import legend.game.npc.NpcAnalysisProfile;
import legend.game.npc.NpcClipClassifier;
import legend.game.npc.NpcLocomotionController;
import legend.game.npc.NpcLocomotionPack;
import legend.game.posestudio.StudioCharacterGlb;
import legend.game.posestudio.StudioCharacterMapper;
import legend.game.tmd.TmdObjTable1c;
import legend.game.types.Keyframe0c;
import legend.game.types.Model124;
import legend.game.unpacker.FileData;
import org.joml.Matrix3f;
import org.joml.Vector3f;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import static legend.game.npc.NpcClipClassifier.ClipClass.*;
import static legend.game.npc.NpcLocomotionPack.ClipId.*;
import static legend.game.posestudio.StudioCharacterMapper.*;
import static org.junit.jupiter.api.Assertions.*;

/** Bodies whose original has fewer than fifteen parts, such as a long robe with no separate feet. */
class NpcRobedBodyTest {
  private static final String SHA = "0".repeat(64);
  private static final Gson JSON = new GsonBuilder().setStrictness(Strictness.STRICT).create();
  private static final Map<String, String> FEET = Map.of("LeftFoot", "LeftLeg", "RightFoot", "RightLeg");

  // ---- the profile

  @Test void oldProfilesKeepTheirFormatAndMeaning() {
    final var drivers = new HashMap<String, Integer>();
    for(int i = 0; i < ROLES.length; i++) drivers.put(ROLES[i], i);
    final var old = new NpcAnalysisProfile(NpcAnalysisProfile.VERSION, SHA, SHA, 15, SHA, SHA, 0,
      NpcAnalysisProfile.Disposition.AUTOMATIC, drivers, List.of(), Collections.nCopies(40, 0));
    assertTrue(old.missing().isEmpty());
    assertFalse(JSON.toJson(old).contains("missingRoles"), "a full body is written exactly as before");
    // A profile written before this field existed still reads, with nothing missing.
    final var back = JSON.fromJson(JSON.toJson(old), NpcAnalysisProfile.class);
    assertEquals(old, back);
    assertEquals(back.drivers().get("LeftHand"), back.driverOf("LeftHand"));
    assertEquals(back.drivers().get("LeftFoot"), back.footPart(true));
    // The Studio-era constructor and an explicit empty declaration mean the same thing.
    assertEquals(old, new NpcAnalysisProfile(NpcAnalysisProfile.VERSION, SHA, SHA, 15, SHA, SHA, 0,
      NpcAnalysisProfile.Disposition.AUTOMATIC, drivers, List.of(), Collections.nCopies(40, 0), Map.of()));
    // Fewer parts without a declaration is still refused.
    final var short13 = new HashMap<>(drivers);
    short13.remove("LeftFoot");
    short13.remove("RightFoot");
    assertThrows(IllegalArgumentException.class, () -> robe(short13, 13, null));
  }

  @Test void aDeclaredRobeProfileRoundTripsAndNamesItsCarriers() {
    final var profile = robe(drivers13(), 13, FEET);
    assertEquals(FEET, profile.missing());
    assertEquals(profile.drivers().get("LeftLeg"), profile.footPart(true));
    assertEquals(profile.drivers().get("RightLeg"), profile.footPart(false));
    assertEquals("LeftLeg", profile.effectiveRole("LeftFoot"));
    assertEquals("Hips", profile.effectiveRole("Hips"));
    final String text = JSON.toJson(profile);
    assertTrue(text.contains("missingRoles"));
    assertEquals(profile, JSON.fromJson(text, NpcAnalysisProfile.class));
  }

  @Test void missingRolesAreNeverGuessed() {
    final var drivers = drivers13();
    // Anything the profile does not declare must have a part.
    assertThrows(IllegalArgumentException.class, () -> robe(drivers, 13, Map.of("LeftFoot", "LeftLeg")));
    assertThrows(IllegalArgumentException.class, () -> robe(drivers, 13, null));
    // A role cannot be both missing and driven.
    final var both = new HashMap<>(drivers);
    both.put("LeftFoot", 12);
    assertThrows(IllegalArgumentException.class, () -> robe(both, 13, FEET));
    // Roles the system cannot stand in for are refused.
    for(final String role : List.of("Hips", "Neck", "LeftLeg", "LeftUpLeg", "LeftForeArm")) {
      final var without = new HashMap<>(drivers);
      without.remove(role);
      assertThrows(IllegalArgumentException.class, () -> robe(without, 12, Map.of(role, "Hips", "LeftFoot", "LeftLeg",
        "RightFoot", "RightLeg")), role);
    }
    // Both sides together, each carried by its own matching role.
    assertThrows(IllegalArgumentException.class, () -> robe(drivers, 13, Map.of("LeftFoot", "LeftLeg", "RightFoot", "LeftLeg")));
    assertThrows(IllegalArgumentException.class, () -> robe(drivers, 13, Map.of("LeftFoot", "RightLeg", "RightFoot", "LeftLeg")));
    assertThrows(IllegalArgumentException.class, () -> robe(drivers, 13, Map.of("LeftFoot", "Hips", "RightFoot", "Hips")));
    assertThrows(IllegalArgumentException.class, () -> robe(drivers, 13, Map.of("LeftFoot", "Bogus", "RightFoot", "Bogus")));
    // The part count must still cover every driver and retained part.
    assertThrows(IllegalArgumentException.class, () -> robe(drivers, 12, FEET));
    assertThrows(IllegalArgumentException.class, () -> robe(drivers, 14, FEET));
  }

  @Test void otherLimbSectionsMayBeCarriedByTheirNeighbour() {
    // A body whose torso is one part (no Spine1) and whose hands are folded into the forearms.
    final var drivers = new HashMap<String, Integer>();
    int next = 0;
    for(final String role : ROLES) {
      if(role.equals("Spine1") || role.endsWith("Hand")) continue;
      drivers.put(role, next++);
    }
    final var missing = Map.of("Spine1", "Hips", "LeftHand", "LeftForeArm", "RightHand", "RightForeArm");
    final var profile = robe(drivers, next, missing);
    assertEquals(drivers.get("Hips"), profile.driverOf("Spine1"));
    assertEquals(drivers.get("RightForeArm"), profile.driverOf("RightHand"));
    // Upper arms carried by the torso.
    final var arms = new HashMap<String, Integer>();
    next = 0;
    for(final String role : ROLES) if(!role.endsWith("Arm") || role.endsWith("ForeArm")) arms.put(role, next++);
    assertEquals(arms.get("Spine1"), robe(arms, next, Map.of("LeftArm", "Spine1", "RightArm", "Spine1")).driverOf("RightArm"));
    // A carrier that is itself missing resolves through to the present role.
    final var chained = new HashMap<String, Integer>();
    next = 0;
    for(final String role : ROLES) if(!role.equals("Spine1") && !role.endsWith("Arm") || role.endsWith("ForeArm")) chained.put(role, next++);
    final var carried = robe(chained, next, Map.of("Spine1", "Hips", "LeftArm", "Spine1", "RightArm", "Spine1"));
    assertEquals(chained.get("Hips"), carried.driverOf("LeftArm"));
  }

  // ---- the classifier

  @Test void shinMotionIdentifiesAWalkingAndAStandingRobe() {
    final var profile = robe(drivers13(), 13, FEET);
    assertEquals(STAND_IDLE, NpcClipClassifier.classify(profile, keys(profile, 12, 0)));
    assertEquals(LOCOMOTION_CYCLE, NpcClipClassifier.classify(profile, keys(profile, 12, 9)));
    // The robed walks measured swing the knee by only about 4 to 7 percent of the body height.
    assertEquals(LOCOMOTION_CYCLE, NpcClipClassifier.classify(profile, keys(profile, 12, 1.2)));
    assertEquals(STAND_IDLE, NpcClipClassifier.classify(profile, keys(profile, 12, .2)));
    // Waving an arm while standing is still a gesture, not a walk.
    final var wave = keys(profile, 12, 0);
    for(int i = 0; i < wave.length; i++) wave[i][profile.drivers().get("LeftArm")].quat.rotationZ(i * .2f);
    assertEquals(GESTURE_OR_STORY, NpcClipClassifier.classify(profile, wave));
    // Legs in step (a hop) are not a walk either.
    assertEquals(GESTURE_OR_STORY, NpcClipClassifier.classify(profile, keysInStep(profile, 12, 9)));
  }

  // ---- the field binding

  @Test void aRobedBodyBindsFollowsItsShinsAndGroundsOnTheHem() throws IOException {
    final var f = fixture();
    // The HD feet ride on the original's shin parts, and the floor is the hem of the shin.
    assertEquals(0, f.bind.floor(), 1e-3);
    final var skin = f.bind.skin();
    for(final String side : List.of("Left", "Right")) {
      final int foot = f.binding.mapping.anchors[side.equals("Left") ? LEFT_FOOT : RIGHT_FOOT];
      final int shin = f.binding.mapping.anchors[side.equals("Left") ? LEFT_LEG : RIGHT_LEG];
      assertEquals(skin.driverOf(shin), skin.driverOf(foot));
    }
    // Swing a shin: the foot above it follows rigidly (a gesture or other original motion is kept), the other side stays.
    f.model.modelParts_00[f.profile.drivers().get("LeftLeg")].coord2_04.coord.rotateX(.6f);
    final var output = f.binding.vertices.clone();
    skin.apply(f.model, output);
    final int leftFoot = f.binding.mapping.anchors[LEFT_FOOT], leftShin = f.binding.mapping.anchors[LEFT_LEG];
    final int rightFoot = f.binding.mapping.anchors[RIGHT_FOOT], rightShin = f.binding.mapping.anchors[RIGHT_LEG];
    assertTrue(skin.jointMapping(leftFoot).equals(skin.jointMapping(leftShin), 1e-6f));
    assertTrue(skin.jointMapping(rightFoot).equals(skin.jointMapping(rightShin), 1e-6f));
    assertFalse(skin.jointMapping(leftFoot).equals(skin.jointMapping(rightFoot), 1e-3f));
    assertTrue(skin.maxBoneLengthError < 1e-4);
    // The body must look like a standing one for the field to draw it.
    assertTrue(f.binding.upright(f.model));
  }

  @Test void aProfileWithTheWrongCarrierOrDriverIsRefusedAtBind() throws IOException {
    final var f = fixture();
    final var drivers = new HashMap<>(f.profile.drivers());
    // The HD feet were declared as driven by the shin; naming a different driver for them must fail.
    final var wrong = new ArrayList<>(f.profile.jointDrivers());
    final int foot = f.binding.mapping.anchors[LEFT_FOOT];
    wrong.set(foot, drivers.get("LeftUpLeg"));
    final var tampered = robe(drivers, 13, FEET, wrong);
    final var mesh = mesh();
    assertThrows(IOException.class, () -> new NpcFieldBinding(tampered, mesh));
    // A carrier that is not above the joint in the HD skeleton is refused too.
    final var swapped = robe(drivers, 13, FEET, wrongSideJointDrivers(f));
    assertTrue(assertThrows(IOException.class, () -> new NpcFieldBinding(swapped, mesh())).getMessage().contains("Wrong NPC driver"));
    // A malformed mesh fails the mapper first. Exercise the binding guard on an already mapped skeleton.
    final var mapping = f.binding.mapping;
    mapping.parents[mapping.anchors[RIGHT_FOOT]] = mapping.anchors[LEFT_LEG];
    assertEquals("Wrong NPC carrier for RightFoot", assertThrows(IOException.class,
      () -> NpcFieldBinding.validateDrivers(f.profile, mapping)).getMessage());
  }

  @Test void runtimeUsesExtraReferenceKeyOnlyForMatchingClip() throws Exception {
    final var f = fixture();
    f.model.nativeModelSha256 = SHA;
    final var bytes = ByteBuffer.allocate(16 + 2 * 13 * 12).order(ByteOrder.LITTLE_ENDIAN);
    bytes.putShort(12, (short)13).putShort(14, (short)4);
    final var clip = new legend.game.types.TmdAnimationFile(new FileData(bytes.array()), true);
    for(int i = 0; i < 13; i++) clip.partTransforms_10[1][i].translate_06.set(f.model.modelParts_00[i].coord2_04.coord.transfer);
    final var p = new NpcAnalysisProfile(NpcAnalysisProfile.VERSION, SHA, legend.game.combat.hd.HdBattleFiles.fingerprint(f.model),
      13, SHA, SHA, 0, NpcAnalysisProfile.Disposition.MANUALLY_CONFIRMED, f.profile.drivers(), List.of(),
      f.profile.jointDrivers(), FEET, null, List.of(new NpcAnalysisProfile.ReferenceClip(clip.sourceHash(), 1)), null);
    final var binding = new NpcFieldBinding(p, mesh());
    assertNotNull(binding.bindActor(f.model, clip));
    bytes.put(0, (byte)1);
    final var unknown = new legend.game.types.TmdAnimationFile(new FileData(bytes.array()), true);
    assertThrows(IOException.class, () -> binding.bindActor(f.model, unknown));
  }

  @Test void ownWalkMovesTheFeetAndTheRestPoseIsNaturalWhenStanding() throws IOException {
    final var f = fixture();
    final var skin = f.bind.skin();
    final var output = f.binding.vertices.clone();
    final var root = new Vector3f();
    var state = f.controller.step(STAND_IDLE, root, 0, 0, -1, 6, false, true);
    skin.applyNpc(f.model, output, f.rig.pose(state));
    // Idle: soles on the hem height, upright feet.
    assertEquals(f.bind.floor(), lowest(f.binding.leftSoleVertices, output), 1e-4 * f.bind.height());
    assertEquals(f.bind.floor(), lowest(f.binding.rightSoleVertices, output), 1e-4 * f.bind.height());
    final int leftFoot = f.binding.mapping.anchors[LEFT_FOOT], rightFoot = f.binding.mapping.anchors[RIGHT_FOOT];
    final var idleLeft = new Matrix3f(skin.jointMapping(leftFoot));
    // Walk: the feet take the shared walk, so they differ from the standing foot and from each other.
    final float distance = f.rig.legLength * .053f;
    boolean moved = false, opposed = false;
    float contactError = 0;
    for(int i = 0; i < 120; i++) {
      root.z -= distance;
      state = f.controller.step(LOCOMOTION_CYCLE, root, 0, 0, -1, 1, false, true);
      skin.applyNpc(f.model, output, f.rig.pose(state));
      assertTrue(skin.maxBoneLengthError < 1e-4);
      if(i < 12) continue;
      moved |= !skin.jointMapping(leftFoot).equals(idleLeft, 1e-2f);
      opposed |= !skin.jointMapping(leftFoot).equals(skin.jointMapping(rightFoot), 1e-2f);
      if(state.leftPlanted()) contactError = Math.max(contactError, Math.abs(lowest(f.binding.leftSoleVertices, output) - f.bind.floor()));
      if(state.rightPlanted()) contactError = Math.max(contactError, Math.abs(lowest(f.binding.rightSoleVertices, output) - f.bind.floor()));
    }
    assertTrue(moved && opposed);
    assertTrue(contactError <= .005 * f.bind.height(), "planted soles stay on the ground: " + contactError);
  }

  @Test void aFullBodyIsStillBoundExactlyAsBefore() throws IOException {
    final var mesh = mesh();
    final var mapping = StudioCharacterMapper.map(mesh);
    final var drivers = new HashMap<String, Integer>();
    for(int i = 0; i < ROLES.length; i++) drivers.put(ROLES[i], i);
    final var profile = new NpcAnalysisProfile(NpcAnalysisProfile.VERSION, SHA, SHA, 15, SHA, SHA, 0,
      NpcAnalysisProfile.Disposition.AUTOMATIC, drivers, List.of(), Arrays.stream(mapping.role).boxed().toList());
    final var binding = new NpcFieldBinding(profile, mesh);
    // Binding 15-part parts still demands a driver per role; the same drivers on a declared profile are refused.
    assertEquals(15, binding.profile.drivers().size());
    assertThrows(IllegalArgumentException.class, () -> robe(drivers, 15, FEET));
  }

  // ---- fixtures

  private static List<Integer> jointDrivers(final StudioCharacterMapper.Mapping mapping, final NpcAnalysisProfile profile) {
    return Arrays.stream(mapping.role).mapToObj(role -> profile.driverOf(ROLES[role])).toList();
  }

  private static List<Integer> wrongSideJointDrivers(final Fixture f) {
    // Every HD joint keeps its own driver, but the right foot is declared to ride on the left shin.
    final var list = new ArrayList<>(f.profile.jointDrivers());
    list.set(f.binding.mapping.anchors[RIGHT_FOOT], f.profile.drivers().get("LeftLeg"));
    return list;
  }

  private static Map<String, Integer> drivers13() {
    final var drivers = new HashMap<String, Integer>();
    int next = 0;
    for(final String role : ROLES) {
      if(role.endsWith("Foot")) continue;
      drivers.put(role, next++);
    }
    return drivers;
  }

  private static NpcAnalysisProfile robe(final Map<String, Integer> drivers, final int parts, final Map<String, String> missing) {
    final var joints = Collections.nCopies(40, 0);
    return robe(drivers, parts, missing, joints);
  }

  private static NpcAnalysisProfile robe(final Map<String, Integer> drivers, final int parts, final Map<String, String> missing,
                                         final List<Integer> joints) {
    return new NpcAnalysisProfile(NpcAnalysisProfile.VERSION, SHA, SHA, parts, SHA, SHA, 0,
      NpcAnalysisProfile.Disposition.MANUALLY_CONFIRMED, drivers, List.of(), joints, missing);
  }

  private static Keyframe0c[][] keys(final NpcAnalysisProfile profile, final int count, final double swing) {
    return motion(profile, count, swing, false);
  }

  private static Keyframe0c[][] keysInStep(final NpcAnalysisProfile profile, final int count, final double swing) {
    return motion(profile, count, swing, true);
  }

  /** Native +Y is down. Only the shin swings, as the knees of a robed walker do. */
  private static Keyframe0c[][] motion(final NpcAnalysisProfile profile, final int count, final double swing, final boolean inStep) {
    final var keys = new Keyframe0c[count][profile.partCount()];
    for(int i = 0; i < count; i++) {
      for(int p = 0; p < profile.partCount(); p++) keys[i][p] = new Keyframe0c();
      final double phase = i * Math.TAU / count;
      final var key = keys[i];
      key[profile.drivers().get("Hips")].translate_06.set(0, -55, i * 3);
      key[profile.drivers().get("Neck")].translate_06.set(0, -75, i * 3);
      for(final String side : List.of("Left", "Right")) {
        final int sign = side.equals("Left") ? 1 : -1;
        key[profile.drivers().get(side + "UpLeg")].translate_06.set(sign * 4, -46, i * 3);
        final double z = swing * Math.sin(phase) * (inStep ? 1 : sign);
        key[profile.drivers().get(side + "Leg")].translate_06.set(sign * 4, -27, (float)(i * 3 + z));
      }
    }
    return keys;
  }

  private record Fixture(NpcAnalysisProfile profile, NpcFieldBinding binding, NpcFieldBinding.ActorBind bind,
                         NpcLocomotionRig rig, NpcLocomotionController controller, Model124 model) { }

  private static float lowest(final int[] patch, final float[] output) {
    float result = Float.NEGATIVE_INFINITY;
    for(final int index : patch) result = Math.max(result, output[index * 16 + 1]);
    return result;
  }

  private static StudioCharacterGlb.Model mesh() {
    final var mesh = new StudioCharacterGlb.Model();
    final double[][] pivots = {{0,1.09,0},{0,1.35,0},{0,1.65,0},{.2,1.55,0},{.45,1.55,0},{.7,1.55,0},
      {-.2,1.55,0},{-.45,1.55,0},{-.7,1.55,0},{.085,1.09,0},{.085,.54,0},{.085,.09,0},
      {-.085,1.09,0},{-.085,.54,0},{-.085,.09,0}};
    final var names = new String[]{"Hips","Spine1","Neck","LeftArm","LeftForeArm","LeftHand",
      "RightArm","RightForeArm","RightHand","LeftUpLeg","LeftLeg","LeftFoot","RightUpLeg","RightLeg","RightFoot"};
    mesh.jointCount = 40;
    mesh.jointNames = Arrays.copyOf(names, mesh.jointCount);
    mesh.pivots = Arrays.copyOf(pivots, mesh.jointCount);
    mesh.parents = Arrays.copyOf(new int[]{-1,0,1,1,3,4,1,6,7,0,9,10,0,12,13}, mesh.jointCount);
    mesh.roots = new int[]{0};
    mesh.weightedVertices = new int[mesh.jointCount];
    for(int i = names.length; i < mesh.jointCount; i++) {
      mesh.jointNames[i] = "HeadDetail" + i;
      mesh.parents[i] = 2;
      mesh.pivots[i] = new double[]{0, 1.65 + (i - names.length + 1) * .001, 0};
    }
    mesh.vertexCount = 7;
    mesh.positions = new float[]{.055f,0,-.04f, .115f,0,-.04f, .085f,0,.14f,
      -.055f,0,-.04f, -.115f,0,-.04f, -.085f,0,.14f, 0,1.75f,0};
    mesh.boundsMin = new float[]{-.115f,0,-.04f};
    mesh.boundsMax = new float[]{.115f,1.75f,.14f};
    mesh.indices = new int[]{0,1,2,3,4,5,0,3,6};
    mesh.normals = new float[mesh.vertexCount * 3];
    mesh.uvs = new float[mesh.vertexCount * 2];
    mesh.joints = new int[mesh.vertexCount * 4];
    mesh.weights = new float[mesh.vertexCount * 4];
    for(int i = 0; i < mesh.vertexCount; i++) {
      mesh.normals[i * 3 + 1] = 1;
      final int joint = i < 3 ? 11 : i < 6 ? 14 : 2;
      mesh.joints[i * 4] = joint;
      mesh.weights[i * 4] = 1;
      mesh.weightedVertices[joint]++;
    }
    return mesh;
  }

  private static Fixture fixture() throws IOException {
    final var mesh = mesh();
    final var mapping = StudioCharacterMapper.map(mesh);
    assertTrue(mapping.accepted(), mapping.issues.toString());
    final var drivers = drivers13();
    final var probe = robe(drivers, 13, FEET);
    final var profile = robe(drivers, 13, FEET, jointDrivers(mapping, probe));
    final var binding = new NpcFieldBinding(profile, mesh);

    final var model = new Model124("Synthetic robed NPC");
    model.modelParts_00 = new ModelPart10[13];
    final var reference = new Keyframe0c[13];
    for(int role = 0; role < ROLES.length; role++) {
      if(role == LEFT_FOOT || role == RIGHT_FOOT) continue;
      final var point = binding.anchor(role);
      if(role == LEFT_FOREARM || role == LEFT_HAND || role == RIGHT_FOREARM || role == RIGHT_HAND) {
        point.x = point.x > 0 ? .2f : -.2f;
        point.y = role == LEFT_FOREARM || role == RIGHT_FOREARM ? 1.3f : 1.05f;
      }
      final int index = drivers.get(ROLES[role]);
      final var key = reference[index] = new Keyframe0c();
      key.translate_06.set(point.x * 100, -point.y * 100, -point.z * 100);
      final var part = model.modelParts_00[index] = new ModelPart10();
      part.coord2_04 = new GsCOORDINATE2();
      part.coord2_04.coord.transfer.set(key.translate_06);
      final var bytes = ByteBuffer.allocate(36).order(ByteOrder.LITTLE_ENDIAN);
      // The robe's shin reaches the ground, 54 native units below its knee origin.
      bytes.putInt(0, 28).putInt(4, 1).putShort(30, (short)(role == NECK ? -10 : role == LEFT_LEG || role == RIGHT_LEG ? 54 : 0));
      final var data = new FileData(bytes.array());
      part.tmd_08 = new TmdObjTable1c("Synthetic part", data, data);
    }
    final var bind = binding.bindReference(model, reference);
    final var pack = NpcLocomotionPack.loadBundledDefault();
    final var rig = new NpcLocomotionRig(binding, bind, pack);
    return new Fixture(profile, binding, bind, rig, new NpcLocomotionController(pack, rig.calibration), model);
  }
}
