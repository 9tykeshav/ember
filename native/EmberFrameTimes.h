#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Call from the main thread. Step 0 returns the start of the current frame,
// ±1 its neighbours. Only the latest request gets a callback. A negative
// result means the file lacks usable timestamps within the read budget.
@interface EmberFrameTimes : NSObject
- (instancetype)initWithURL:(NSURL *)url;
- (void)resolve:(double)seconds step:(NSInteger)step completion:(void (^)(double actualTime))done;
- (void)cancel; // Permanently stop this reader.
@end

NS_ASSUME_NONNULL_END
