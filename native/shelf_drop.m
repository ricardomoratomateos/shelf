// The drop zone at the right edge, and what is read from a drag dropped on it.
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#include <math.h>

#import "shelf_shared.h"

// The zone shows while a drag is this close to the middle of the right edge of a screen.
static const CGFloat SHReachWidth = 320;
static const CGFloat SHReachHeight = 230;  // above and below the middle
static const CGFloat SHZoneHeight = 112;

// Pictures from a browser are often all called the same, and none may be written over one that waits.
static NSURL *SHWriteImage(NSData *data, NSString *stem, NSString *extension) {
    NSFileManager *files = NSFileManager.defaultManager;
    NSURL *folder = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:@"Shelf"];
    [files createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *file = [folder URLByAppendingPathComponent:[stem stringByAppendingPathExtension:extension]];
    for (NSUInteger i = 2; [files fileExistsAtPath:file.path]; i++) {
        NSString *name = [NSString stringWithFormat:@"%@ %lu", stem, (unsigned long)i];
        file = [folder URLByAppendingPathComponent:[name stringByAppendingPathExtension:extension]];
    }
    return [data writeToURL:file atomically:YES] ? file : nil;
}

// The pictures that a drag carries as data, as browsers do, written to files.
static NSArray<NSURL *> *SHImageFiles(NSPasteboard *board, NSURL *link) {
    NSString *stem = link.path.lastPathComponent.stringByDeletingPathExtension;
    if (stem.length < 1 || stem.length > 60 || [stem isEqualToString:@"/"]) stem = @"Image";
    NSMutableArray<NSURL *> *files = [NSMutableArray array];
    for (NSPasteboardItem *item in board.pasteboardItems) {
        UTType *found = nil;
        for (NSPasteboardType type in item.types) {
            UTType *candidate = [UTType typeWithIdentifier:type];
            if (![candidate conformsToType:UTTypeImage]) continue;
            // TIFF is what macOS makes out of any picture, so anything else is closer to the original.
            if (!found || [found conformsToType:UTTypeTIFF]) found = candidate;
        }
        if (!found) continue;
        NSData *data = [item dataForType:found.identifier];
        NSString *extension = found.preferredFilenameExtension;
        if ([found conformsToType:UTTypeTIFF] && data) {
            data = [[NSBitmapImageRep imageRepWithData:data] representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
            extension = @"png";
        }
        NSURL *file = data.length ? SHWriteImage(data, stem, extension ?: @"png") : nil;
        if (file) [files addObject:file];
    }
    return files;
}

// Some apps, as Mail and Photos, write the file only when it is dropped.
static BOOL SHReceivePromises(NSArray<NSFilePromiseReceiver *> *promises, NSScreen *screen) {
    static NSOperationQueue *queue = nil;
    if (!queue) queue = [[NSOperationQueue alloc] init];
    NSURL *folder = [[NSURL fileURLWithPath:NSTemporaryDirectory()]
        URLByAppendingPathComponent:[@"Shelf/" stringByAppendingString:NSUUID.UUID.UUIDString]];
    if (![NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil]) {
        return NO;
    }
    NSMutableArray<NSURL *> *received = [NSMutableArray array];
    __block __weak SHCardView *card = nil;
    for (NSFilePromiseReceiver *promise in promises) {
        [promise receivePromisedFilesAtDestination:folder
                                           options:@{}
                                    operationQueue:queue
                                            reader:^(NSURL *file, NSError *error) {
                                              dispatch_async(dispatch_get_main_queue(), ^{
                                                if (error) return;
                                                [received addObject:file];
                                                if (received.count == 1) {
                                                    card = SHKeepFiles(@[ file ], screen);
                                                } else if (card) {
                                                    SHAddFiles(card, @[ file ]);
                                                }
                                              });
                                            }];
    }
    return YES;
}

#pragma mark - The drop in hand

// Everything that one drag carries, read while it is being dropped.
@interface SHDropped : NSObject
@property(nonatomic, strong) NSPasteboard *board;
@property(nonatomic, strong) NSScreen *screen;
@property(nonatomic, strong) NSMutableArray<NSURL *> *files;
@property(nonatomic, strong) NSMutableArray<NSURL *> *links;
@property(nonatomic, strong) NSMutableArray<NSString *> *titles;  // of the links
@property(nonatomic, copy) NSString *text;
@property(nonatomic, strong) NSArray<NSFilePromiseReceiver *> *promises;
@end

@implementation SHDropped
@end

static SHDropped *SHInHand = nil;

static BOOL SHKeepDrop(NSPasteboard *board, NSScreen *screen) {
    SHDropped *drop = [[SHDropped alloc] init];
    drop.board = board;
    drop.screen = screen;
    drop.files = [NSMutableArray array];
    for (NSURL *file in [board readObjectsForClasses:@[ NSURL.class ]
                                             options:@{NSPasteboardURLReadingFileURLsOnlyKey : @YES}]) {
        [drop.files addObject:file.filePathURL ?: file];
    }
    drop.links = [NSMutableArray array];
    drop.titles = [NSMutableArray array];
    for (NSPasteboardItem *item in board.pasteboardItems) {
        NSString *address = [item stringForType:NSPasteboardTypeURL];
        NSURL *link = address ? [NSURL URLWithString:address] : nil;
        if (!link.scheme.length || link.fileURL) continue;
        [drop.links addObject:link];
        [drop.titles addObject:[item stringForType:@"public.url-name"] ?: @""];
    }
    drop.text = [[board stringForType:NSPasteboardTypeString]
        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    drop.promises = [board readObjectsForClasses:@[ NSFilePromiseReceiver.class ] options:@{}];

    BOOL pictures = NO;
    for (NSPasteboardType type in board.types) pictures |= [[UTType typeWithIdentifier:type] conformsToType:UTTypeImage];
    BOOL promisesPicture = NO;
    for (NSFilePromiseReceiver *promise in drop.promises) {
        for (NSString *type in promise.fileTypes) {
            promisesPicture |= [[UTType typeWithIdentifier:type] conformsToType:UTTypeImage];
        }
    }

    SHInHand = drop;
    const BOOL kept = shelf_receive_drop(drop.files.count > 0, pictures, drop.links.count > 0, drop.text.length > 0,
                                         drop.promises.count > 0, promisesPicture) == 1;
    SHInHand = nil;
    return kept;
}

int32_t shelf_keep(int32_t what) {
    @autoreleasepool {
        SHDropped *drop = SHInHand;
        if (!drop) return 0;
        switch (what) {
            case SHELF_KEEP_FILES:
                if (!drop.files.count) return 0;
                SHKeepFiles(drop.files, drop.screen);
                return 1;
            case SHELF_KEEP_PICTURES: {
                NSArray<NSURL *> *images = SHImageFiles(drop.board, drop.links.firstObject);
                if (!images.count) return 0;
                SHKeepFiles(images, drop.screen);
                return 1;
            }
            case SHELF_KEEP_PROMISED:
                return SHReceivePromises(drop.promises, drop.screen) ? 1 : 0;
            case SHELF_KEEP_LINKS:
                // The last first, so that they pile up in their own order.
                for (NSUInteger i = drop.links.count; i-- > 0;) SHKeepLink(drop.links[i], drop.titles[i], drop.screen);
                return drop.links.count ? 1 : 0;
            case SHELF_KEEP_TEXT:
                if (!drop.text.length) return 0;
                SHKeepText(drop.text, drop.screen);
                return 1;
            default:
                return 0;
        }
    }
}

static NSArray<NSPasteboardType> *SHDroppedTypes(void) {
    return [@[ NSPasteboardTypeFileURL, NSPasteboardTypeURL, NSPasteboardTypeString, UTTypeImage.identifier,
               NSPasteboardTypePNG, NSPasteboardTypeTIFF ]
        arrayByAddingObjectsFromArray:NSFilePromiseReceiver.readableDraggedTypes];
}

static BOOL SHCarriesSomething(NSPasteboard *board) {
    NSArray<NSPasteboardType> *wanted = SHDroppedTypes();
    for (NSPasteboardType type in board.types) {
        if ([wanted containsObject:type] || [[UTType typeWithIdentifier:type] conformsToType:UTTypeImage]) return YES;
    }
    return NO;
}

#pragma mark - The drop zone

static NSPanel *SHZone = nil;
static NSEvent *SHDragMonitor = nil;

static void SHHideZone(void) {
    [NSObject cancelPreviousPerformRequestsWithTarget:SHZone];
    [SHZone orderOut:nil];
}

@interface SHZoneView : NSView
@property(nonatomic) BOOL aimed;
@end

@implementation SHZoneView
- (BOOL)isFlipped {
    return YES;
}
- (void)setAimed:(BOOL)aimed {
    _aimed = aimed;
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
    (void)dirty;
    [[NSColor colorWithWhite:0.12 alpha:self.aimed ? 0.98 : 0.9] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:14 yRadius:14] fill];
    NSBezierPath *edge = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 6, 6) xRadius:9 yRadius:9];
    edge.lineWidth = 1.5;
    const CGFloat dashes[2] = {5, 4};
    if (!self.aimed) [edge setLineDash:dashes count:2 phase:0];
    [(self.aimed ? NSColor.controlAccentColor : [NSColor colorWithWhite:1 alpha:0.45]) setStroke];
    [edge stroke];
    NSImage *symbol = [NSImage imageWithSystemSymbolName:@"tray.and.arrow.down" accessibilityDescription:nil];
    NSImageSymbolConfiguration *look = [NSImageSymbolConfiguration configurationWithPointSize:24 weight:NSFontWeightRegular];
    look = [look configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:NSColor.whiteColor]];
    SHDrawFitted([symbol imageWithSymbolConfiguration:look], NSMakeRect(0, 28, self.bounds.size.width, 30), 0, 1);
    SHDrawLines(@"Drop to keep", NSMakeRect(0, 68, self.bounds.size.width, 18), 12, NSFontWeightMedium, 1,
                NSTextAlignmentCenter, NSLineBreakByClipping);
}
// Nothing of the shelf's own, so that a card dragged here does not come back twice.
- (NSDragOperation)operationFor:(id<NSDraggingInfo>)drag {
    if (drag.draggingSource) return NSDragOperationNone;
    const NSDragOperation offered = drag.draggingSourceOperationMask;
    // Never a move, which would let the source delete the original.
    if (offered & NSDragOperationCopy) return NSDragOperationCopy;
    if (offered & NSDragOperationGeneric) return NSDragOperationGeneric;
    return offered & NSDragOperationLink;
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)drag {
    const NSDragOperation operation = [self operationFor:drag];
    self.aimed = operation != NSDragOperationNone;
    return operation;
}
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)drag {
    return [self operationFor:drag];
}
- (void)draggingExited:(id<NSDraggingInfo>)drag {
    (void)drag;
    self.aimed = NO;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)drag {
    NSScreen *screen = self.window.screen ?: SHScreenUnderPointer();
    SHHideZone();
    return [self operationFor:drag] != NSDragOperationNone && SHKeepDrop(drag.draggingPasteboard, screen);
}
// Only if the end of a drag went unseen: the zone never stays in the way of a click.
- (void)mouseDown:(NSEvent *)event {
    (void)event;
    SHHideZone();
}
@end

static void SHShowZone(NSScreen *screen) {
    if (!SHZone) {
        SHZone = SHFloatingPanel(NSMakeRect(0, 0, SHCardWidth, SHZoneHeight));
        SHZone.hasShadow = YES;
        SHZoneView *view = [[SHZoneView alloc] initWithFrame:NSMakeRect(0, 0, SHCardWidth, SHZoneHeight)];
        [view registerForDraggedTypes:SHDroppedTypes()];
        SHZone.contentView = view;
    }
    const NSRect visible = screen.visibleFrame;
    const NSPoint origin = NSMakePoint(NSMaxX(visible) - SHCardMargin - SHCardWidth, floor(NSMidY(visible) - SHZoneHeight / 2));
    [NSObject cancelPreviousPerformRequestsWithTarget:SHZone];
    if (SHZone.visible && NSEqualPoints(SHZone.frame.origin, origin)) return;
    ((SHZoneView *)SHZone.contentView).aimed = NO;
    [SHZone setFrameOrigin:origin];
    const BOOL fades = !SHReducesMotion();
    SHZone.alphaValue = fades ? 0 : 1;
    [SHZone orderFrontRegardless];
    if (fades) SHZone.animator.alphaValue = 1;
}

// Sees the drags of other apps, which needs no permission for the mouse. Nothing runs while it is still.
void SHWatchDrags(void) {
    if (SHDragMonitor) return;
    NSPasteboard *board = [NSPasteboard pasteboardWithName:NSPasteboardNameDrag];
    // A press that drags something writes the drag pasteboard anew. Moving a window does not.
    __block NSInteger before = board.changeCount;
    __block NSInteger checked = before;
    __block BOOL carries = NO;
    SHDragMonitor = [NSEvent
        addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp
                                      handler:^(NSEvent *event) {
                                        if (event.type == NSEventTypeLeftMouseDown) {
                                            before = board.changeCount;
                                            SHHideZone();
                                            return;
                                        }
                                        if (event.type == NSEventTypeLeftMouseUp) {
                                            // Not at once: the drop reaches the zone after this.
                                            [SHZone performSelector:@selector(orderOut:) withObject:nil afterDelay:0.3];
                                            return;
                                        }
                                        const NSInteger now = board.changeCount;
                                        if (now == before) return;
                                        if (now != checked) {
                                            checked = now;
                                            carries = SHCarriesSomething(board);
                                        }
                                        const NSPoint mouse = NSEvent.mouseLocation;
                                        NSScreen *screen = SHScreenUnderPointer();
                                        if (carries && mouse.x >= NSMaxX(screen.frame) - SHReachWidth &&
                                            fabs(mouse.y - NSMidY(screen.visibleFrame)) <= SHReachHeight) {
                                            SHShowZone(screen);
                                        } else {
                                            SHHideZone();
                                        }
                                      }];
}
