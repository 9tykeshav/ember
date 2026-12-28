#import <AVFoundation/AVFoundation.h>

NS_ASSUME_NONNULL_BEGIN

// Stereo PCM straight to Core Audio, plus the clock it defines. It answers the
// messages ReelMedia sends to AVSampleBufferRenderSynchronizer and
// AVSampleBufferAudioRenderer, so either output can serve the same transport.
// The system audio renderer wakes several threads for every small buffer. This
// asks the device for its largest buffer, about 85 ms, and sleeps in between.
//
// Pictures stay on AVSampleBufferDisplayLayer, following `timebase`. Call from
// one serial queue, except rate, currentTime and volume, which any thread may use.
@interface EmberSound : NSObject
+ (nullable instancetype)soundOnQueue:(dispatch_queue_t)queue;
+ (BOOL)deviceSuitable;
@property(nonatomic,readonly) CMTimebaseRef timebase;
@property float rate, volume; // The rate is 0 or 1.
@property(readonly) CMTime currentTime;
@property(readonly,getter=isReadyForMoreMediaData) BOOL readyForMoreMediaData;
@property(readonly) AVQueuedSampleBufferRenderingStatus status;
@property(readonly,nullable) NSError *error;
@property(copy,nullable) void (^onRefill)(void), (^onFailure)(void), (^onDeviceChange)(void);
- (void)setRate:(float)rate time:(CMTime)time;
- (void)refillAtHz:(int)hz;
- (void)enqueueSampleBuffer:(CMSampleBufferRef)sample;
- (void)flush;
- (void)close;
@end
NS_ASSUME_NONNULL_END
