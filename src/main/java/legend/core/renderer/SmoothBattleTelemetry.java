package legend.core.renderer;

import java.io.BufferedWriter;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

/**
 * Smooth battles trial: opt-in measurement log for the 20 versus 60 comparison. Off unless {@code -Dsmoothbattles.telemetry=<file>} is set.
 * <ul>
 *   <li>{@code F,nanos,ticked,tick,frame,frames,drawStartNanos} one line per drawn frame; {@code ticked} is 1 if the game ticked on that frame</li>
 *   <li>{@code G,nanos,distance,body,blended} hand-to-weapon distance of an HD body on that frame</li>
 *   <li>{@code S,nanos,label,reason} an HD body that is not being blended for this tick</li>
 * </ul>
 */
public final class SmoothBattleTelemetry {
  private static final String PATH = System.getProperty("smoothbattles.telemetry");
  public static final boolean ON = PATH != null && !PATH.isBlank();
  private static BufferedWriter writer;

  private SmoothBattleTelemetry() { }

  private static synchronized void write(final String line) {
    if(!ON) {
      return;
    }

    try {
      if(writer == null) {
        writer = Files.newBufferedWriter(Path.of(PATH), StandardCharsets.UTF_8);
        Runtime.getRuntime().addShutdownHook(new Thread(SmoothBattleTelemetry::close));
      }

      writer.write(line);
      writer.write('\n');
    } catch(final IOException ignored) {
      // Measurement only, never takes the game down
    }
  }

  private static synchronized void close() {
    try {
      if(writer != null) {
        writer.close();
        writer = null;
      }
    } catch(final IOException ignored) {
    }
  }

  public static void frame(final boolean ticked, final long tick, final int frame, final int frames, final long drawStartNanos) {
    if(ON) {
      write("F," + System.nanoTime() + ',' + (ticked ? 1 : 0) + ',' + tick + ',' + frame + ',' + frames + ',' + drawStartNanos);
    }
  }

  public static void grip(final Object body, final float distance, final boolean blended) {
    if(ON && !Float.isNaN(distance)) {
      write("G," + System.nanoTime() + ',' + distance + ',' + String.valueOf(body).replace(',', ' ') + ',' + (blended ? 1 : 0));
    }
  }

  public static void mark(final String label) {
    if(ON) {
      write("M," + System.nanoTime() + ',' + label);
    }
  }

  public static void snap(final String label, final String reason) {
    if(ON) {
      write("S," + System.nanoTime() + ',' + label + ',' + reason);
    }
  }
}
