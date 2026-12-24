package legend.game.combat.hd;

import legend.game.submap.fieldparty.FieldPartyRigSkin;
import org.junit.jupiter.api.Test;

import java.lang.reflect.Field;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;

/**
 * Smooth battles: a battle body that wraps another one has to answer for the pose blending of the body inside it. Native parts that are drawn next to it
 * (Emperor Doel's two swords) are blended or stepped according to that answer, and have to move the way the hands do.
 */
class WrappedBodiesBlendTest {
  private static final List<Class<?>> BODIES = List.of(DartBattleHdModel.class, DoelBattleHdModel.class, RigBattleHdModel.class, RigBowBattleHdModel.class, UrobolusBattleHdModel.class);

  private static Object allocate(final Class<?> type) throws Exception {
    final Field unsafeField = Class.forName("sun.misc.Unsafe").getDeclaredField("theUnsafe");
    unsafeField.setAccessible(true);
    final Object unsafe = unsafeField.get(null);
    return unsafe.getClass().getMethod("allocateInstance", Class.class).invoke(unsafe, type);
  }

  private static void set(final Object target, final String name, final Object value) throws Exception {
    final Field field = target.getClass().getDeclaredField(name);
    field.setAccessible(true);
    field.set(target, value);
  }

  /** A rig body that doesn't load anything: only the part of it that decides whether it blends */
  private static RigBattleHdModel rig(final boolean dualQuaternion) throws Exception {
    final FieldPartyRigSkin skin = (FieldPartyRigSkin)allocate(FieldPartyRigSkin.class);
    set(skin, "dualQuaternion", dualQuaternion ? allocate(Class.forName("legend.game.submap.fieldparty.RigDualQuaternionSkin")) : null);
    final RigBattleHdModel rig = (RigBattleHdModel)allocate(RigBattleHdModel.class);
    set(rig, "skin", skin);
    return rig;
  }

  private static DoelBattleHdModel doel(final RigBattleHdModel inside) throws Exception {
    final DoelBattleHdModel doel = (DoelBattleHdModel)allocate(DoelBattleHdModel.class);
    set(doel, "body", inside);
    return doel;
  }

  @Test
  void theRigBodyBlendsUnlessItNeedsDualQuaternions() throws Exception {
    assertTrue(rig(false).blendsPose());
    assertFalse(rig(true).blendsPose());
  }

  @Test
  void doelBlendsWhenTheBodyInsideItDoes() throws Exception {
    assertTrue(doel(rig(false)).blendsPose());
  }

  @Test
  void doelDoesNotBlendWhenTheBodyInsideItDoesNot() throws Exception {
    assertFalse(doel(rig(true)).blendsPose());
  }

  @Test
  void everyBodyThatHoldsAnotherBodySaysWhetherItBlends() throws Exception {
    int wrappers = 0;

    for(final Class<?> body : BODIES) {
      for(final Field field : body.getDeclaredFields()) {
        if(HdBattleBody.class.isAssignableFrom(field.getType()) && field.getType() != body) {
          wrappers++;
          assertNotNull(body.getDeclaredMethod("blendsPose"), body.getSimpleName() + " wraps a " + field.getType().getSimpleName());
        }
      }
    }

    // Doel is the one that exists today
    assertEquals(1, wrappers);
  }
}
