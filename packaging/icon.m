// Draws the app icon. Usage: icon OUT.png (1024 x 1024)
#import <AppKit/AppKit.h>

static NSColor *RGB(int hex, CGFloat alpha) {
    return [NSColor colorWithSRGBRed:(hex >> 16 & 255) / 255.0 green:(hex >> 8 & 255) / 255.0 blue:(hex & 255) / 255.0 alpha:alpha];
}

static NSBezierPath *Rounded(CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat r) {
    return [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, y, w, h) xRadius:r yRadius:r];
}

static void Shadow(CGFloat alpha, CGFloat blur, CGFloat drop) {
    NSShadow *shadow = [[NSShadow alloc] init];
    shadow.shadowColor = [NSColor colorWithWhite:0 alpha:alpha];
    shadow.shadowBlurRadius = blur;
    shadow.shadowOffset = NSMakeSize(0, -drop);
    [shadow set];
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    @autoreleasepool {
        NSBitmapImageRep *image = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                          pixelsWide:1024
                                                                          pixelsHigh:1024
                                                                       bitsPerSample:8
                                                                     samplesPerPixel:4
                                                                            hasAlpha:YES
                                                                            isPlanar:NO
                                                                      colorSpaceName:NSCalibratedRGBColorSpace
                                                                         bytesPerRow:0
                                                                        bitsPerPixel:0];
        image = [image bitmapImageRepByRetaggingWithColorSpace:NSColorSpace.sRGBColorSpace];
        NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:image];

        // Apple's icon grid: an 824 pt tile inside 1024.
        NSBezierPath *tile = Rounded(100, 100, 824, 824, 186);
        [NSGraphicsContext saveGraphicsState];
        Shadow(0.35, 28, 12);
        [RGB(0x10262E, 1) setFill];
        [tile fill];
        [NSGraphicsContext restoreGraphicsState];
        [NSGraphicsContext saveGraphicsState];
        [tile addClip];
        [[[NSGradient alloc] initWithColorsAndLocations:RGB(0x0D2B33, 1), 0.0, RGB(0x12736E, 1), 0.55, RGB(0x7BD3A8, 1), 1.0, nil]
            drawInRect:NSMakeRect(100, 100, 824, 824)
                 angle:-52];

        // Three cards that wait against the right edge.
        const CGFloat places[3][3] = {{466, 612, 0.55}, {420, 424, 0.8}, {374, 236, 1}};
        for (int i = 0; i < 3; i++) {
            const CGFloat x = places[i][0], y = places[i][1];
            [NSGraphicsContext saveGraphicsState];
            Shadow(0.3, 30, 14);
            [[NSColor colorWithWhite:1 alpha:places[i][2]] setFill];
            [Rounded(x, y, 844 - x, 160, 40) fill];
            [NSGraphicsContext restoreGraphicsState];
            [RGB(0x12545A, 0.75) setFill];
            [Rounded(x + 44, y + 92, 190, 28, 14) fill];
            [Rounded(x + 44, y + 44, 126, 28, 14) fill];
        }

        // An arrow that puts one there.
        NSBezierPath *arrow = [NSBezierPath bezierPath];
        [arrow moveToPoint:NSMakePoint(182, 316)];
        [arrow lineToPoint:NSMakePoint(306, 316)];
        [arrow moveToPoint:NSMakePoint(256, 372)];
        [arrow lineToPoint:NSMakePoint(312, 316)];
        [arrow lineToPoint:NSMakePoint(256, 260)];
        arrow.lineWidth = 34;
        arrow.lineCapStyle = NSLineCapStyleRound;
        arrow.lineJoinStyle = NSLineJoinStyleRound;
        [[NSColor whiteColor] setStroke];
        [arrow stroke];
        [NSGraphicsContext restoreGraphicsState];
        [NSGraphicsContext.currentContext flushGraphics];
        NSData *png = [image representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        return [png writeToFile:@(argv[1]) atomically:YES] ? 0 : 1;
    }
}
