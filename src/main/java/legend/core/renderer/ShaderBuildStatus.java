package legend.core.renderer;

/**
 * Whether a shader program was built without a compile or link failure. The graphics API reports both failures by log only and still hands back
 * a program object, so a caller that must not draw with a broken program (graphics card skinning) asks this before it advertises the shader.
 */
public final class ShaderBuildStatus {
  private boolean compileFailed;
  private boolean linkFailed;
  private final java.util.Set<String> missing = new java.util.TreeSet<>();

  public void reset() {
    this.compileFailed = false;
    this.linkFailed = false;
    this.missing.clear();
  }

  /** A uniform or uniform block the program does not have. Not a failure by itself (most shaders lack some); a caller that needs one asks {@link #missing()}. */
  public void missing(final String name) {
    this.missing.add(name);
  }

  public java.util.Set<String> missing() {
    return java.util.Collections.unmodifiableSet(this.missing);
  }

  public void compileFailed() {
    this.compileFailed = true;
  }

  public void linkFailed() {
    this.linkFailed = true;
  }

  public boolean usable() {
    return !this.compileFailed && !this.linkFailed;
  }

  public String problem() {
    if(this.compileFailed) {
      return "a stage did not compile";
    }

    return this.linkFailed ? "the program did not link" : null;
  }
}
