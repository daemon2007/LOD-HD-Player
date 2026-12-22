package legend.game.inventory.screens;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class OverflowListCursorTest {
  private static final int PAGE = 7;

  @Test
  void emptyListHasNothingSelectable() {
    assertFalse(OverflowListCursor.isSelectable(0, 0, 0));
    assertFalse(OverflowListCursor.isSelectable(0, -1, 0));
    assertFalse(OverflowListCursor.isSelectable(0, -1, 5));
  }

  @Test
  void selectionMustBeInsideTheList() {
    assertTrue(OverflowListCursor.isSelectable(0, 4, 5));
    assertFalse(OverflowListCursor.isSelectable(0, 5, 5));
    assertTrue(OverflowListCursor.isSelectable(3, 6, 10));
    assertFalse(OverflowListCursor.isSelectable(4, 6, 10));
  }

  @Test
  void endOfAnEmptyOrShortListNeverGoesNegative() {
    assertEquals(0, OverflowListCursor.lastIndexOnPage(0, PAGE));
    assertEquals(0, OverflowListCursor.scrollForEnd(0, PAGE));
    assertEquals(4, OverflowListCursor.lastIndexOnPage(5, PAGE));
    assertEquals(0, OverflowListCursor.scrollForEnd(5, PAGE));
  }

  @Test
  void endOfALongListShowsTheLastEntryAtTheBottom() {
    final int index = OverflowListCursor.lastIndexOnPage(10, PAGE);
    final int scroll = OverflowListCursor.scrollForEnd(10, PAGE);
    assertEquals(6, index);
    assertEquals(3, scroll);
    assertEquals(9, scroll + index);
  }
}
