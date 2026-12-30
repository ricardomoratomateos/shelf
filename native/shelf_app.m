// The app: its menu bar item and what every window of it has in common.
#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>

#import "shelf_shared.h"

@interface SHAppTarget : NSObject <NSMenuItemValidation>
- (void)clearShelf:(id)sender;
- (void)toggleLogin:(id)sender;
@end

@implementation SHAppTarget
- (void)clearShelf:(id)sender {
    (void)sender;
    SHClearCards();
}
- (void)toggleLogin:(id)sender {
    (void)sender;
    SMAppService *service = SMAppService.mainAppService;
    NSError *error = nil;
    const BOOL ok = service.status == SMAppServiceStatusEnabled ? [service unregisterAndReturnError:&error]
                                                                : [service registerAndReturnError:&error];
    if (!ok) NSLog(@"shelf: open at login: %@", error.localizedDescription);
    // macOS can hold the change until the user approves it there.
    if (!ok || service.status == SMAppServiceStatusRequiresApproval) [SMAppService openSystemSettingsLoginItems];
}
- (BOOL)validateMenuItem:(NSMenuItem *)item {
    if (item.action == @selector(clearShelf:)) return SHHasCards();
    if (item.action == @selector(toggleLogin:)) {
        item.state = SMAppService.mainAppService.status == SMAppServiceStatusEnabled ? NSControlStateValueOn
                                                                                     : NSControlStateValueOff;
    }
    return YES;
}
@end

NSScreen *SHScreenUnderPointer(void) {
    const NSPoint mouse = NSEvent.mouseLocation;
    for (NSScreen *screen in NSScreen.screens) {
        if (NSMouseInRect(mouse, screen.frame, NO)) return screen;
    }
    return NSScreen.screens.firstObject;
}

NSPanel *SHFloatingPanel(NSRect frame) {
    NSPanel *panel = [[NSPanel alloc] initWithContentRect:frame
                                                styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                  backing:NSBackingStoreBuffered
                                                    defer:NO];
    panel.releasedWhenClosed = NO;
    panel.level = NSStatusWindowLevel;
    panel.hidesOnDeactivate = NO;
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary;
    return panel;
}

void shelf_run(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

        static SHAppTarget *target = nil;
        static NSStatusItem *status = nil;
        target = [[SHAppTarget alloc] init];
        status = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
        NSImage *icon = [NSImage imageWithSystemSymbolName:@"tray.full" accessibilityDescription:@"Shelf"];
        icon.template = YES;
        status.button.image = icon;

        NSMenu *menu = [[NSMenu alloc] init];
        [menu addItemWithTitle:@"Clear the shelf" action:@selector(clearShelf:) keyEquivalent:@""].target = target;
        if ([NSBundle.mainBundle.bundlePath hasSuffix:@".app"]) {
            [menu addItemWithTitle:@"Open at login" action:@selector(toggleLogin:) keyEquivalent:@""].target = target;
        }
        [menu addItem:NSMenuItem.separatorItem];
        [menu addItemWithTitle:@"Quit Shelf" action:@selector(terminate:) keyEquivalent:@""].target = NSApp;
        status.menu = menu;

        SHWatchDrags();
        [NSApp run];
    }
}
