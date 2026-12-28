#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// Main thread only. Keep the route alive until completion. Closing while the
// system player is preparing returns the original time and playback state.
@interface EmberRoute : NSObject
- (void)presentIn:(NSWindow *)window url:(NSURL *)url time:(double)seconds
           volume:(float)volume rate:(float)rate playing:(BOOL)playing
       completion:(void (^)(double time, BOOL playing, NSString * _Nullable error))done;
- (void)close;
@end

NS_ASSUME_NONNULL_END
