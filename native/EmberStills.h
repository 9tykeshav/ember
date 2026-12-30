#import <CoreImage/CoreImage.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// One instance per open movie. Invoke on main. Encoding, contact-sheet
// decoding and all filesystem operations run on a bounded serial queue.
typedef void (^EmberStillResult)(NSURL * _Nullable file, NSString * _Nullable error);

@interface EmberStills : NSObject
@property(nonatomic,nullable) NSURL *folder;
@property(nonatomic,readonly) BOOL busy;
+ (CIImage *)picture:(CVPixelBufferRef)buffer angle:(NSInteger)angle;
- (void)save:(CIImage *)image to:(NSURL *)destination numbered:(BOOL)numbered completion:(EmberStillResult)done;
- (void)sheet:(NSArray<NSString *> *)samples from:(NSURL *)source angle:(NSInteger)angle
           to:(NSURL *)destination completion:(EmberStillResult)done;
@end

NS_ASSUME_NONNULL_END
