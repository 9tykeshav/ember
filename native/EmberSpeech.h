#import <Cocoa/Cocoa.h>

// One cancellable, memory-only pass per opt-in analysis. No player,
// audio output or user preference is touched by the scanner.
@interface EmberSpeech : NSObject
@property(nonatomic,readonly) NSString *levels;
@property(nonatomic,readonly) NSData *overview;
- (void)scan:(NSURL *)url track:(NSInteger)index duration:(double)duration delay:(double)delay
    finished:(void (^)(EmberSpeech *reader))finished;
- (void)cancel;
@end

void EmberDrawWaveform(NSData *data, CGFloat width, CGFloat middle, double fraction);
