// What the shim's own files share. Blood never sees this: its contract is shelf_mac.h.
#ifndef SHELF_SHARED_H
#define SHELF_SHARED_H

#import <AppKit/AppKit.h>

#include "shelf_mac.h"

NSScreen *SHScreenUnderPointer(void);
NSPanel *SHFloatingPanel(NSRect frame);

// Cards. Each goes on top of the pile, on `screen`.
@class SHCardView;
SHCardView *SHKeepFiles(NSArray<NSURL *> *files, NSScreen *screen);
void SHAddFiles(SHCardView *card, NSArray<NSURL *> *files);
void SHKeepLink(NSURL *link, NSString *title, NSScreen *screen);
void SHKeepText(NSString *text, NSScreen *screen);
BOOL SHHasCards(void);
void SHClearCards(void);

// Drawing that the drop zone shares with the cards.
void SHDrawFitted(NSImage *image, NSRect area, CGFloat degrees, CGFloat alpha);
void SHDrawLines(NSString *text, NSRect area, CGFloat size, NSFontWeight weight, CGFloat white,
                 NSTextAlignment alignment, NSLineBreakMode breaking);
BOOL SHReducesMotion(void);

extern const CGFloat SHCardWidth;
extern const CGFloat SHCardMargin;

// Sees the drags of other apps and shows the drop zone.
void SHWatchDrags(void);

#endif
