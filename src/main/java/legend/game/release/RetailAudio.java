package legend.game.release;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

import static legend.game.release.ReleaseFiles.require;

/**
 * Structure of the Opus files the unpacker encodes on the player's computer. The encoder may produce different but equally
 * valid packets on another computer, so these files cannot always match the reference bytes. The Ogg container checks
 * (page CRC, order and end of stream) are in {@link RetailNativeProfile#oggIdentity}.
 */
final class RetailAudio {
  static final String RESOURCE = "retail-native-audio-v1.json";
  static final String PIN = "9d65bdcb96716c0381405600157769b2e171185e8ca8893f349efbcd6ac60b6c";
  private static final int PACKET_SAMPLES = 960;
  private static final int PAGE_PACKETS = 50;
  private static final int MAX_PACKET = 1275;
  private static final int PRE_SKIP = 312;
  private static final int SOURCE_RATE = 37_800;

  /** Channels, 20 ms packet count and file size of the reference extraction. */
  record Expected(int channels, int packets, long size) { }

  private RetailAudio() { }

  static Map<String, Expected> load(final byte[] encoded) throws IOException {
    require(ReleaseFiles.sha256(encoded).equals(PIN), "Untrusted retail audio profile");
    final JsonObject profile = JsonParser.parseString(new String(encoded, StandardCharsets.UTF_8)).getAsJsonObject();
    require(profile.get("schema").getAsString().equals("sc-hd-retail-native-audio-v1"), "Unsupported retail audio profile");
    final Map<String, Expected> files = new HashMap<>();
    profile.getAsJsonObject("files").entrySet().forEach(entry -> {
      final var value = entry.getValue().getAsJsonObject();
      files.put(entry.getKey(), new Expected(value.get("channels").getAsInt(), value.get("packets").getAsInt(), value.get("size").getAsLong()));
    });
    return files;
  }

  /** Collects the first structural problem without rejecting it, because an exact reference match needs no further check. */
  static final class Structure {
    private final Expected expected;
    private int packets;
    private String problem;

    Structure(final Expected expected) {
      this.expected = expected;
    }

    void page(final int index, final long granule, final byte[] lacing, final byte[] data) {
      if(this.problem == null) {
        this.problem = this.check(index, granule, lacing, data);
      }
    }

    void requireSound() throws IOException {
      require(this.problem == null, this.problem);
      require(this.packets == this.expected.packets(),
          "Expected " + this.expected.packets() + " audio packets, found " + this.packets);
    }

    private String check(final int index, final long granule, final byte[] lacing, final byte[] data) {
      int count = 0;
      int start = 0;
      int size = 0;
      for(final byte lace : lacing) {
        size += lace & 255;
        if((lace & 255) != 255) {
          if(index >= 2 && !twentyMilliseconds(data, start, size)) {
            return "Invalid Opus packet at page " + index;
          }
          start += size;
          size = 0;
          count++;
        }
      }
      if(size != 0) {
        return "Unexpected continued Opus packet at page " + index;
      }
      if(index == 0) {
        return count == 1 && granule == 0 && this.head(data) ? null : "Unexpected Opus header";
      }
      if(index == 1) {
        return count == 1 && granule == 0 && data.length >= 16
            && new String(data, 0, 8, StandardCharsets.US_ASCII).equals("OpusTags") ? null : "Unexpected Opus tags";
      }
      this.packets += count;
      final int full = Math.min((index - 1) * PAGE_PACKETS, this.expected.packets());
      return this.packets == full && granule == (long)full * PACKET_SAMPLES ? null : "Unexpected audio length at page " + index;
    }

    private boolean head(final byte[] data) {
      if(data.length != 19 || !new String(data, 0, 8, StandardCharsets.US_ASCII).equals("OpusHead")) {
        return false;
      }
      final ByteBuffer fields = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);
      return data[8] == 1 && data[9] == this.expected.channels() && fields.getShort(10) == PRE_SKIP
          && fields.getInt(12) == SOURCE_RATE && fields.getShort(16) == 0 && data[18] == 0;
    }
  }

  /** The unpacker writes one 20 ms frame per packet (RFC 6716, section 3.1). */
  private static boolean twentyMilliseconds(final byte[] data, final int start, final int size) {
    if(size < 1 || size > MAX_PACKET || (data[start] & 3) != 0) {
      return false;
    }
    final int config = (data[start] & 255) >>> 3;
    return config < 12 ? (config & 3) == 1 : config < 16 ? (config & 1) == 1 : (config & 3) == 3;
  }
}