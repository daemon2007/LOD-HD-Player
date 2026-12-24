package legend.core.renderer;

/** Options of the skinned variant of the standard shader: everything standard has, plus the joint palette */
public class ShaderOptionsSkinned extends ShaderOptionsStandard {
  private final ShaderUniformVec4 jointPalette;

  public ShaderOptionsSkinned(final ShaderUniformFloat modelIndex, final ShaderUniformVec3 colourUniform, final ShaderUniformVec2 uvOffsetUniform, final ShaderUniformVec2 clutUniform, final ShaderUniformVec2 tpageUniform, final ShaderUniformFloat discardTranslucency, final ShaderUniformFloat translucency, final ShaderUniformFloat alpha, final ShaderUniformFloat useTextureAlpha, final ShaderUniformVec4 jointPalette) {
    super(modelIndex, colourUniform, uvOffsetUniform, clutUniform, tpageUniform, discardTranslucency, translucency, alpha, useTextureAlpha);
    this.jointPalette = jointPalette;
  }

  /** {@code vec4}s, 6 per joint */
  public ShaderOptionsSkinned jointPalette(final java.nio.FloatBuffer palette) {
    this.jointPalette.set(palette);
    return this;
  }
}
