// The shelf: cards that wait at the right edge of the screen to be dragged into another app.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <QuickLookThumbnailing/QuickLookThumbnailing.h>

#include <math.h>

#import "shelf_shared.h"

const CGFloat SHCardWidth = 176;
const CGFloat SHCardMargin = 20;
static const CGFloat SHCardGap = 12;
static const CGFloat SHCrossSide = 22;
static const CGFloat SHPagerHeight = 24;
static const CGFloat SHFilesHeight = 124;
static const CGFloat SHLinkHeight = 78;
static const CGFloat SHTextHeight = 100;  // at most: a short text gets a smaller card
static const CGFloat SHShortTextHeight = 42;
static const CGFloat SHPreviewHeight = 82;  // of a file, above its name

// The picture is under the pointer. The other items of a stack travel with it, unseen.
static void SHDrag(NSView<NSDraggingSource> *source, NSArray<id<NSPasteboardWriting>> *writers, NSImage *picture,
                   CGFloat side, NSEvent *event) {
    const CGFloat fit = MIN(1, side / MAX(1, MAX(picture.size.width, picture.size.height)));
    const NSSize size = NSMakeSize(MAX(1, picture.size.width * fit), MAX(1, picture.size.height * fit));
    const NSPoint here = [source convertPoint:event.locationInWindow fromView:nil];
    const NSRect frame = {{here.x - size.width / 2, here.y - size.height / 2}, size};
    NSMutableArray<NSDraggingItem *> *items = [NSMutableArray array];
    for (id<NSPasteboardWriting> writer in writers) {
        NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:writer];
        [item setDraggingFrame:frame contents:items.count == 0 ? picture : nil];
        [items addObject:item];
    }
    [source beginDraggingSessionWithItems:items event:event source:source];
}

#pragma mark - Cards

typedef NS_ENUM(NSInteger, SHCardKind) { SHCardFiles, SHCardLink, SHCardText };

@interface SHCardView : NSView <NSDraggingSource>
@property(nonatomic) SHCardKind kind;
@property(nonatomic, strong) NSArray<NSURL *> *files;  // never moved or changed
@property(nonatomic, strong) NSURL *link;
@property(nonatomic, copy) NSString *text;  // the text itself, or the title of the link
@property(nonatomic, strong) NSMutableDictionary<NSURL *, NSImage *> *previews;
@property(nonatomic, strong) NSImage *picture;
@property(nonatomic) NSPoint pressed;
@property(nonatomic) BOOL dragged;
@end

static NSMutableArray<NSPanel *> *SHCards = nil;  // the newest first, at the top
static NSUInteger SHFirstShown = 0;              // the card at the top, when they do not all fit
static CGDirectDisplayID SHPileDisplay = 0;
static NSPanel *SHPager = nil;

static CGDirectDisplayID SHDisplayOf(NSScreen *screen) {
    return [screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
}

BOOL SHReducesMotion(void) {
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

static NSRect SHPileArea(void) {
    for (NSScreen *screen in NSScreen.screens) {
        if (SHDisplayOf(screen) == SHPileDisplay) return screen.visibleFrame;
    }
    return NSScreen.screens.firstObject.visibleFrame;
}

// How many cards fit in `room`, going down from `first`.
static NSUInteger SHFitting(NSUInteger first, CGFloat room) {
    NSUInteger count = 0;
    for (NSUInteger i = first; i < SHCards.count; i++, count++) {
        room -= SHCards[i].frame.size.height + (i == first ? 0 : SHCardGap);
        if (room < 0) break;
    }
    return count;
}

static void SHShowPager(NSRect visible, CGFloat top, NSUInteger shown);

// Cards that do not fit are hidden, never dropped: the pile scrolls.
static void SHLayOutCards(BOOL animated) {
    const NSRect visible = SHPileArea();
    CGFloat room = visible.size.height - 2 * SHCardMargin;
    const BOOL scrolls = SHFitting(0, room) < SHCards.count;
    NSUInteger last = 0;  // the oldest card that can be at the top
    if (scrolls) {
        room -= SHPagerHeight + SHCardGap;
        while (last + 1 < SHCards.count && last + SHFitting(last, room) < SHCards.count) last++;
    }
    SHFirstShown = MIN(SHFirstShown, last);
    const NSUInteger shown = scrolls ? MAX(1, SHFitting(SHFirstShown, room)) : SHCards.count;

    // Centred on the right edge, clear of the corners where other apps put their things.
    CGFloat height = scrolls ? SHPagerHeight + SHCardGap : -SHCardGap;
    for (NSUInteger i = SHFirstShown; i < MIN(SHFirstShown + shown, SHCards.count); i++) {
        height += SHCards[i].frame.size.height + SHCardGap;
    }
    CGFloat top = floor(NSMidY(visible) + height / 2);
    for (NSUInteger i = 0; i < SHCards.count; i++) {
        NSPanel *card = SHCards[i];
        if (i < SHFirstShown || i >= SHFirstShown + shown) {
            [card orderOut:nil];
            continue;
        }
        const NSRect frame = {{NSMaxX(visible) - SHCardMargin - card.frame.size.width, top - card.frame.size.height},
                              card.frame.size};
        if (animated && card.visible && !SHReducesMotion()) {
            [card.animator setFrame:frame display:YES];
        } else {
            [card setFrame:frame display:YES];
        }
        [card orderFrontRegardless];
        top -= frame.size.height + SHCardGap;
    }
    if (scrolls) {
        SHShowPager(visible, top, shown);
    } else {
        [SHPager orderOut:nil];
    }
}

static void SHScrollCards(NSInteger by) {
    const NSInteger first = MAX(0, (NSInteger)SHFirstShown + by);
    SHFirstShown = (NSUInteger)first;
    SHLayOutCards(NO);
}

// One card for each notch of a wheel, or for a short swipe.
static void SHScrollWheel(NSEvent *event) {
    static CGFloat travelled = 0;
    if (!event.hasPreciseScrollingDeltas) {
        if (event.scrollingDeltaY != 0) SHScrollCards(event.scrollingDeltaY < 0 ? 1 : -1);
        return;
    }
    travelled += event.scrollingDeltaY;
    if (fabs(travelled) < 40) return;
    SHScrollCards(travelled < 0 ? 1 : -1);
    travelled = 0;
}

@interface SHPagerButton : NSButton
@property(nonatomic) NSUInteger page;
@end

@implementation SHPagerButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}
- (void)scrollWheel:(NSEvent *)event {
    SHScrollWheel(event);
}
// The next page, and after the oldest one, the newest again.
- (void)turnPage:(id)sender {
    (void)sender;
    SHFirstShown = SHFirstShown + self.page >= SHCards.count ? 0 : SHFirstShown + self.page;
    SHLayOutCards(NO);
}
@end

static void SHShowPager(NSRect visible, CGFloat top, NSUInteger shown) {
    if (!SHPager) {
        SHPager = SHFloatingPanel(NSMakeRect(0, 0, SHCardWidth, SHPagerHeight));
        SHPager.level = NSFloatingWindowLevel;
        SHPager.hasShadow = YES;
        SHPagerButton *button = [[SHPagerButton alloc] initWithFrame:NSMakeRect(0, 0, SHCardWidth, SHPagerHeight)];
        button.bordered = NO;
        button.target = button;
        button.action = @selector(turnPage:);
        button.toolTip = @"Show the other cards. You can scroll too.";
        button.wantsLayer = YES;
        button.layer.backgroundColor = [NSColor colorWithWhite:0.12 alpha:1].CGColor;
        button.layer.cornerRadius = SHPagerHeight / 2;
        button.layer.borderWidth = 1;
        button.layer.borderColor = [NSColor colorWithWhite:1 alpha:0.35].CGColor;
        SHPager.contentView = button;
    }
    SHPagerButton *button = (SHPagerButton *)SHPager.contentView;
    button.page = shown;
    button.attributedTitle = [[NSAttributedString alloc]
        initWithString:[NSString stringWithFormat:@"%lu–%lu of %lu  %@", (unsigned long)SHFirstShown + 1,
                                                  (unsigned long)(SHFirstShown + shown), (unsigned long)SHCards.count,
                                                  SHFirstShown + shown < SHCards.count ? @"↓" : @"↑"]
            attributes:@{
                NSFontAttributeName : [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightMedium],
                NSForegroundColorAttributeName : NSColor.whiteColor,
            }];
    [SHPager setFrameOrigin:NSMakePoint(NSMaxX(visible) - SHCardMargin - SHCardWidth, top - SHPagerHeight)];
    [SHPager orderFrontRegardless];
}

static void SHRemoveCard(NSPanel *card) {
    [card orderOut:nil];
    [SHCards removeObject:card];
    SHLayOutCards(YES);
}

void SHClearCards(void) {
    for (NSPanel *card in SHCards) [card orderOut:nil];
    [SHCards removeAllObjects];
    [SHPager orderOut:nil];
    SHFirstShown = 0;
}

#pragma mark - Pictures of what was dropped

void SHDrawLines(NSString *text, NSRect area, CGFloat size, NSFontWeight weight, CGFloat white,
                        NSTextAlignment alignment, NSLineBreakMode breaking) {
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    style.alignment = alignment;
    style.lineBreakMode = breaking;
    [text drawWithRect:area
               options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
            attributes:@{
                NSFontAttributeName : [NSFont systemFontOfSize:size weight:weight],
                NSForegroundColorAttributeName : [NSColor colorWithWhite:white alpha:1],
                NSParagraphStyleAttributeName : style,
            }
               context:nil];
}

// Fitted in `area`, tilted by `degrees` around its centre.
void SHDrawFitted(NSImage *image, NSRect area, CGFloat degrees, CGFloat alpha) {
    const CGFloat fit = MIN(area.size.width / MAX(1, image.size.width), area.size.height / MAX(1, image.size.height));
    const NSSize size = NSMakeSize(image.size.width * fit, image.size.height * fit);
    [NSGraphicsContext saveGraphicsState];
    NSAffineTransform *turn = [NSAffineTransform transform];
    [turn translateXBy:NSMidX(area) yBy:NSMidY(area)];
    [turn rotateByDegrees:degrees];
    [turn concat];
    [image drawInRect:NSMakeRect(-size.width / 2, -size.height / 2, size.width, size.height)
             fromRect:NSZeroRect
            operation:NSCompositingOperationSourceOver
             fraction:alpha
       respectFlipped:YES
                hints:nil];
    [NSGraphicsContext restoreGraphicsState];
}

static NSString *SHSymbolText(SHCardView *view) {
    if (view.kind == SHCardLink) {
        if (view.text.length) return view.text;
        // Without a title, the address says more than the host, which is shown anyway.
        NSString *address = view.link.absoluteString;
        const NSRange scheme = [address rangeOfString:@"://"];
        return scheme.location == NSNotFound ? address : [address substringFromIndex:NSMaxRange(scheme)];
    }
    return view.files.count == 1 ? view.files[0].lastPathComponent
                                 : [NSString stringWithFormat:@"%lu files", (unsigned long)view.files.count];
}

static void SHPaint(SHCardView *view) {
    const NSSize size = view.bounds.size;
    const SHCardKind kind = view.kind;
    NSArray<NSImage *> *previews = nil;
    if (kind == SHCardFiles) {
        NSMutableArray<NSImage *> *images = [NSMutableArray array];
        for (NSURL *file in [view.files subarrayWithRange:NSMakeRange(0, MIN(3, view.files.count))]) {
            [images addObject:view.previews[file] ?: [NSWorkspace.sharedWorkspace iconForFile:file.path]];
        }
        previews = images;
    }
    NSString *title = kind == SHCardText ? view.text : SHSymbolText(view);
    NSString *host = view.link.host ?: view.link.scheme;
    const NSUInteger count = view.files.count;
    NSImage *picture = [NSImage imageWithSize:size flipped:YES drawingHandler:^BOOL(NSRect bounds) {
        [[NSColor colorWithWhite:0.12 alpha:1] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:bounds xRadius:10 yRadius:10] fill];
        if (kind == SHCardText) {
            SHDrawLines(title, NSMakeRect(12, 10, size.width - 46, size.height - 18), 11, NSFontWeightRegular, 0.9,
                        NSTextAlignmentNatural, NSLineBreakByWordWrapping);
        } else if (kind == SHCardLink) {
            NSImage *globe = [NSImage imageWithSystemSymbolName:@"link" accessibilityDescription:nil];
            globe = [globe imageWithSymbolConfiguration:[[NSImageSymbolConfiguration configurationWithPointSize:11 weight:NSFontWeightSemibold]
                                                            configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithHierarchicalColor:[NSColor colorWithWhite:0.65 alpha:1]]]];
            SHDrawFitted(globe, NSMakeRect(12, size.height - 24, 13, 13), 0, 1);
            SHDrawLines(title, NSMakeRect(12, 11, size.width - 46, 34), 12, NSFontWeightSemibold, 1,
                        NSTextAlignmentNatural, NSLineBreakByWordWrapping);
            SHDrawLines(host, NSMakeRect(30, size.height - 25, size.width - 40, 15), 11, NSFontWeightRegular, 0.65,
                        NSTextAlignmentNatural, NSLineBreakByTruncatingTail);
        } else {
            const NSRect area = NSMakeRect(30, 10, size.width - 60, SHPreviewHeight);
            if (previews.count > 2) SHDrawFitted(previews[2], NSInsetRect(area, 6, 6), 11, 0.55);
            if (previews.count > 1) SHDrawFitted(previews[1], NSInsetRect(area, 6, 6), -9, 0.75);
            SHDrawFitted(previews[0], count > 1 ? NSInsetRect(area, 4, 4) : area, 0, 1);
            SHDrawLines(title, NSMakeRect(10, size.height - 25, size.width - 20, 16), 11, NSFontWeightMedium, 0.95,
                        NSTextAlignmentCenter, NSLineBreakByTruncatingMiddle);
            if (count > 1) {
                NSString *number = [NSString stringWithFormat:@"%lu", (unsigned long)count];
                const CGFloat width = MAX(22, 14 + 7 * (CGFloat)number.length);
                [NSColor.controlAccentColor setFill];
                [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(6, 6, width, 22) xRadius:11 yRadius:11] fill];
                SHDrawLines(number, NSMakeRect(6, 10, width, 15), 11, NSFontWeightBold, 1, NSTextAlignmentCenter,
                            NSLineBreakByClipping);
            }
        }
        return YES;
    }];
    view.picture = picture;
    const CGFloat scale = view.window.backingScaleFactor ?: 2;
    view.layer.contentsScale = scale;
    view.layer.contents = [picture layerContentsForContentsScale:scale];
    view.accessibilityLabel = title;
}

// The icon shows at once, and Quick Look replaces it when it has a better picture.
static void SHLoadPreviews(SHCardView *view) {
    for (NSURL *file in [view.files subarrayWithRange:NSMakeRange(0, MIN(3, view.files.count))]) {
        if (view.previews[file]) continue;
        QLThumbnailGenerationRequest *request =
            [[QLThumbnailGenerationRequest alloc] initWithFileAtURL:file
                                                               size:CGSizeMake(SHCardWidth - 60, SHPreviewHeight)
                                                              scale:2
                                                representationTypes:QLThumbnailGenerationRequestRepresentationTypeThumbnail];
        __weak SHCardView *weak = view;
        [QLThumbnailGenerator.sharedGenerator
            generateBestRepresentationForRequest:request
                               completionHandler:^(QLThumbnailRepresentation *thumbnail, NSError *error) {
                                 (void)error;
                                 NSImage *image = thumbnail.NSImage;
                                 if (!image) return;
                                 dispatch_async(dispatch_get_main_queue(), ^{
                                   SHCardView *card = weak;
                                   if (!card) return;
                                   card.previews[file] = image;
                                   SHPaint(card);
                                 });
                               }];
    }
}

#pragma mark - A card

@implementation SHCardView
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    (void)event;
    return YES;
}
- (BOOL)mouseDownCanMoveWindow {
    return NO;
}
- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:NSCursor.openHandCursor];
}
- (void)scrollWheel:(NSEvent *)event {
    SHScrollWheel(event);
}
- (void)removeCard:(id)sender {
    (void)sender;
    SHRemoveCard((NSPanel *)self.window);
}
// The user can move or delete a file while its card waits here.
- (BOOL)hasContent {
    if (self.kind == SHCardLink || self.kind == SHCardText) return YES;
    NSMutableArray<NSURL *> *there = [NSMutableArray array];
    for (NSURL *file in self.files) {
        [file removeAllCachedResourceValues];
        if ([file checkResourceIsReachableAndReturnError:nil]) [there addObject:file];
    }
    if (there.count == self.files.count) return YES;
    NSBeep();
    if (there.count == 0) {
        [self removeCard:nil];
        return NO;
    }
    self.files = there;
    SHPaint(self);
    SHLoadPreviews(self);
    return YES;
}
- (void)mouseDown:(NSEvent *)event {
    self.pressed = event.locationInWindow;
    self.dragged = NO;
}
- (void)mouseUp:(NSEvent *)event {
    if (event.clickCount != 2 || self.dragged || self.kind == SHCardText || ![self hasContent]) return;
    if (self.kind == SHCardLink) {
        [NSWorkspace.sharedWorkspace openURL:self.link];
    } else if (self.files.count == 1) {
        [NSWorkspace.sharedWorkspace openURL:self.files[0]];
    } else {
        [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:self.files];
    }
}
- (NSArray<id<NSPasteboardWriting>> *)writers {
    if (self.kind == SHCardText) return @[ self.text ];
    if (self.kind != SHCardLink) return self.files;
    NSPasteboardItem *item = [[NSPasteboardItem alloc] init];
    [item setString:self.link.absoluteString forType:NSPasteboardTypeURL];
    [item setString:self.link.absoluteString forType:NSPasteboardTypeString];
    [item setString:SHSymbolText(self) forType:@"public.url-name"];
    return @[ item ];
}
- (void)mouseDragged:(NSEvent *)event {
    const NSPoint at = event.locationInWindow;
    if (self.dragged || hypot(at.x - self.pressed.x, at.y - self.pressed.y) < 4) return;
    self.dragged = YES;
    if ([self hasContent]) SHDrag(self, self.writers, self.picture, SHCardWidth, event);
}
// Never a move: a card leaves the original where it is.
- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    (void)session;
    (void)context;
    if (self.kind == SHCardLink || self.kind == SHCardText) {
        return NSDragOperationCopy | NSDragOperationLink | NSDragOperationGeneric;
    }
    return NSDragOperationCopy;
}
@end

static NSButton *SHCross(SHCardView *view) {
    NSImage *symbol = [NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"Remove from the shelf"];
    symbol = [symbol imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:10 weight:NSFontWeightBold]];
    NSButton *cross = [NSButton buttonWithImage:symbol target:view action:@selector(removeCard:)];
    cross.bordered = NO;
    cross.contentTintColor = NSColor.whiteColor;
    cross.toolTip = @"Remove from the shelf";
    cross.frame = NSMakeRect(view.bounds.size.width - SHCrossSide - 6, view.bounds.size.height - SHCrossSide - 6, SHCrossSide, SHCrossSide);
    cross.wantsLayer = YES;
    cross.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.65].CGColor;
    cross.layer.cornerRadius = SHCrossSide / 2;
    return cross;
}

static SHCardView *SHMakeCard(SHCardKind kind, CGFloat height) {
    SHCardView *view = [[SHCardView alloc] initWithFrame:NSMakeRect(0, 0, SHCardWidth, height)];
    view.kind = kind;
    view.previews = [NSMutableDictionary dictionary];
    view.toolTip = kind == SHCardText ? @"Drag it anywhere." : @"Drag it anywhere. Double-click to open.";
    view.layer = [CALayer layer];
    view.wantsLayer = YES;
    view.layer.contentsGravity = kCAGravityResizeAspectFill;
    view.layer.cornerRadius = 10;
    view.layer.masksToBounds = YES;
    view.layer.borderWidth = 1;
    view.layer.borderColor = [NSColor colorWithWhite:1 alpha:0.35].CGColor;
    [view addSubview:SHCross(view)];
    return view;
}

// Puts the card at the top of the pile, on `screen`.
static void SHShowCard(SHCardView *view, NSScreen *screen) {
    const NSSize size = view.frame.size;
    SHPileDisplay = SHDisplayOf(screen);
    const NSRect visible = screen.visibleFrame;
    const NSRect place = {{NSMaxX(visible) - SHCardMargin - size.width, floor(NSMidY(visible) - size.height / 2)}, size};
    NSPanel *card = SHFloatingPanel(place);
    card.level = NSFloatingWindowLevel;
    card.hasShadow = YES;
    card.contentView = view;
    if (!SHCards) {
        SHCards = [NSMutableArray array];
        [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidChangeScreenParametersNotification
                                                        object:nil
                                                         queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(NSNotification *note) {
                                                      (void)note;
                                                      SHLayOutCards(NO);
                                                    }];
    }
    [SHCards insertObject:card atIndex:0];
    SHFirstShown = 0;
    const BOOL moves = !SHReducesMotion();
    if (moves) {
        card.alphaValue = 0;
    }
    SHLayOutCards(YES);
    if (moves) {
        // Slides in from the edge to the place that the layout gave it.
        const NSRect settled = card.frame;
        [card setFrameOrigin:NSMakePoint(settled.origin.x + 30, settled.origin.y)];
        card.animator.alphaValue = 1;
        [card.animator setFrame:settled display:YES];
    }
}

SHCardView *SHKeepFiles(NSArray<NSURL *> *files, NSScreen *screen) {
    SHCardView *view = SHMakeCard(SHCardFiles, SHFilesHeight);
    view.files = files;
    SHPaint(view);
    SHShowCard(view, screen);
    SHLoadPreviews(view);
    return view;
}

void SHKeepLink(NSURL *link, NSString *title, NSScreen *screen) {
    SHCardView *view = SHMakeCard(SHCardLink, SHLinkHeight);
    view.link = link;
    view.text = title;
    SHPaint(view);
    SHShowCard(view, screen);
}

void SHKeepText(NSString *text, NSScreen *screen) {
    const NSRect lines = [text boundingRectWithSize:NSMakeSize(SHCardWidth - 46, SHTextHeight)
                                            options:NSStringDrawingUsesLineFragmentOrigin
                                         attributes:@{NSFontAttributeName : [NSFont systemFontOfSize:11]}
                                            context:nil];
    const CGFloat height = MIN(SHTextHeight, MAX(SHShortTextHeight, ceil(lines.size.height) + 22));
    SHCardView *view = SHMakeCard(SHCardText, height);
    view.text = text;
    SHPaint(view);
    SHShowCard(view, screen);
}


#pragma mark - What the other files use

void SHAddFiles(SHCardView *card, NSArray<NSURL *> *files) {
    card.files = [card.files arrayByAddingObjectsFromArray:files];
    SHPaint(card);
    SHLoadPreviews(card);
}

BOOL SHHasCards(void) {
    return SHCards.count > 0;
}
