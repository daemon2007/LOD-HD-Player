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

  @Test
  void onlyDrawnRowsAreClickable() {
    assertEquals(0, OverflowListCursor.visibleRows(0, 5));
    assertEquals(3, OverflowListCursor.visibleRows(3, 5));
    assertEquals(5, OverflowListCursor.visibleRows(12, 5));
  }

  @Test
  void endOfTheLeftListWithMoreThanFiveEntriesStaysOnThePage() {
    final int index = OverflowListCursor.lastIndexOnPage(8, 5);
    final int scroll = OverflowListCursor.scrollForEnd(8, 5);
    assertEquals(4, index);
    assertEquals(3, scroll);
    assertEquals(7, scroll + index);
    assertTrue(index < OverflowListCursor.visibleRows(8, 5));
  }

  @Test
  void selectionWithScrollingPicksTheRightEntryForMixedDrops() {
    // Dropped entries 0..7 alternate item (even) and equipment (odd). Scrolled by 3 with the cursor on row 1 the selected entry is 4, an item.
    final boolean[] isEquipment = {false, true, false, true, false, true, false, true};
    final int dropScroll = 3;
    final int dropIndex = 1;
    final int selected = dropScroll + dropIndex;
    assertTrue(OverflowListCursor.isSelectable(dropScroll, dropIndex, isEquipment.length));
    assertEquals(4, selected);
    assertFalse(isEquipment[selected]);
    // Looking only at the row (the old behaviour) would have picked entry 1, an equipment entry, and the wrong list
    assertTrue(isEquipment[dropIndex]);
  }
}
