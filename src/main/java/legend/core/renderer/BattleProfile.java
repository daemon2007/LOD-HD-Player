package legend.core.renderer;

import java.io.BufferedWriter;
import java.io.IOException;
import java.lang.management.GarbageCollectorMXBean;
import java.lang.management.ManagementFactory;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

/**
 * Smooth battles trial: opt-in frame cost breakdown. Off unless {@code -Dsmoothbattles.profile=<file>} is set; when off every call is a
 * single boolean test. One {@code P} line per drawn frame holds the time spent in each named part (nanoseconds) plus garbage collection time;
 * a {@code Q} line holds a graphics card timer query result for an earlier frame (the card runs behind the CPU).
 * <ul>
 *   <li>{@code tick} the game callback of a step frame: game step, scripts and queueing everything, including the HD bodies</li>
 *   <li>{@code hdQueue} all HD body queueing (inside {@code tick})</li>
 *   <li>{@code solve} pose solving incl. the reach second pass, corrections and grips (inside {@code hdQueue})</li>
 *   <li>{@code skin} CPU skinning of the whole mesh on a step frame (inside {@code hdQueue})</li>
 *   <li>{@code upload} mesh upload to the card on a step frame (inside {@code hdQueue})</li>
 *   <li>{@code enemyQueue} queueing of an HD enemy body (inside {@code tick}; not part of hdQueue)</li>
 *   <li>{@code record} recording the pose for blending (inside {@code hdQueue})</li>
 *   <li>{@code blend} the whole of an HD in-between frame blend, of which {@code blendSkin} is CPU skinning and {@code blendUpload} the upload</li>
 *   <li>{@code render} submitting all batches (draw calls) to the card</li>
 *   <li>{@code swap} buffer swap of the previous frame, measured at the start of this frame's loop iteration</li>
 * </ul>
 */
public final class BattleProfile {
  private static final String PATH = System.getProperty("smoothbattles.profile");
  public static final boolean ON = PATH != null && !PATH.isBlank();

  public static final int TICK = 0, HD_QUEUE = 1, SOLVE = 2, SKIN = 3, UPLOAD = 4, RECORD = 5, BLEND = 6, BLEND_SKIN = 7, BLEND_UPLOAD = 8, RENDER = 9, SWAP = 10, ENEMY_QUEUE = 11;
  private static final String[] NAMES = {"tick", "hdQueue", "solve", "skin", "upload", "record", "blend", "blendSkin", "blendUpload", "render", "swap", "enemyQueue"};
  private static final long[] ACC = new long[NAMES.length];

  private static BufferedWriter writer;
  private static long frameNumber;
  private static long gcBase;
  private static boolean headerWritten;

  // Graphics card timer queries: a small ring so that results are read a few frames late and never stall the pipeline
  private static final int RING = 6;
  private static final int[] QUERIES = new int[RING];
  private static final long[] QUERY_FRAME = new long[RING];
  private static boolean queriesReady;
  private static boolean queriesBroken;
  private static boolean queryOpen;
  private static int ringWrite;
  private static int ringRead;
  private static int ringCount;

  private BattleProfile() { }

  /** Start time of a part, or 0 when profiling is off */
  public static long start() {
    return ON ? System.nanoTime() : 0L;
  }

  /** Adds the time since {@code start} to a part of the current frame */
  public static void add(final int part, final long start) {
    if(ON) {
      synchronized(ACC) {
        ACC[part] += System.nanoTime() - start;
      }
    }
  }

  private static long gcMillis() {
    long total = 0;
    for(final GarbageCollectorMXBean bean : ManagementFactory.getGarbageCollectorMXBeans()) {
      total += Math.max(0, bean.getCollectionTime());
    }
    return total;
  }

  /** Called at the start of a draw, after the buffer swap */
  public static void frameStart() {
    if(!ON) {
      return;
    }

    gcBase = gcMillis();
  }

  /** Called at the end of a draw; writes the line of this frame and resets the parts */
  public static synchronized void frameEnd(final boolean ticked, final long drawStartNanos) {
    if(!ON) {
      return;
    }

    final long end = System.nanoTime();
    final StringBuilder line = new StringBuilder("P,").append(frameNumber).append(',').append(ticked ? 1 : 0).append(',').append(drawStartNanos).append(',').append(end);

    synchronized(ACC) {
      for(int i = 0; i < ACC.length; i++) {
        line.append(',').append(ACC[i]);
        ACC[i] = 0;
      }
    }

    line.append(',').append(gcMillis() - gcBase);
    write(line.toString());
    readQueries();
    frameNumber++;
  }

  private static void write(final String text) {
    try {
      if(writer == null) {
        writer = Files.newBufferedWriter(Path.of(PATH), StandardCharsets.UTF_8);
        Runtime.getRuntime().addShutdownHook(new Thread(() -> {
          synchronized(BattleProfile.class) {
            try {
              writer.close();
            } catch(final IOException ignored) {
            }
          }
        }));
      }

      if(!headerWritten) {
        headerWritten = true;
        writer.write("H,frame,ticked,drawStart,drawEnd," + String.join(",", NAMES) + ",gcMillis\n");
      }

      writer.write(text);
      writer.write('\n');
    } catch(final IOException ignored) {
      // Measurement only
    }
  }

  /** Begins the card timer around the batch submission of this frame */
  public static void gpuBegin() {
    if(!ON || queriesBroken || queryOpen || ringCount >= RING) {
      return;
    }

    try {
      if(!queriesReady) {
        for(int i = 0; i < RING; i++) {
          QUERIES[i] = org.lwjgl.opengl.GL15C.glGenQueries();
        }

        queriesReady = true;
      }

      org.lwjgl.opengl.GL33C.glBeginQuery(org.lwjgl.opengl.GL33C.GL_TIME_ELAPSED, QUERIES[ringWrite]);
      QUERY_FRAME[ringWrite] = frameNumber;
      queryOpen = true;
    } catch(final Throwable t) {
      queriesBroken = true;
    }
  }

  public static void gpuEnd() {
    if(!ON || !queryOpen) {
      return;
    }

    try {
      org.lwjgl.opengl.GL33C.glEndQuery(org.lwjgl.opengl.GL33C.GL_TIME_ELAPSED);
      ringWrite = (ringWrite + 1) % RING;
      ringCount++;
    } catch(final Throwable t) {
      queriesBroken = true;
    }

    queryOpen = false;
  }

  private static void readQueries() {
    if(queriesBroken || !queriesReady) {
      return;
    }

    try {
      while(ringCount > 0 && org.lwjgl.opengl.GL15C.glGetQueryObjecti(QUERIES[ringRead], org.lwjgl.opengl.GL15C.GL_QUERY_RESULT_AVAILABLE) != 0) {
        final long nanos = org.lwjgl.opengl.GL33C.glGetQueryObjecti64(QUERIES[ringRead], org.lwjgl.opengl.GL15C.GL_QUERY_RESULT);
        write("Q," + QUERY_FRAME[ringRead] + ',' + nanos);
        ringRead = (ringRead + 1) % RING;
        ringCount--;
      }
    } catch(final Throwable t) {
      queriesBroken = true;
    }
  }
}
