package legend.game.inventory.screens;

/** Index rules for the scrolling inventory list of the "too many items" screen, so an empty list can never give a negative or out-of-range selection. */
final class OverflowListCursor {
  private OverflowListCursor() { }

  /** Number of rows drawn (and clickable) for a list of this many entries */
  static int visibleRows(final int count, final int pageSize) {
    return Math.max(0, Math.min(count, pageSize));
  }

  /** Whether scroll + index points at an entry of a list with this many entries */
  static boolean isSelectable(final int scroll, final int index, final int count) {
    return index >= 0 && scroll >= 0 && scroll + index < count;
  }

  /** Index on the visible page of the last entry, or 0 for an empty list */
  static int lastIndexOnPage(final int count, final int pageSize) {
    return Math.max(0, Math.min(count, pageSize) - 1);
  }

  /** Scroll that puts the last entry at the bottom of the page, or 0 for an empty list and for a list that fits one page */
  static int scrollForEnd(final int count, final int pageSize) {
    return Math.max(0, count - pageSize);
  }
}
