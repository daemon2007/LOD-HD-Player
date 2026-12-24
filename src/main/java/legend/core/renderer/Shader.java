package legend.core.renderer;

import java.io.IOException;

public interface Shader<Options extends ShaderOptions> {
  void reload() throws IOException;
  Options makeOptions();
  void bindUniformBlock(CharSequence name, int binding);
  void use();
  void delete();

  /** False when a stage did not compile or the program did not link (the API only logs that). The default suits back ends that have no such failure. */
  default boolean usable() {
    return true;
  }

  /** Names of uniforms and uniform blocks that were asked for and are not in the program. Empty for back ends that do not track it. */
  default java.util.Set<String> missingUniforms() {
    return java.util.Set.of();
  }

  ShaderUniformVec2 uniformVec2(final String name);
  ShaderUniformVec3 uniformVec3(final String name);
  ShaderUniformVec4 uniformVec4(final String name);
  ShaderUniformMat4 uniformMat4(final String name);
  ShaderUniformInt uniformInt(final String name);
  ShaderUniformFloat uniformFloat(final String name);
}
