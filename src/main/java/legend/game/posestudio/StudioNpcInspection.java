package legend.game.posestudio;

import com.google.gson.GsonBuilder;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

/**
 * Read-only investigation of one native body: how each original link moves in each clip, for a part map that a person
 * or agent supplies (or, without one, the best map the analyzer's search proposes from all the clips as a suggestion
 * to inspect). It writes nothing and accepts nothing.
 */
final class StudioNpcInspection {
  private static final String USAGE = "--inspect-npc <retail-root> <model-locator> <animation-start> <slots> <key> "
    + "<left-positive-x|left-negative-x> [<part-map-json|->]";

  /** Optional part map file: the complete drivers and, for a short body, its missing roles. */
  record PartMap(Map<String, Integer> drivers, Map<String, String> missingRoles) { }

  private StudioNpcInspection() { }

  static void run(final String[] args) throws IOException {
    if(args.length != 7 && args.length != 8) throw new IOException(USAGE);
    final var json = new GsonBuilder().setStrictness(com.google.gson.Strictness.STRICT).setPrettyPrinting().create();
    final var files = new NativeResourceFiles(Path.of(args[1]));
    String locator = args[2];
    final int hash = locator.indexOf('#');
    if(hash > 0) {
      // "archive-directory#logical-index" names the model by its logical number, as the retail catalogue does.
      final String directory = locator.substring(0, hash);
      final var members = files.memberMap(directory);
      final String member = files.member(directory, members, Integer.parseInt(locator.substring(hash + 1)));
      if(member == null) throw new IOException("No such logical member");
      locator = member.startsWith(directory) ? member : directory + '/' + member;
    }
    final int slash = locator.lastIndexOf('/');
    if(slash < 1) throw new IOException("Supply a model member in an extracted field archive");
    final byte[] model = files.read(locator);
    final var vertices = StudioNativeReference.readModelVertices(model);
    final var clips = StudioNativeReference.fieldCalibrationClips(files, locator.substring(0, slash),
      Integer.parseInt(args[3]), 32, vertices.length);
    if("list".equals(args[4])) {
      // Just name the owned standard clips of this body, by slot and content hash.
      System.out.println(json.toJson(clips.stream().filter(clip -> !clip.bpe)
        .map(clip -> Map.of("slot", clip.slot, "sha", clip.sha256, "keys", clip.keyCount())).toList()));
      return;
    }
    final var wanted = new ArrayList<StudioNativeReference.NativeClip>();
    for(final String text : args[4].split(",", -1)) {
      final int slot = Integer.parseInt(text);
      wanted.add(clips.stream().filter(clip -> clip.slot == slot && !clip.bpe).findFirst()
        .orElseThrow(() -> new IllegalArgumentException("Unavailable owned standard animation slot " + slot)));
    }
    final int key = Integer.parseInt(args[5]);
    final boolean leftPositive = switch(args[6]) {
      case "left-positive-x" -> true;
      case "left-negative-x" -> false;
      default -> throw new IOException(USAGE);
    };
    final var search = StudioNpcAnalyzer.prepare(vertices, wanted, key, leftPositive);
    final var report = new TreeMap<String, Object>();
    report.put("modelSha", StudioCharacterGlb.sha256(model));
    report.put("parts", vertices.length);
    report.put("bodyHeight", search.height);
    report.put("clips", wanted.stream().map(c -> Map.of("slot", c.slot, "sha", c.sha256, "keys", c.keyCount())).toList());

    Map<String, Integer> drivers;
    Map<String, String> missing = Map.of();
    if(args.length == 8 && !"-".equals(args[7])) {
      final PartMap map = json.fromJson(Files.readString(Path.of(args[7])), PartMap.class);
      drivers = map.drivers();
      if(map.missingRoles() != null) missing = map.missingRoles();
      report.put("partMap", "supplied");
      search.slack = StudioNpcAnalyzer.DECLARED_LEG_SLACK * search.height;
    } else {
      search.visit(0, 0, 0);
      if(search.best == null) throw new IOException("The search found no complete biped; supply a part map");
      drivers = search.best.drivers();
      report.put("partMap", "suggested by search (inspect before using)");
      report.put("suggestedCost", search.best.cost());
      if(search.second != null) report.put("runnerUpDrivers", search.second.drivers());
    }
    final var checked = search.checkManual(drivers, missing);
    if(checked == null) throw new IOException("The part map is not a plausible, complete assignment: " + search.refusal);
    report.put("drivers", checked.drivers());
    final var roles = new TreeMap<String, Object>();
    final String[] names = {"Hips", "Spine1", "Neck", "LeftUpLeg", "LeftLeg", "LeftFoot", "RightUpLeg", "RightLeg", "RightFoot",
      "LeftArm", "LeftForeArm", "LeftHand", "RightArm", "RightForeArm", "RightHand"};
    final int[] parent = {-1, 0, 1, 0, 3, 4, 0, 6, 7, 1, 9, 10, 1, 12, 13};
    for(int role = 1; role < names.length; role++) {
      final int from = checked.drivers().get(names[parent[role]]);
      final int to = checked.drivers().get(names[role]);
      if(from == to) continue;
      final var row = new TreeMap<String, Object>();
      row.put("parent", from);
      row.put("child", to);
      row.put("clips", StudioNpcAttachmentEvidence.diagnose(from, to, search.height, wanted));
      roles.put(names[role], row);
    }
    report.put("links", roles);
    // How far each clip's keys are from the first clip's key, for choosing extra reference clips (turn in degrees, shift over height).
    final var scan = new TreeMap<String, List<List<Double>>>();
    final short[][] base = wanted.getFirst().poses[key];
    for(final var clip : wanted) {
      final var rows = new ArrayList<List<Double>>();
      for(int k = 0; k < clip.keyCount(); k++) {
        double turn = 0;
        double shift = 0;
        for(final int part : new java.util.TreeSet<>(checked.drivers().values())) {
          turn = Math.max(turn, Math.toDegrees(StudioNpcAnalyzer.rotationAngle(StudioNpcAnalyzer.rotation(base[part]),
            StudioNpcAnalyzer.rotation(clip.poses[k][part]))));
          shift = Math.max(shift, Math.sqrt(Math.pow(base[part][3] - clip.poses[k][part][3], 2)
            + Math.pow(base[part][4] - clip.poses[k][part][4], 2) + Math.pow(base[part][5] - clip.poses[k][part][5], 2)) / search.height);
        }
        rows.add(List.of((double)k, turn, shift));
      }
      scan.put("slot" + clip.slot, rows);
    }
    report.put("referenceScan", scan);
    // Evidence for the stated side: with the sides right, every left part sits at positive x when left-positive-x.
    final var sides = new TreeMap<String, Double>();
    for(final String limb : new String[] {"UpLeg", "Leg", "Foot", "Arm", "ForeArm", "Hand"}) {
      final int left = checked.drivers().get("Left" + limb);
      final int right = checked.drivers().get("Right" + limb);
      if(left != right) sides.put(limb, search.origins[left].x - search.origins[right].x);
    }
    report.put("leftMinusRightX", sides);
    // Which way the feet point: toes forward means the foot surface lies mostly on one side of its own origin in z.
    final var feet = new TreeMap<String, List<Double>>();
    for(final String foot : new String[] {"LeftFoot", "RightFoot"}) {
      final int part = checked.drivers().get(foot);
      final var rotation = StudioNpcAnalyzer.rotation(wanted.getFirst().poses[key][part]);
      double min = Double.POSITIVE_INFINITY;
      double max = Double.NEGATIVE_INFINITY;
      double sum = 0;
      for(final double[] v : vertices[part]) {
        final double z = rotation.transform(new org.joml.Vector3d(v[0], v[1], v[2])).z;
        min = Math.min(min, z);
        max = Math.max(max, z);
        sum += z;
      }
      feet.put(foot, List.of(min, max, sum / Math.max(1, vertices[part].length)));
    }
    report.put("footZMinMaxMean", feet);
    report.put("sideCheckToeForward", StudioNpcAnalyzer.toeForwardSign(vertices, wanted, checked));
    System.out.println(json.toJson(report));
  }
}
