package legend.game.inventory.screens;

import legend.game.SItem;
import legend.game.inventory.Inventory;
import legend.game.inventory.Item;
import legend.game.inventory.ItemStack;
import legend.game.types.MenuEntryStruct04;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

class OverflowListCursorTest {
  @org.junit.jupiter.api.BeforeAll
  static void registerEmptyStackItem() throws ReflectiveOperationException {
    // ItemStack.EMPTY needs the core sentinel before the mod loader has started.
    final var field = org.legendofdragoon.modloader.registries.Registry.class.getDeclaredField("entries");
    field.setAccessible(true);
    final var entries = (java.util.Map<?, ?>)field.get(legend.core.GameEngine.REGISTRIES.items);
    final var nothing = legend.game.modding.coremod.CoreMod.NOTHING;
    if(!entries.containsKey(nothing.getId())) {
      ((java.util.Map)entries).put(nothing.getId(), new legend.game.modding.coremod.NothingItem());
      try {
        assertTrue(ItemStack.EMPTY.isEmpty());
      } finally {
        entries.remove(nothing.getId());
        nothing.clear();
      }
    }
  }

  private static Item item(final int limit) {
    return new Item(null, 0) {
      public int getMaxStackSize(final ItemStack stack) { return limit; }
      public boolean canBeUsed(final ItemStack stack, final UsageLocation location) { return false; }
      public boolean canTarget(final ItemStack stack, final TargetType type) { return false; }
    };
  }

  @Test
  void fullSwapThenSortTwice() {
    checkSwap(4, 2, 2);
  }

  @Test
  void partialMergeLeavesOne() {
    checkSwap(4, 3, 2);
  }

  @Test
  void singletonsNeverMerge() {
    checkSwap(1, 1, 1);
  }

  @Test
  void discardThenSortLeavesOneStack() {
    final Inventory bag = new Inventory();
    bag.disableEvents();
    final Item a = item(4);
    final var rows = new ArrayList<MenuEntryStruct04<ItemStack>>();
    rows.add(new MenuEntryStruct04<>(new ItemStack(a)));
    rows.add(new MenuEntryStruct04<>(new ItemStack(item(1))));
    rows.add(new MenuEntryStruct04<>(new ItemStack(a)));
    rows.remove(1);
    SItem.setInventoryFromDisplay(rows, bag, rows.size());
    rows.removeIf(MenuEntryStruct04::isEmpty);
    rows.sort(Comparator.comparing(row -> !row.isEmpty()));
    SItem.setInventoryFromDisplay(rows, bag, rows.size());
    assertEquals(1, bag.getSize());
    assertEquals(2, total(bag, a));
    SItem.setInventoryFromDisplay(List.of(new MenuEntryStruct04<>(ItemStack.EMPTY)), bag, 1);
    assertTrue(bag.isEmpty());
  }

  private static void checkSwap(final int max, final int first, final int second) {
    final Inventory bag = new Inventory();
    bag.disableEvents();
    bag.setMaxSize(3);
    final Item a = item(max), b = item(max), c = item(max);
    bag.give(new ItemStack(a, first));
    bag.give(b);
    bag.give(c);
    final List<MenuEntryStruct04<ItemStack>> rows = new ArrayList<>();
    bag.forEach(stack -> rows.add(new MenuEntryStruct04<>(stack)));
    final var dropped = rows.set(1, new MenuEntryStruct04<>(new ItemStack(a, second)));
    SItem.setInventoryFromDisplay(rows, bag, rows.size());
    for(int i = 0; i < 2; i++) {
      // Bag icon precedes normal items. Avoid booting the registry and renderer.
      rows.sort(Comparator.comparing(row -> !row.isEmpty()));
      SItem.setInventoryFromDisplay(rows, bag, bag.getSize());
      assertEquals(first + second, total(bag, a));
      assertEquals(1, total(bag, c));
      assertEquals(0, total(bag, b));
      assertTrue(dropped.item_00.getItem() == b && dropped.getSize() == 1);
    }
    if(first + second <= max) {
      rows.removeIf(MenuEntryStruct04::isEmpty);
      final var drops = new ArrayList<>(List.of(dropped));
      OverflowListCursor.claim(rows, drops, 0);
      SItem.setInventoryFromDisplay(rows, bag, rows.size());
      assertTrue(drops.isEmpty());
      assertEquals(3, bag.getSize());
      assertEquals(1, total(bag, b));
      assertEquals(1, total(bag, c));
      assertEquals(first + second, total(bag, a));
    }
  }

  private static int total(final Inventory bag, final Item item) {
    int sum = 0;
    for(final ItemStack stack : bag) {
      assertFalse(stack.isEmpty());
      if(stack.getItem() == item) sum += stack.getSize();
    }
    return sum;
  }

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
