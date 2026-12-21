package legend.game.release;

import legend.core.audio.opus.OpusFile;
import org.junit.jupiter.api.Test;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.util.Arrays;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class RetailAudioTest {
  private static final int PACKETS = 120;
  private static final int PAGES = 5;
  private static final byte CELT_20_MS = (byte)(31 << 3);
  private static final byte CELT_10_MS = (byte)(30 << 3);
  private static final RetailAudio.Expected EXPECTED = new RetailAudio.Expected(1, PACKETS, 0);

  @Test
  void bundledProfileCoversEveryConvertedTrack() throws IOException {
    final var files = RetailAudio.load(ReleaseRuntime.resource(RetailAudio.RESOURCE));
    assertEquals(41, files.size());
    assertEquals(new RetailAudio.Expected(1, 822, 265_999), files.get("XA/LODXA00.XA/1.opus"));
    assertEquals(2, files.get("XA/LODXA03.XA/1.opus").channels());
    new RetailNativeProfile(ReleaseRuntime.resource("retail-native-profile-v1.json"));
    assertThrows(IOException.class, () -> RetailAudio.load(new byte[] {'{', '}'}));
  }

  @Test
  void referenceAndDifferentlyEncodedAudioAreAccepted() throws IOException {
    final byte[] reference = audio(1, PACKETS, CELT_20_MS, 300, 1);
    final String sha256 = identity(reference);
    assertTrue(matches(reference, sha256));
    // The stream serial is random for every extraction.
    assertTrue(matches(audio(1, PACKETS, CELT_20_MS, 300, 1), sha256));

    final byte[] sameSize = audio(1, PACKETS, CELT_20_MS, 300, 2);
    assertNotEquals(sha256, identity(sameSize));
    assertFalse(matches(sameSize, sha256));
    assertFalse(matches(audio(1, PACKETS, CELT_20_MS, 290, 3), sha256));
  }

  @Test
  void damagedAudioIsRejected() {
    final byte[] variant = audio(1, PACKETS, CELT_20_MS, 300, 2);
    final byte[] flipped = variant.clone();
    flipped[flipped.length / 2] ^= 1;
    assertRejected(flipped, "Invalid Ogg CRC");
    assertRejected(Arrays.copyOf(variant, variant.length - 1), "Truncated Ogg packet");
    assertRejected(new byte[0], "Unexpected Ogg page count");
  }

  @Test
  void wrongLengthOrFormatIsRejected() {
    // Same page count, one packet short or long.
    assertRejected(audio(1, PACKETS - 1, CELT_20_MS, 300, 2), "Unexpected audio length");
    assertRejected(audio(1, PACKETS + 1, CELT_20_MS, 300, 2), "Unexpected audio length");
    assertRejected(audio(1, PACKETS + 50, CELT_20_MS, 300, 2), "Unexpected Ogg page count");
    assertRejected(audio(2, PACKETS, CELT_20_MS, 300, 2), "Unexpected Opus header");
    assertRejected(audio(1, PACKETS, CELT_10_MS, 300, 2), "Invalid Opus packet");
    assertRejected(audio(1, PACKETS, (byte)(CELT_20_MS | 1), 300, 2), "Invalid Opus packet");
    assertRejected(audio(1, PACKETS, CELT_20_MS, 0, 2), "Invalid Opus packet");
  }

  private static byte[] audio(final int channels, final int packets, final byte toc, final int size, final int seed) {
    final var file = new OpusFile((byte)channels, (short)312, 37_800);
    for(int packet = 0; packet < packets; packet++) {
      final byte[] data = new byte[size];
      Arrays.fill(data, (byte)(seed * 31 + packet));
      if(size != 0) {
        data[0] = toc;
      }
      file.addOpusSegment(data);
    }
    return file.toBytes();
  }

  private static String identity(final byte[] audio) throws IOException {
    return RetailNativeProfile.oggIdentity(new ByteArrayInputStream(audio), PAGES);
  }

  private static boolean matches(final byte[] audio, final String sha256) throws IOException {
    return RetailNativeProfile.matchesReference(new ByteArrayInputStream(audio), sha256, PAGES, EXPECTED);
  }

  private static void assertRejected(final byte[] audio, final String reason) {
    final var failure = assertThrows(IOException.class, () -> matches(audio, "0".repeat(64)));
    assertTrue(failure.getMessage().contains(reason), failure.getMessage());
  }
}
