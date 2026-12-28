// Exercise the actual AppKit text field offscreen, including resizes and
// changing from a styled line back to a plain subtitle on the same track.
#import "CaptionStyle.h"

#define CHECK(x) do { if (!(x)) { NSLog(@"FAIL caption check %s",#x); exit(1); } } while (0)

static NSUInteger redPixels(NSTextField *label) {
    NSBitmapImageRep *buffer=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:480
        pixelsHigh:120 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSGraphicsContext *context=[NSGraphicsContext graphicsContextWithBitmapImageRep:buffer];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:context];
    [NSColor.blackColor setFill];
    NSRectFill(NSMakeRect(0,0,480,120));
    [label.attributedStringValue drawInRect:NSMakeRect(0,0,480,120)];
    [NSGraphicsContext restoreGraphicsState];
    NSUInteger found=0;
    for (int y=0;y<120;y++) {
        const uint8_t *p=buffer.bitmapData+y*buffer.bytesPerRow;
        for (int x=0;x<480;x++,p+=4) if (p[0]>170 && p[1]<80 && p[2]<80) found++;
    }
    return found;
}

static void exercise(NSColor *base) {
    NSTextField *label=[NSTextField wrappingLabelWithString:@""];
    label.maximumNumberOfLines=4;
    label.textColor=base;
    label.alignment=NSTextAlignmentCenter;
    EmberSizeCaption(label,25);
    EmberSetCaption(label,@"0,3,3;3,5,5;6,9,534773776;9,10,8;|Yes!!\nRed! 🌈",2);
    CHECK(!label.hidden && [label.stringValue isEqual:@"Yes!!\nRed! 🌈"]);
    CHECK(redPixels(label)>40);
    for (NSNumber *size in @[@25,@19,@36]) {
        EmberSizeCaption(label,size.doubleValue);
        NSAttributedString *a=label.attributedStringValue;
        NSFont *bold=[a attribute:NSFontAttributeName atIndex:3 effectiveRange:NULL];
        NSFont *italic=[a attribute:NSFontAttributeName atIndex:1 effectiveRange:NULL];
        CHECK(italic.pointSize==size.doubleValue && bold.pointSize==size.doubleValue);
        CHECK([NSFontManager.sharedFontManager traitsOfFont:bold]&NSBoldFontMask);
        CHECK(([NSFontManager.sharedFontManager traitsOfFont:italic]&NSItalicFontMask) ||
               [a attribute:NSObliquenessAttributeName atIndex:1 effectiveRange:NULL]);
        CHECK([a attribute:NSUnderlineStyleAttributeName atIndex:4 effectiveRange:NULL]);
        CHECK(![a attribute:NSUnderlineStyleAttributeName atIndex:5 effectiveRange:NULL]);
        CHECK([a attribute:NSStrikethroughStyleAttributeName atIndex:9 effectiveRange:NULL]);
        CHECK([[a attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] isEqual:base]);
        CHECK([a.string isEqual:@"Yes!!\nRed! 🌈"]);
    }
    EmberSetCaption(label,@"0,2,534773776;|Hi",2);
    CHECK(redPixels(label)>20);
    EmberSetCaption(label,@"0,2,2;|Eye",1);
    CHECK([label.stringValue isEqual:@"0,2,2;|Eye"]);
    CHECK(label.font.pointSize==36 && [label.textColor isEqual:base]);
    CHECK(label.alignment==NSTextAlignmentCenter && redPixels(label)==0);
    EmberSetCaption(label,@"1,2,1;2,999,1;|🌈x",2);
    CHECK([label.stringValue isEqual:@"🌈x"]);
    EmberSetCaption(label,@"",0);
    CHECK(label.hidden && label.stringValue.length==0);
    EmberSetCaption(label,@"literal <b> & 🛫",1);
    CHECK(!label.hidden && [label.stringValue isEqual:@"literal <b> & 🛫"]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        exercise(NSColor.whiteColor);
        exercise([NSColor colorWithSRGBRed:1 green:.91 blue:.65 alpha:1]);
        NSLog(@"PASS styled subtitles, Unicode, color rasterization, resize, reset and both base colors");
    }
    return 0;
}
