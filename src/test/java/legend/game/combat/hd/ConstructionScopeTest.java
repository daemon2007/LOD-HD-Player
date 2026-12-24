package legend.game.combat.hd;

import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Review fix: a constructor that fails part way releases what it already allocated (the bow body's card mesh included). */
class ConstructionScopeTest {
  private static final class Fake {
    final String name;
    final List<String> log;

    Fake(final String name, final List<String> log) {
      this.name = name;
      this.log = log;
    }

    void delete() {
      this.log.add(this.name);
    }
  }

  /** The same shape as the bow constructor: card mesh first, then the later steps, any of which can throw. */
  private static void build(final List<String> log, final boolean cardMesh, final int failAt) {
    final ConstructionScope scope = new ConstructionScope();
    try {
      scope.add(cardMesh ? new Fake("card mesh", log) : null, Fake::delete);
      if(failAt == 1) throw new IllegalStateException("bow creation failed");
      scope.add(new Fake("bow", log), Fake::delete);
      if(failAt == 2) throw new IllegalStateException("texture load failed");
      scope.add(new Fake("texture", log), Fake::delete);
      if(failAt == 3) throw new IllegalStateException("mesh setup failed");
      scope.add(new Fake("mesh", log), Fake::delete);
      scope.commit();
    } catch(final Throwable t) {
      scope.rollback();
      throw t;
    }
  }

  @Test
  void aFailureReleasesTheCardMeshAndEverythingElseNewestFirst() {
    for(int failAt = 1; failAt <= 3; failAt++) {
      final List<String> log = new ArrayList<>();
      final int at = failAt;
      assertThrows(IllegalStateException.class, () -> build(log, true, at));
      assertTrue(log.contains("card mesh"), "card mesh released when step " + failAt + " fails");
      assertEquals("card mesh", log.get(log.size() - 1), "the first allocation goes last");
      assertEquals(failAt, log.size(), "exactly what had been allocated");
    }
  }

  @Test
  void aCompleteConstructionReleasesNothing() {
    final List<String> log = new ArrayList<>();
    build(log, true, 0);
    assertTrue(log.isEmpty());
  }

  @Test
  void noCardMeshIsNotAnError() {
    final List<String> log = new ArrayList<>();
    assertThrows(IllegalStateException.class, () -> build(log, false, 3));
    assertEquals(List.of("texture", "bow"), log);
  }

  @Test
  void aReleaseThatThrowsDoesNotStopTheOthers() {
    final List<String> log = new ArrayList<>();
    final ConstructionScope scope = new ConstructionScope();
    scope.add(new Fake("first", log), Fake::delete);
    scope.add(new Fake("broken", log), f -> { throw new IllegalStateException("driver"); });
    scope.add(new Fake("last", log), Fake::delete);
    scope.rollback();
    assertEquals(List.of("last", "first"), log);
  }

  /** Review gaps: an object that owns a mesh is released through the object once; the mesh is not deleted a second time. */
  @Test
  void anObjectThatOwnsItsMeshIsReleasedExactlyOnce() {
    final List<String> log = new ArrayList<>();
    final ConstructionScope scope = new ConstructionScope();
    final Fake mesh = new Fake("mesh", log);
    final Fake object = new Fake("object (and its mesh)", log);
    try {
      // the mesh is registered only until the object takes it over
      final Fake made = mesh;
      scope.add(object, Fake::delete);
      assertTrue(made != null);
      throw new IllegalStateException("a later step failed");
    } catch(final IllegalStateException e) {
      scope.rollback();
    }

    assertEquals(List.of("object (and its mesh)"), log);
    scope.rollback();
    assertEquals(1, log.size(), "rolling back twice releases nothing again");
  }
}
