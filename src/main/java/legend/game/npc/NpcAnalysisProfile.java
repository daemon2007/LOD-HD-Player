package legend.game.npc;

import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;

/**
 * Immutable native driver assignment for a single analyzed model.
 * <p>
 * A body with fewer than fifteen native parts declares each role it lacks in {@code missingRoles}, with the present
 * role that carries it (for example a robe whose shin part also covers the feet: {@code LeftFoot -> LeftLeg}). The
 * carried HD joints then move rigidly with that native part. The field is optional and absent in older profiles,
 * which keep their original meaning exactly.
 * <p>
 * Three more fields are optional and absent from older profiles, which then read and write byte for byte as before:
 * {@code coveredParts} (retained parts that the HD body covers, hidden only while it is drawn), {@code extraReferences}
 * (further verified reference clips for the same body) and {@code inspection} (the evidence behind a body that was
 * confirmed by inspection rather than by automatic analysis).
 */
public record NpcAnalysisProfile(String version, String modelSha, String layoutSha, int partCount, String evidenceSha,
                                 String referenceClipSha, int referenceKey, Disposition disposition, Map<String, Integer> drivers,
                                 List<Integer> retainedParts, List<Integer> jointDrivers, Map<String, String> missingRoles,
                                 List<Integer> coveredParts, List<ReferenceClip> extraReferences, Inspection inspection) {
  public static final String VERSION = "npc-biped-analysis-v1";
  public static final Set<String> ROLES = Set.of("Hips", "Spine1", "Neck", "LeftArm", "LeftForeArm", "LeftHand",
    "RightArm", "RightForeArm", "RightHand", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot");

  /** Roles a body may lack, with the roles allowed to carry each. Everything else must have its own native part. */
  public static final Map<String, Set<String>> CARRIERS = carriers();

  public enum Disposition { AUTOMATIC, MANUALLY_CONFIRMED }

  /** Most extra reference clips one body may list. */
  public static final int MAX_EXTRA_REFERENCES = 8;

  /** Route name of a body that a person or agent confirmed by inspection and Studio measured against a hard limit. */
  public static final String INSPECTION_ROUTE = "confirmed-by-inspection";

  /** A further reference clip (by content hash) and the key of its upright pose. */
  public record ReferenceClip(String clipSha, int key) { }

  /**
   * Measured evidence for the inspection route. Package metadata holds whole numbers only, so every residual is in
   * millionths of the body height. {@code residualsPpm} is the worst p90 attachment residual of each role over every
   * clip; {@code heldOutClip} is false when only the fitted clips existed.
   */
  public record Inspection(String route, int limitPpm, int maxResidualPpm, int clipCount, boolean heldOutClip,
                           Map<String, Integer> residualsPpm) {
    public Inspection {
      if(!INSPECTION_ROUTE.equals(route) || limitPpm != 80_000 || maxResidualPpm < 0 || maxResidualPpm > limitPpm
        || clipCount < 2 || residualsPpm == null || residualsPpm.isEmpty()
        || residualsPpm.keySet().stream().anyMatch(role -> role == null || !ROLES.contains(role) || role.equals("Hips"))) {
        throw new IllegalArgumentException("Invalid NPC inspection evidence");
      }
      for(final Integer value : residualsPpm.values()) {
        if(value == null || value < 0 || value > limitPpm) throw new IllegalArgumentException("Invalid NPC inspection residual");
      }
      if(Collections.max(residualsPpm.values()) != maxResidualPpm) throw new IllegalArgumentException("Incorrect NPC residual maximum");
      residualsPpm = Collections.unmodifiableMap(new TreeMap<>(residualsPpm));
    }
  }

  /** Profile for a body that has a native part for every role. */
  public NpcAnalysisProfile(final String version, final String modelSha, final String layoutSha, final int partCount,
                            final String evidenceSha, final String referenceClipSha, final int referenceKey,
                            final Disposition disposition, final Map<String, Integer> drivers,
                            final List<Integer> retainedParts, final List<Integer> jointDrivers) {
    this(version, modelSha, layoutSha, partCount, evidenceSha, referenceClipSha, referenceKey, disposition, drivers,
      retainedParts, jointDrivers, null, null, null, null);
  }

  /** Profile for a body that declares missing roles but has no covered parts, extra references or inspection record. */
  public NpcAnalysisProfile(final String version, final String modelSha, final String layoutSha, final int partCount,
                            final String evidenceSha, final String referenceClipSha, final int referenceKey,
                            final Disposition disposition, final Map<String, Integer> drivers,
                            final List<Integer> retainedParts, final List<Integer> jointDrivers,
                            final Map<String, String> missingRoles) {
    this(version, modelSha, layoutSha, partCount, evidenceSha, referenceClipSha, referenceKey, disposition, drivers,
      retainedParts, jointDrivers, missingRoles, null, null, null);
  }

  public NpcAnalysisProfile {
    if(missingRoles != null && missingRoles.isEmpty()) missingRoles = null;
    if(disposition == Disposition.AUTOMATIC && (missingRoles != null || coveredParts != null || extraReferences != null || inspection != null)) {
      throw new IllegalArgumentException("Automatic NPC profiles cannot carry manual declarations");
    }
    if(coveredParts != null && coveredParts.isEmpty()) coveredParts = null;
    if(extraReferences != null && extraReferences.isEmpty()) extraReferences = null;
    final int missing = missingRoles == null ? 0 : missingRoles.size();
    if(!VERSION.equals(version) || !sha(modelSha) || !sha(layoutSha) || !sha(evidenceSha) || !sha(referenceClipSha)
      || partCount < ROLES.size() - missing || partCount > 32 || referenceKey < 0 || disposition == null
      || drivers == null || !expectedRoles(missingRoles).equals(drivers.keySet()) || retainedParts == null
      || jointDrivers == null || jointDrivers.size() < 40 || jointDrivers.size() > 80 || !validMissing(missingRoles)) {
      throw new IllegalArgumentException("Invalid NPC profile fields");
    }
    if(missingRoles != null) missingRoles = Collections.unmodifiableMap(new TreeMap<>(missingRoles));
    if(inspection != null) {
      final var measured = new HashSet<>(drivers.keySet());
      measured.remove("Hips");
      if(!measured.equals(inspection.residualsPpm().keySet())) throw new IllegalArgumentException("Incomplete NPC inspection roles");
    }
    final var assigned = new HashSet<Integer>();
    for(final Integer part : drivers.values()) checkPart(part, partCount, assigned);
    if(!jointDrivers.stream().allMatch(assigned::contains)) {
      throw new IllegalArgumentException("An imported joint has no supported NPC driver");
    }
    for(final Integer part : retainedParts) checkPart(part, partCount, assigned);
    if(assigned.size() != partCount) throw new IllegalArgumentException("NPC profile leaves native parts unclassified");
    if(coveredParts != null) {
      // A covered part is one of the retained parts: a driver is always covered, and a held prop is never listed.
      final var seen = new HashSet<Integer>();
      for(final Integer part : coveredParts) {
        if(part == null || !retainedParts.contains(part) || !seen.add(part)) {
          throw new IllegalArgumentException("A covered NPC part must be one distinct retained part");
        }
      }
      coveredParts = coveredParts.stream().sorted().toList();
    }
    if(extraReferences != null) {
      if(extraReferences.size() > MAX_EXTRA_REFERENCES) throw new IllegalArgumentException("Too many NPC reference clips");
      final var shas = new HashSet<String>();
      shas.add(referenceClipSha);
      for(final ReferenceClip extra : extraReferences) {
        if(extra == null || !sha(extra.clipSha()) || extra.key() < 0 || !shas.add(extra.clipSha())) {
          throw new IllegalArgumentException("Invalid or repeated NPC reference clip");
        }
      }
      extraReferences = List.copyOf(extraReferences);
    }
    drivers = Collections.unmodifiableMap(new TreeMap<>(drivers));
    retainedParts = retainedParts.stream().sorted().toList();
    jointDrivers = List.copyOf(jointDrivers);
  }

  /** Retained parts the HD body covers. Empty for an older profile, which keeps drawing every retained part. */
  public List<Integer> covered() {
    return this.coveredParts == null ? List.of() : this.coveredParts;
  }

  /** The reference clips this body accepts, the primary first. */
  public List<ReferenceClip> references() {
    final var all = new java.util.ArrayList<ReferenceClip>();
    all.add(new ReferenceClip(this.referenceClipSha, this.referenceKey));
    if(this.extraReferences != null) all.addAll(this.extraReferences);
    return List.copyOf(all);
  }

  /** Key of the upright pose in the reference clip with this hash, or -1 when the clip is not a reference of this body. */
  public int referenceKeyFor(final String clipSha) {
    for(final ReferenceClip reference : this.references()) {
      if(reference.clipSha().equals(clipSha)) return reference.key();
    }
    return -1;
  }

  /** The roles this body declares it lacks, each with its carrier. Empty for a full fifteen-part body. */
  public Map<String, String> missing() {
    return this.missingRoles == null ? Map.of() : this.missingRoles;
  }

  /** The role that actually supplies this role's motion: the role itself, or the present role that carries it. */
  public String effectiveRole(final String role) {
    String current = role;
    for(int i = 0; i < 3 && this.missing().containsKey(current); i++) current = this.missing().get(current);
    return current;
  }

  /** Native part that moves this role. For a missing role this is its carrier's part. */
  public int driverOf(final String role) {
    return this.drivers.get(this.effectiveRole(role));
  }

  /** Native part used to follow a foot: the foot itself, or the shin when the original has no separate foot. */
  public int footPart(final boolean left) {
    return this.driverOf(left ? "LeftFoot" : "RightFoot");
  }

  private static Set<String> expectedRoles(final Map<String, String> missing) {
    if(missing == null) return ROLES;
    final var present = new HashSet<>(ROLES);
    present.removeAll(missing.keySet());
    return present;
  }

  /** Whether a declaration of missing roles names only roles a body may lack, each with an allowed carrier. */
  public static boolean validMissingRoles(final Map<String, String> missing) {
    return validMissing(missing);
  }

  private static boolean validMissing(final Map<String, String> missing) {
    if(missing == null) return true;
    // Match the nearest present ancestor used by NpcFieldBinding and the attachment measurement.
    if(!missing.containsKey("Spine1") && ("Hips".equals(missing.get("LeftArm")) || "Hips".equals(missing.get("RightArm")))) return false;
    for(final var entry : missing.entrySet()) {
      final var allowed = CARRIERS.get(entry.getKey());
      if(allowed == null || entry.getValue() == null || !allowed.contains(entry.getValue())) return false;
      // The two sides of a limb are always declared together, each carried by the matching role.
      final String mirror = mirror(entry.getKey());
      if(mirror != null) {
        final String twin = mirror(entry.getValue());
        if(!missing.containsKey(mirror) || !missing.get(mirror).equals(twin == null ? entry.getValue() : twin)) return false;
      }
    }
    // A carrier must itself end at a present role.
    for(final String role : missing.keySet()) {
      String current = role;
      for(int i = 0; i < 3 && missing.containsKey(current); i++) current = missing.get(current);
      if(missing.containsKey(current)) return false;
    }
    return true;
  }

  private static String mirror(final String role) {
    if(role.startsWith("Left")) return "Right" + role.substring(4);
    if(role.startsWith("Right")) return "Left" + role.substring(5);
    return null;
  }

  private static Map<String, Set<String>> carriers() {
    final var map = new java.util.HashMap<String, Set<String>>();
    map.put("Spine1", Set.of("Hips"));
    for(final String side : new String[]{"Left", "Right"}) {
      map.put(side + "Arm", Set.of("Spine1", "Hips"));
      map.put(side + "Hand", Set.of(side + "ForeArm"));
      map.put(side + "Foot", Set.of(side + "Leg"));
    }
    return Map.copyOf(map);
  }

  private static void checkPart(final Integer part, final int count, final Set<Integer> assigned) {
    if(part == null || part < 0 || part >= count || !assigned.add(part)) {
      throw new IllegalArgumentException("Overlapping or out-of-range NPC native part");
    }
  }

  private static boolean sha(final String value) {
    return value != null && value.matches("[a-f0-9]{64}");
  }
}
