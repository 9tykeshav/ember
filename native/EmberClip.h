#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// One export per instance. Call on main with a local .mov URL from a save
// panel (including its replacement confirmation). Completion runs once on
// main, asynchronously. Success means !cancelled && error == nil.
// Passthrough sets the presentation range [start, end). The movie may carry
// source tracks and extra compressed samples needed to decode that range.
@interface EmberClip : NSObject
- (void)exportSource:(NSURL *)source to:(NSURL *)destination
             startMS:(int64_t)start endMS:(int64_t)end
          completion:(void (^)(BOOL cancelled, NSString * _Nullable error))done;
- (void)cancel;
@end

NS_ASSUME_NONNULL_END
