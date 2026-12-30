// The contract between Blood and the Objective-C shim.
#ifndef SHELF_MAC_H
#define SHELF_MAC_H

#include <stdint.h>

// Menu bar app (accessory policy) with "Clear the shelf", "Open at login" (only inside an app
// bundle) and "Quit Shelf", and the drop zone at the right edge of the screen. Returns on quit.
// No permission is needed: it only sees the mouse and the pasteboard of the drag under way.
void shelf_run(void);

// What a drop is kept as.
enum { SHELF_KEEP_FILES, SHELF_KEEP_PICTURES, SHELF_KEEP_PROMISED, SHELF_KEEP_LINKS, SHELF_KEEP_TEXT };
// Puts the drop in hand on the shelf in one of its forms. Only valid inside shelf_receive_drop. 1 = ok.
int32_t shelf_keep(int32_t what);

// Implemented in Blood. The shim says what a drop carries, 1 or 0 each, and Blood answers by
// calling shelf_keep. Returns 1 when something was kept. Cards are gone on quit, and originals are
// never moved, changed or deleted.
int32_t shelf_receive_drop(int32_t files, int32_t pictures, int32_t links, int32_t text, int32_t promises,
                           int32_t promises_picture);

#endif
