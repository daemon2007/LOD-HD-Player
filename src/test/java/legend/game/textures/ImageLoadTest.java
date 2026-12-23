package legend.game.textures;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.IOException;
import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.assertEquals;

/** Freeing the native decode buffer must not corrupt the copied bytes, even across many loads. */
class ImageLoadTest {
  @Test
  void decodedBytesSurviveFreeingTheNativeBuffer(@TempDir final Path dir) throws IOException {
    final BufferedImage source = new BufferedImage(4, 2, BufferedImage.TYPE_INT_ARGB);
    source.setRGB(0, 0, 0xff102030);
    source.setRGB(3, 1, 0x80a0b0c0);
    final Path png = dir.resolve("t.png");
    ImageIO.write(source, "png", png.toFile());

    for(int i = 0; i < 200; i++) {
      final Image image = Image.load(png);
      assertEquals(4, image.width);
      assertEquals(2, image.height);
      assertEquals(4 * 2 * 4, image.data.length);
      assertEquals(0x10, image.data[0] & 0xff);
      assertEquals(0x20, image.data[1] & 0xff);
      assertEquals(0x30, image.data[2] & 0xff);
      assertEquals(0xff, image.data[3] & 0xff);
      assertEquals(0xa0, image.data[(1 * 4 + 3) * 4] & 0xff);
      assertEquals(0x80, image.data[(1 * 4 + 3) * 4 + 3] & 0xff);
    }
  }
}
