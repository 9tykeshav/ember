#import <Cocoa/Cocoa.h>
@class ReelMedia;

// The HUD samples only while explicitly visible.
@interface EmberHUD : NSView
- (instancetype)initWithMovie:(ReelMedia *)movie;
- (void)stop;
@end

@interface EmberEqualizer : NSPanel
+ (void)applyPreferences:(NSUserDefaults *)prefs toMovie:(ReelMedia *)movie;
- (instancetype)initWithDefaults:(NSUserDefaults *)prefs movie:(ReelMedia *)movie;
- (void)finish:(id)sender;
@end
