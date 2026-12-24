package legend.core.platform;

import legend.core.platform.input.InputClass;
import legend.core.renderer.RenderApi;

import java.nio.file.Path;

public abstract class Window {
  private final WindowEvents events = new WindowEvents(this);

  public abstract RenderApi getRenderApi();

  protected abstract void destroy();
  protected abstract boolean shouldClose();

  public WindowEvents events() {
    return this.events;
  }

  public abstract void show();
  public abstract void close();

  public abstract void updateMonitor();
  public abstract void makeFullscreen();
  public abstract void makeWindowed();
  public abstract void centerWindow();

  public abstract void setTitle(final String title);

  public abstract int getWidth();
  public abstract int getHeight();
  public abstract boolean hasFocus();

  public abstract InputClass getInputClass();
  public abstract void startTextInput();
  public abstract void stopTextInput();

  public abstract void disableCursor();
  public abstract void showCursor();
  public abstract void hideCursor();
  public abstract void useNormalCursor();
  public abstract void usePointerCursor();
  public abstract void setWindowIcon(final Path path);

  public abstract void setFpsLimit(final int limit);
  public abstract int getFpsLimit();

  /** Sets the frame rate when {@code framesPerStep} frames make up one step of the game; a window that doesn't pace frames ignores the second number. */
  public void setFpsLimit(final int limit, final int framesPerStep) {
    this.setFpsLimit(limit);
  }

  /** If the next frame is already due, the current frame is skipped (counted as drawn) and this returns true. Windows that don't pace frames never skip. */
  public boolean skipLateFrame() {
    return false;
  }

  private boolean keepPressed;

  /** Call during a frame's draw event while it is an in-between frame of a tick, which the game never sees: input presses then survive the frame, until a frame that ticks the game */
  public void setKeepPressed(final boolean keepPressed) {
    this.keepPressed = keepPressed;
  }

  /** Draws one frame, then clears one-frame input unless the frame asked for it to be kept */
  protected final void drawFrame(final PlatformManager manager) {
    this.keepPressed = false;
    this.events().onDraw();

    if(!this.keepPressed) {
      manager.clearPressed();
    }
  }
}
