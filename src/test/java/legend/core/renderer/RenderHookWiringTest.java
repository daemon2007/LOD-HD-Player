package legend.core.renderer;

import com.sun.source.tree.BinaryTree;
import com.sun.source.tree.BlockTree;
import com.sun.source.tree.CompilationUnitTree;
import com.sun.source.tree.ExpressionStatementTree;
import com.sun.source.tree.ExpressionTree;
import com.sun.source.tree.LambdaExpressionTree;
import com.sun.source.tree.LiteralTree;
import com.sun.source.tree.MethodInvocationTree;
import com.sun.source.tree.ParenthesizedTree;
import com.sun.source.tree.Tree;
import com.sun.source.tree.VariableTree;
import com.sun.source.util.JavacTask;
import com.sun.source.util.TreeScanner;
import com.sun.source.util.Trees;
import org.junit.jupiter.api.Test;

import javax.tools.Diagnostic;
import javax.tools.DiagnosticCollector;
import javax.tools.JavaFileObject;
import javax.tools.ToolProvider;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.function.BiConsumer;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

class RenderHookWiringTest {
  private static final Path SOURCE = Path.of("src", "main", "java").toAbsolutePath();
  private static final Path CONTEXT = SOURCE.resolve("legend/game/combat/trellis/HdRenderContext.java");
  // Existing native uses may disappear during a port, but the allowances must not grow.
  private static final Map<Path, Integer> NATIVE_OFFSETS = Map.of(
    SOURCE.resolve("legend/game/submap/AttachedSobjEffect.java"), 2,
    SOURCE.resolve("legend/game/submap/RetailSubmap.java"), 1,
    SOURCE.resolve("legend/game/submap/SMap.java"), 4);

  @Test
  void legacyScreenCenteringDoesNotSpreadOutsideTheAdapter() throws IOException {
    final List<Path> candidates = new ArrayList<>();
    try(final var sources = Files.walk(SOURCE)) {
      for(final Path path : sources.filter(p -> p.toString().endsWith(".java")).toList()) {
        if(!path.equals(CONTEXT) && Files.readString(path).contains("getScreenOffset")) {
          candidates.add(path);
        }
      }
    }
    final List<String> violations = new ArrayList<>();
    parse(candidates, (unit, trees) -> {
      final Path path = Path.of(unit.getSourceFile().toUri());
      final int priorUses = NATIVE_OFFSETS.getOrDefault(path, 0);
      new TreeScanner<Void, Void>() {
        private int xUses;
        private int yUses;

        @Override
        public Void visitBinary(final BinaryTree node, final Void unused) {
          if(node.getKind() == Tree.Kind.MINUS && unwrap(node.getRightOperand()) instanceof final LiteralTree literal
            && literal.getValue() instanceof final Number pixels) {
            final double value = pixels.doubleValue();
            final boolean extraX = value == 184 && hasOffset(node.getLeftOperand(), "getScreenOffsetX") && ++this.xUses > priorUses;
            final boolean extraY = value == 120 && hasOffset(node.getLeftOperand(), "getScreenOffsetY") && ++this.yUses > priorUses;
            if(extraX || extraY) {
              final long position = trees.getSourcePositions().getStartPosition(unit, node);
              violations.add(SOURCE.relativize(path) + ":" + unit.getLineMap().getLineNumber(position));
            }
          }
          return super.visitBinary(node, unused);
        }
      }.scan(unit, null);
    });
    assertTrue(violations.isEmpty(), () -> "Use HdRenderContext instead of direct screen centering: " + violations);
  }

  @Test
  void windowDrawStartsMeasurementBeforeWorkAndCommitsItAfterMovement() throws IOException {
    final List<LambdaExpressionTree> callbacks = new ArrayList<>();
    parse(List.of(SOURCE.resolve("legend/core/renderer/RenderEngine.java")), (unit, trees) ->
      new TreeScanner<Void, Void>() {
        @Override
        public Void visitMethodInvocation(final MethodInvocationTree node, final Void unused) {
          if(node.getMethodSelect().toString().equals("this.window.events().onDraw")) {
            assertEquals(1, node.getArguments().size());
            callbacks.add(assertInstanceOf(LambdaExpressionTree.class, node.getArguments().getFirst()));
          }
          return super.visitMethodInvocation(node, unused);
        }
      }.scan(unit, null));

    assertEquals(1, callbacks.size(), "Expected exactly one renderer window draw callback");
    final var statements = assertInstanceOf(BlockTree.class, callbacks.getFirst().getBody()).getStatements();
    final var measurement = assertInstanceOf(VariableTree.class, statements.getFirst());
    assertEquals("this.frameTiming.begin(RECORD_QUALIFICATION_FRAMES)", measurement.getInitializer().toString());
    assertEquals("this.handleMovement()", assertInstanceOf(ExpressionStatementTree.class,
      statements.get(statements.size() - 2)).getExpression().toString());
    assertEquals("this.frameTiming.commit(" + measurement.getName() + ")",
      assertInstanceOf(ExpressionStatementTree.class, statements.getLast()).getExpression().toString());
  }

  private static ExpressionTree unwrap(final ExpressionTree expression) {
    return expression instanceof final ParenthesizedTree grouped ? unwrap(grouped.getExpression()) : expression;
  }

  private static boolean hasOffset(final ExpressionTree expression, final String getter) {
    final ExpressionTree node = unwrap(expression);
    if(node instanceof final BinaryTree sum && sum.getKind() == Tree.Kind.PLUS) {
      return hasOffset(sum.getLeftOperand(), getter) || hasOffset(sum.getRightOperand(), getter);
    }
    if(node instanceof final MethodInvocationTree call && call.getArguments().isEmpty()) {
      final String name = call.getMethodSelect().toString();
      return name.equals(getter) || name.endsWith("." + getter);
    }
    return false;
  }

  private static void parse(final List<Path> sources, final BiConsumer<CompilationUnitTree, Trees> scan) throws IOException {
    final var compiler = ToolProvider.getSystemJavaCompiler();
    assertNotNull(compiler, "Source wiring guards require a JDK");
    final var diagnostics = new DiagnosticCollector<JavaFileObject>();
    try(final var files = compiler.getStandardFileManager(diagnostics, null, StandardCharsets.UTF_8)) {
      final var task = (JavacTask)compiler.getTask(null, files, diagnostics, List.of("-proc:none"), null, files.getJavaFileObjectsFromPaths(sources));
      final var trees = Trees.instance(task);
      for(final CompilationUnitTree unit : task.parse()) {
        scan.accept(unit, trees);
      }
      assertTrue(diagnostics.getDiagnostics().stream().noneMatch(d -> d.getKind() == Diagnostic.Kind.ERROR),
        () -> "Cannot check renderer wiring: " + diagnostics.getDiagnostics());
    }
  }
}
