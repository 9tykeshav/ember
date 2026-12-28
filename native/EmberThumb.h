#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Keyframe previews for a local movie. Call on the main thread.
/// Only the latest request is guaranteed a callback. Closing cancels all requests.
@interface EmberThumb : NSObject
- (instancetype)initWithURL:(NSURL *)url;
- (void)request:(double)seconds completion:(void (^)(NSImage * _Nullable image))done;
// Enqueue a still for one visible search result. Stale rows are skipped.
- (void)enqueue:(double)seconds visible:(BOOL (^)(void))visible completion:(void (^)(NSImage *image))done;
- (void)close;
@end

NS_ASSUME_NONNULL_END
