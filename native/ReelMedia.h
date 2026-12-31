#import <AVFoundation/AVFoundation.h>

NS_ASSUME_NONNULL_BEGIN

// Little-endian header followed immediately by the raw subtitle payload.
// The receiver copies this header because the next record may be unaligned.
typedef struct {
    uint32_t length;
    uint16_t track, kind; // 0 plain text, 1 MOV text, 2 Matroska ASS
    int64_t startMS, endMS;
} EmberCueHeader;
_Static_assert(sizeof(EmberCueHeader)==24,"Blood caption header must be 24 bytes");

// All public methods and callbacks are main-thread only. Times are in seconds.
@interface ReelMedia : NSObject
// Keep at most one prospective local input. Pass nil to drop it.
+ (void)preloadURL:(nullable NSURL *)url;
- (instancetype)initWithURL:(NSURL *)url;
@property(nonatomic,readonly) NSString *decoderLabel;
// Integer dB per band, clamped to ±12. Flat settings bypass processing.
- (void)setDialogueBoost:(BOOL)boost normalize:(BOOL)normalize
                    bass:(NSInteger)bass mid:(NSInteger)mid treble:(NSInteger)treble;
@property(nonatomic,readonly) AVSampleBufferDisplayLayer *layer;
@property(nonatomic,readonly) BOOL ready, playing, ended;
@property(nonatomic,readonly,nullable) NSString *error;
@property(nonatomic,readonly) double duration, time, fps;
@property(nonatomic,readonly) CGSize size;
// Declared stream color tags, independent of the current display's capabilities.
@property(nonatomic,readonly) NSString *colorDescription;
@property(nonatomic,readonly) NSInteger rotation;
@property(nonatomic) float volume, speed;
@property(nonatomic) double audioDelay; // Media seconds, positive values play sound later.
@property(nonatomic) BOOL surroundEnabled; // Preserve known 5.1/7.1 layouts as linear PCM.
@property(nonatomic,readonly) NSInteger audioChannels; // Submitted channels, before device mixing.
@property(nonatomic,copy,nullable) void (^onAudioNotice)(NSString *message);
@property(nonatomic,readonly) NSArray<NSString *> *audioTracks;
@property(nonatomic,readonly) NSArray<NSDictionary *> *audioDetails, *subtitleDetails;
@property(nonatomic,readonly) BOOL imageSubtitles;
@property(nonatomic,readonly) NSArray<NSString *> *unavailableTracks;
@property(nonatomic) NSInteger audioIndex; // -1 if none
@property(nonatomic,readonly) NSArray<NSString *> *subtitleTracks;
@property(nonatomic,readonly) NSArray<NSDictionary *> *chapters; // time (NSNumber), title (NSString)
@property(nonatomic,copy,nullable) void (^onReady)(void);
@property(nonatomic,copy,nullable) void (^onError)(NSString *message);
@property(nonatomic,copy,nullable) void (^onEnd)(void);
@property(nonatomic,copy,nullable) void (^onCaptions)(NSData *batch);
@property(nonatomic,readonly) BOOL usingDirectOutput; // EmberSound rather than the system audio renderer.
- (nullable CVPixelBufferRef)copyPicture CF_RETURNS_RETAINED; // The displayed picture.
// A slow sound route can leave an otherwise ready movie waiting. Offer
// the first sync picture without starting the clock or consuming packets.
- (void)showOpeningPicture:(void (^)(void))shown;
- (void)play;
- (void)pause;
- (void)seek:(double)seconds;
- (void)close;
@end
NS_ASSUME_NONNULL_END
