#import <AppKit/AppKit.h>

// Keep the text field's normal color and font size when a styled line ends.
// 0 clears, 1 is plain text, 2 carries Blood's compact style header.
void EmberSetCaption(NSTextField *label, NSString *text, int64_t kind);
void EmberSizeCaption(NSTextField *label, CGFloat point);
