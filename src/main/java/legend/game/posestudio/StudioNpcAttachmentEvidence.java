package legend.game.posestudio;

import org.joml.Matrix3d;
import org.joml.Vector3d;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** Measures a directed native attachment without assuming a skeleton in the native part table. */
final class StudioNpcAttachmentEvidence {
  static final double MAX_AUTOMATIC_RESIDUAL = 0.03;
  static final double RADIANS_PER_UNIT = 2.0 * Math.PI / 4096.0;

  record Residual(int slot, double p90OverHeight) { }

  private StudioNpcAttachmentEvidence() { }

  static List<Residual> measure(final int parent, final int child, final double height,
                                final List<StudioNativeReference.NativeClip> fit,
                                final List<StudioNativeReference.NativeClip> heldOut) {
    if(parent < 0 || child < 0 || parent == child || !Double.isFinite(height) || height <= 0
      || fit.size() < 2 || heldOut.isEmpty()) {
      throw new IllegalArgumentException("NPC attachment requires separate drivers, a positive body height, and independent motions");
    }

    final var seen = new ArrayList<short[][][]>();
    final var samples = new ArrayList<Vector3d>();
    for(final var clip : fit) {
      samples.addAll(offsets(clip, parent, child, seen));
    }
    final var pivot = pivot(samples);

    final var measurements = new ArrayList<Residual>(heldOut.size());
    for(final var clip : heldOut) {
      final double[] errors = offsets(clip, parent, child, seen).stream()
        .mapToDouble(offset -> pivot.distance(offset) / height).sorted().toArray();
      final double p90 = errors[(int)Math.ceil(errors.length * 0.90) - 1];
      if(!Double.isFinite(p90)) throw new IllegalArgumentException("Non-finite NPC attachment residual");
      measurements.add(new Residual(clip.slot, p90));
    }
    return List.copyOf(measurements);
  }

  static double fitResidual(final int parent, final int child, final double height,
                            final List<StudioNativeReference.NativeClip> fit) {
    final var seen = new ArrayList<short[][][]>();
    final var samples = new ArrayList<Vector3d>();
    final var byClip = new ArrayList<List<Vector3d>>();
    for(final var clip : fit) {
      final var offsets = offsets(clip, parent, child, seen);
      byClip.add(offsets);
      samples.addAll(offsets);
    }
    final var pivot = pivot(samples);
    return byClip.stream().mapToDouble(clip -> {
      final var errors = clip.stream().mapToDouble(offset -> pivot.distance(offset) / height).sorted().toArray();
      return errors[(int)Math.ceil(errors.length * 0.90) - 1];
    }).max().orElseThrow();
  }

  /** Worst residual of one role for the confirmed-by-inspection route, and what each clip contributed. */
  record Inspected(double worst, List<Residual> perClip) { }

  /**
   * Inspection-route measurement: every clip (fit and held-out) is checked against one pivot pooled over the fit
   * clips, and the fit clips are also checked against their own pool. Unlike {@link #measure} it accepts any list of at
   * least two distinct clips in total, with or without a held-out clip. The automatic route does not use it.
   */
  static Inspected inspect(final int parent, final int child, final double height,
                           final List<StudioNativeReference.NativeClip> fit,
                           final List<StudioNativeReference.NativeClip> heldOut) {
    if(parent < 0 || child < 0 || parent == child || !Double.isFinite(height) || height <= 0
      || fit.isEmpty() || fit.size() + heldOut.size() < 2) {
      throw new IllegalArgumentException("NPC inspection requires separate drivers, a positive body height, and two motions");
    }
    final var seen = new ArrayList<short[][][]>();
    final var samples = new ArrayList<Vector3d>();
    final var fitOffsets = new ArrayList<List<Vector3d>>();
    for(final var clip : fit) {
      final var offsets = offsets(clip, parent, child, seen);
      fitOffsets.add(offsets);
      samples.addAll(offsets);
    }
    final var pivot = pivot(samples);
    final var results = new ArrayList<Residual>();
    double worst = 0;
    for(int i = 0; i < fit.size(); i++) {
      final double p90 = p90(fitOffsets.get(i), pivot, height);
      results.add(new Residual(fit.get(i).slot, p90));
      worst = Math.max(worst, p90);
    }
    for(final var clip : heldOut) {
      final double p90 = p90(offsets(clip, parent, child, seen), pivot, height);
      results.add(new Residual(clip.slot, p90));
      worst = Math.max(worst, p90);
    }
    return new Inspected(worst, List.copyOf(results));
  }

  private static double p90(final List<Vector3d> offsets, final Vector3d pivot, final double height) {
    final double[] errors = offsets.stream().mapToDouble(offset -> pivot.distance(offset) / height).sorted().toArray();
    final double value = errors[(int)Math.ceil(errors.length * 0.90) - 1];
    if(!Double.isFinite(value)) throw new IllegalArgumentException("Non-finite NPC attachment residual");
    return value;
  }

  /** One clip's view of a link: slide about its own median, change in link length, and distance from the pooled pivot. */
  record Diagnostic(int slot, int keys, double ownSlide, double lengthSpread, double pooled) { }

  /** Read-only investigation of how a single link moves in each clip. Not used to accept anything. */
  static List<Diagnostic> diagnose(final int parent, final int child, final double height,
                                   final List<StudioNativeReference.NativeClip> clips) {
    final var seen = new ArrayList<short[][][]>();
    final var all = new ArrayList<Vector3d>();
    final var perClip = new ArrayList<List<Vector3d>>();
    for(final var clip : clips) {
      final var offsets = offsets(clip, parent, child, seen);
      perClip.add(offsets);
      all.addAll(offsets);
    }
    final var pooled = pivot(all);
    final var out = new ArrayList<Diagnostic>();
    for(int i = 0; i < clips.size(); i++) {
      final var offsets = perClip.get(i);
      final double[] lengths = offsets.stream().mapToDouble(Vector3d::length).toArray();
      final double typical = median(lengths.clone());
      final double[] spread = Arrays.stream(lengths).map(v -> Math.abs(v - typical) / height).sorted().toArray();
      out.add(new Diagnostic(clips.get(i).slot, offsets.size(), p90(offsets, pivot(offsets), height),
        spread[(int)Math.ceil(spread.length * 0.90) - 1], p90(offsets, pooled, height)));
    }
    return List.copyOf(out);
  }

  private static Vector3d pivot(final List<Vector3d> samples) {
    return new Vector3d(median(samples.stream().mapToDouble(v -> v.x).toArray()),
      median(samples.stream().mapToDouble(v -> v.y).toArray()),
      median(samples.stream().mapToDouble(v -> v.z).toArray()));
  }

  private static List<Vector3d> offsets(final StudioNativeReference.NativeClip clip, final int parent,
                                         final int child, final List<short[][][]> seen) {
    if(clip.bpe || clip.partCount > 32 || Math.max(parent, child) >= clip.partCount
      || clip.poses == null || clip.poses.length == 0) {
      throw new IllegalArgumentException("Unsupported NPC attachment clip");
    }
    for(final short[][][] motion : seen) {
      if(Arrays.deepEquals(motion, clip.poses)) {
        throw new IllegalArgumentException("Duplicate decoded motion in NPC attachment evidence");
      }
    }
    seen.add(clip.poses);

    final var offsets = new ArrayList<Vector3d>(clip.poses.length);
    final var inverse = new Matrix3d();
    for(final short[][] key : clip.poses) {
      if(key.length != clip.partCount || key[parent].length != 6 || key[child].length != 6) {
        throw new IllegalArgumentException("Inconsistent NPC attachment pose");
      }
      final short[] from = key[parent];
      final short[] to = key[child];
      inverse.rotationZYX(from[2] * RADIANS_PER_UNIT, from[1] * RADIANS_PER_UNIT,
        from[0] * RADIANS_PER_UNIT).transpose();
      offsets.add(inverse.transform(new Vector3d(to[3] - from[3], to[4] - from[4], to[5] - from[5])));
    }
    return offsets;
  }

  private static double median(final double[] values) {
    Arrays.sort(values);
    return (values[(values.length - 1) / 2] + values[values.length / 2]) / 2.0;
  }
}
