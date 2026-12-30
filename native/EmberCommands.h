#import <Cocoa/Cocoa.h>

// The Blood menu declarations are the command registry. Reuse actual
// NSMenuItems so enablement, shortcuts and palette actions cannot drift.
@interface EmberCommands : NSObject
- (instancetype)initWithMenu:(NSMenu *)menu defaults:(NSUserDefaults *)defaults;
- (NSMenuItem *)itemForEvent:(NSEvent *)event;
- (void)copyShortcutTo:(NSMenuItem *)item;
- (NSMenuItem *)item:(NSString *)event value:(NSInteger)value;
- (NSString *)labelForItem:(NSMenuItem *)item;
- (void)showIn:(NSWindow *)window page:(NSInteger)page;
- (BOOL)handleSheetKey:(NSEvent *)event;
- (void)runClick:(BOOL)twice;
@property(copy) void (^didChange)(void);
@end
