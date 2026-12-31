#import "Bridge.h"
#import "EmberThumb.h"
NSColor *Accent(void);
NSImage *Symbol(NSString *name,CGFloat size,NSFontWeight weight);
NSString *ClockString(double sec);
NSString *TimeLabel(double sec, BOOL precise);

// Transparent host for a single native glass group or its accessibility fallback.
@interface EmberGlass : NSView
@property(readonly) NSView *interior;
- (instancetype)initWithRadius:(CGFloat)radius;
@end
NSTextField *Label(NSString *text,CGFloat size,NSFontWeight weight,CGFloat alpha);

@interface EmberButton:NSButton
@property(nonatomic) BOOL primary,soft,selected,segment;
@property CGFloat rounding;
- (void)icon:(NSString *)symbol size:(CGFloat)size;
+ (instancetype)action:(NSString *)name icon:(NSString *)symbol help:(NSString *)title;
@end
@interface Stage:NSView
@property(copy) void (^onLayout)(void);
@property(copy) void (^files)(NSArray<NSURL *> *files);
@property(copy) void (^pointerInside)(BOOL inside);
- (void)trackPointerAt:(NSPoint)windowPoint;
@property(copy) void (^context)(NSEvent *event);
@property BOOL watching,draggingFiles,instantClick,disablePinch;
@property(copy) void (^clickAction)(BOOL twice);
@property(copy) NSString *horizontal,*vertical;
@property(copy) BOOL (^pan)(CGFloat dx,CGFloat dy);
@property(copy) void (^seekGesture)(double delta,BOOL end,BOOL cancel);
- (void)resetGesture;
- (void)scrollX:(CGFloat)x y:(CGFloat)y phase:(NSEventPhase)phase;
@property(copy) void (^magnify)(CGFloat step);
@end
@interface PlayerControls:NSView
- (void)setVisible:(BOOL)visible animated:(BOOL)animated;
@end
@interface Shade:NSView
@property(nonatomic) BOOL top;
@end
@interface TimelineView:NSView
@property(nonatomic,copy) NSData *waveform;
@property double now, duration, anchor, loopIn, loopOut;
@property NSArray<NSDictionary *> *marks;
@property EmberThumb *thumb;
@property NSImageView *still;
@property NSTextField *previewTime;
@property NSView *popover;
@property BOOL dragging,precise,selectionOnly;
- (void)previewTimeAt:(double)time;
- (void)exit;
@end
@interface ResultList:NSTableView
@end
