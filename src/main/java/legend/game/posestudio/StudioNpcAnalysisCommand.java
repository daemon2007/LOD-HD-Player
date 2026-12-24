package legend.game.posestudio;

import com.google.gson.GsonBuilder;
import legend.game.npc.NpcAnalysisProfile;
import legend.game.npc.NpcRegistry;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;
import java.util.List;
import java.util.Map;

/** Headless Studio entry point for inspecting and confirming an NPC driver proposal. */
final class StudioNpcAnalysisCommand {
  private static final String USAGE = "--analyze-npc <retail-root> <model-locator> <animation-start> "
    + "<fit-slots> <held-out-slots> <fit-first-reference-key> <infer-side|left-positive-x|left-negative-x> "
    + "[<confirmation-json|-> <source.glb> <state-directory> <package-id>]";

  /** Route name in a confirmation file that asks for the confirmed-by-inspection route. */
  static final String INSPECTION = "inspection";

  /** An extra reference clip, by field animation slot, and the key of its upright pose. */
  record ExtraReference(int slot, int key) { }

  /**
   * Everything after {@code retainedParts} is optional and absent from older confirmation files:
   * {@code route} ("inspection"), {@code missingRoles} (role to carrier), {@code coveredParts} (retained parts the HD
   * body covers) and {@code extraReferences} (further reference clips).
   */
  record Confirmation(String evidenceSha, String leftAxis, Map<String, Integer> drivers, List<Integer> retainedParts,
                      String route, Map<String, String> missingRoles, List<Integer> coveredParts,
                      List<ExtraReference> extraReferences) {
    Confirmation(final String evidenceSha, final String leftAxis, final Map<String, Integer> drivers,
                 final List<Integer> retainedParts) {
      this(evidenceSha, leftAxis, drivers, retainedParts, null, null, null, null);
    }

    boolean inspected() { return INSPECTION.equals(this.route); }
  }

  private StudioNpcAnalysisCommand() { }

  static void run(final String[] args) throws IOException {
    if(args.length != 8 && args.length != 12) throw new IOException(USAGE);
    final var json = new GsonBuilder().setStrictness(com.google.gson.Strictness.STRICT).setPrettyPrinting().create();
    final var files = new NativeResourceFiles(Path.of(args[1]));
    final String locator = args[2];
    final int slash = locator.lastIndexOf('/');
    if(slash < 1) throw new IOException("Supply a model member in an extracted field archive");
    final byte[] model = files.read(locator);
    final var vertices = StudioNativeReference.readModelVertices(model);
    final var clips = StudioNativeReference.fieldCalibrationClips(files, locator.substring(0, slash),
      Integer.parseInt(args[3]), 32, vertices.length);
    final var fit = select(clips, args[4]);
    final var heldOut = select(clips, args[5]);
    final int key = Integer.parseInt(args[6]);
    boolean leftPositive = switch(args[7]) {
      case "infer-side", "left-positive-x" -> true;
      case "left-negative-x" -> false;
      default -> throw new IOException(USAGE);
    };
    var result = StudioNpcAnalyzer.analyze(vertices, fit, heldOut, key, leftPositive, false);
    String axisSource = "infer-side".equals(args[7]) ? "unverified default" : "command line";
    if("infer-side".equals(args[7]) && result.proposal() != null) {
      final int forward = StudioNpcAnalyzer.toeForwardSign(vertices, fit, result.proposal());
      if(forward != 0) {
        axisSource = "inferred from feet";
        leftPositive = forward < 0;
        result = StudioNpcAnalyzer.analyze(vertices, fit, heldOut, key, leftPositive, true);
      }
    }
    final String modelSha = StudioCharacterGlb.sha256(model);
    final String axis = leftPositive ? "left-positive-x" : "left-negative-x";
    final var orderedPins = new java.util.ArrayList<>(List.of(NpcAnalysisProfile.VERSION, modelSha, axis, Integer.toString(key)));
    fit.forEach(clip -> orderedPins.add("fit:" + clip.sha256));
    heldOut.forEach(clip -> orderedPins.add("held-out:" + clip.sha256));
    final String evidenceSha = StudioCharacterGlb.sha256(String.join("\n", orderedPins).getBytes(java.nio.charset.StandardCharsets.UTF_8));
    final var report = new java.util.TreeMap<String, Object>();
    report.put("modelSha", modelSha);
    report.put("leftAxis", axis);
    report.put("axisSource", axisSource);
    report.put("evidenceSha", evidenceSha);
    final var omitted = omittedSlots(clips, fit, heldOut);
    report.put("omittedOwnedSlots", omitted);
    if(!omitted.isEmpty()) System.err.println("Warning: analysis excludes owned animation slots " + omitted);
    report.put("result", result);
    System.out.println(json.toJson(report));
    if(result.outcome() == StudioNpcAnalyzer.Outcome.MANUAL_CONFIRMATION || args.length == 12 && !"-".equals(args[8])) {
      System.err.println("Confirm anatomical left: " + axis + " (" + axisSource
        + "). Check the driver map and include leftAxis in the confirmation JSON. Rerun with the opposite axis if needed.");
    }
    if(args.length == 8) return;

    final Confirmation confirmation = readConfirmation(args[8], evidenceSha, axis, json);
    if(confirmation == null) {
      if(result.outcome() != StudioNpcAnalyzer.Outcome.AUTOMATIC) {
        throw new IOException("This evidence does not qualify for automatic package creation");
      }
    } else {
      final Map<String, String> declared = confirmation.missingRoles() == null ? Map.of() : confirmation.missingRoles();
      if(confirmation.inspected()) {
        // The side is part of what a person confirms; it is not inferred when the automatic analysis had nothing to infer from.
        if("infer-side".equals(args[7])) throw new IOException("The inspection route needs left-positive-x or left-negative-x");
        result = StudioNpcAnalyzer.analyzeInspected(vertices, fit, heldOut, key, leftPositive, confirmation.drivers(), declared);
      } else {
        result = StudioNpcAnalyzer.analyze(vertices, fit, heldOut, key, leftPositive, true, confirmation.drivers(), declared);
      }
      // The inspection route saves its measured residuals as evidence on standard output, passed or refused.
      if(confirmation.inspected()) System.out.println(json.toJson(result));
      if(result.outcome() == StudioNpcAnalyzer.Outcome.ABSTAIN) {
        throw new IOException("Confirmed mapping did not pass evidence validation: " + result.reasons());
      }
    }
    final Path source = Path.of(args[9]);
    final byte[] glb;
    try(final var stream = Files.newInputStream(source, StandardOpenOption.READ)) {
      glb = stream.readNBytes(Math.toIntExact(StudioCharacterGlb.MAX_FILE_BYTES + 1));
    }
    final var imported = StudioCharacterGlb.read(glb, source.getFileName().toString());
    if(!imported.ok()) throw new IOException("NPC GLB validation failed: " + imported.errors());
    final var jointRoles = StudioCharacterMapper.map(imported.model);
    if(!jointRoles.accepted()) {
      throw new IOException("Resolve the imported GLB joint roles before installing a dry-run package");
    }
    final var references = new java.util.ArrayList<NpcAnalysisProfile.ReferenceClip>();
    if(confirmation != null && confirmation.extraReferences() != null) {
      final var analyzed = new java.util.ArrayList<>(fit);
      analyzed.addAll(heldOut);
      for(final ExtraReference extra : confirmation.extraReferences()) {
        // An extra reference must be one of the clips that passed the residual and articulation checks above.
        final var clip = analyzed.stream().filter(c -> c.slot == extra.slot()).findFirst()
          .orElseThrow(() -> new IOException("Extra reference slot " + extra.slot() + " was not among the analyzed clips"));
        if(clip.sha256.equals(fit.getFirst().sha256)) throw new IOException("An extra reference must differ from the primary clip");
        final String problem = StudioNpcAnalyzer.checkExtraReference(fit.getFirst(), key, clip, extra.key(),
          confirmation.drivers(), confirmation.missingRoles(), vertices);
        if(problem != null) throw new IOException("Extra reference slot " + extra.slot() + " refused: " + problem);
        references.add(new NpcAnalysisProfile.ReferenceClip(clip.sha256, extra.key()));
      }
    }
    final NpcAnalysisProfile profile = StudioNpcAnalyzer.profile(model, vertices, fit.getFirst(), key, result,
      confirmation == null ? null : confirmation.drivers(), confirmation == null ? List.of() : confirmation.retainedParts(),
      evidenceSha, jointRoles, confirmation == null ? null : confirmation.missingRoles(),
      confirmation == null ? null : confirmation.coveredParts(), references);
    final Path state = Path.of(args[10]).toAbsolutePath().normalize();
    files.checkReferenceDestination(state);
    final var installed = NpcRegistry.installAnalysis(state, args[11], profile, glb);
    System.out.println(json.toJson(installed));
  }

  static Confirmation readConfirmation(final String file, final String evidenceSha, final String axis,
                                               final com.google.gson.Gson json) throws IOException {
    if("-".equals(file)) return null;
    final Confirmation confirmation;
    try(final var stream = Files.newInputStream(Path.of(file))) {
      final byte[] bytes = stream.readNBytes(8193);
      if(bytes.length > 8192) throw new IOException("NPC confirmation file exceeds 8 KiB");
      confirmation = json.fromJson(new String(bytes, java.nio.charset.StandardCharsets.UTF_8), Confirmation.class);
    }
    // Older confirmations bind the side through evidenceSha alone.
    if(confirmation == null || !evidenceSha.equals(confirmation.evidenceSha())
      || confirmation.leftAxis() != null && !axis.equals(confirmation.leftAxis())
      || confirmation.drivers() == null || confirmation.retainedParts() == null) {
      throw new IOException("Confirmation must bind the inspected evidence and classify every native part");
    }
    if(confirmation.route() != null && !confirmation.inspected()) throw new IOException("Unknown confirmation route, expected inspection");
    if(confirmation.extraReferences() != null && confirmation.extraReferences().stream().anyMatch(java.util.Objects::isNull)) {
      throw new IOException("NPC extraReferences must contain slot and key objects, not null");
    }
    return confirmation;
  }

  static List<Integer> omittedSlots(final List<StudioNativeReference.NativeClip> clips,
                                    final List<StudioNativeReference.NativeClip> fit,
                                    final List<StudioNativeReference.NativeClip> heldOut) {
    final var selected = new java.util.HashSet<Integer>();
    fit.forEach(clip -> selected.add(clip.slot));
    heldOut.forEach(clip -> selected.add(clip.slot));
    return clips.stream().map(clip -> clip.slot).filter(slot -> !selected.contains(slot)).distinct().sorted().toList();
  }

  private static List<StudioNativeReference.NativeClip> select(final List<StudioNativeReference.NativeClip> clips,
                                                              final String slots) {
    // "-" means none: only the inspection route can run without a held-out clip.
    if("-".equals(slots)) return List.of();
    return Arrays.stream(slots.split(",", -1)).mapToInt(Integer::parseInt)
      .mapToObj(slot -> clips.stream().filter(clip -> clip.slot == slot && !clip.bpe).findFirst()
        .orElseThrow(() -> new IllegalArgumentException("Unavailable owned standard animation slot " + slot))).toList();
  }
}
