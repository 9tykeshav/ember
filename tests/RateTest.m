// Exercise the native renderer offscreen. Accelerated playback can exceed
// the panel refresh rate, so record renderer drops separately from stalls.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <VideoToolbox/VideoToolbox.h>
#import <stdatomic.h>
#import "ReelMedia.h"

static atomic_bool reordered, decoded, videoFallback, audioFallback;
static atomic_uint buffered;
void measure(const char *label) {
    if (!strcmp(label,"buffered")) ++buffered;
    if (!strcmp(label,"reordered path enabled")) reordered=true;
    if (!strcmp(label,"decoded first frame")) decoded=true;
    if (!strcmp(label,"falling back to general decoder")) videoFallback=true;
    if (!strcmp(label,"falling back to PCM")) audioFallback=true;
}

static BOOL waitUntil(ReelMedia *movie,double seconds,BOOL (^ready)(void)) {
    double end=CACurrentMediaTime()+seconds;
    do {
        @autoreleasepool {
            if (movie.error) return NO;
            if (ready()) return YES;
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                     beforeDate:[NSDate dateWithTimeIntervalSinceNow:.004]];
        }
    } while (CACurrentMediaTime()<end);
    return NO;
}

// Use VideoToolbox to normalize compressed and linear IOSurfaces before
// comparing luma. Never sample row padding or retain a full-size picture.
static NSData *picture(ReelMedia *movie) {
    static VTPixelTransferSessionRef transfer;
    static CVPixelBufferRef small;
    if (!transfer && VTPixelTransferSessionCreate(NULL,&transfer)) return nil;
    NSDictionary *attrs=@{(id)kCVPixelBufferIOSurfacePropertiesKey:@{}};
    if (!small && CVPixelBufferCreate(NULL,128,72,kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                (__bridge CFDictionaryRef)attrs,&small)) return nil;
    CVPixelBufferRef source=[movie copyPicture];
    if (!source) return nil;
    OSStatus status=VTPixelTransferSessionTransferImage(transfer,source,small);
    CVPixelBufferRelease(source);
    if (status || CVPixelBufferLockBaseAddress(small,kCVPixelBufferLock_ReadOnly)) return nil;
    uint8_t luma[128*72];
    const uint8_t *src=CVPixelBufferGetBaseAddressOfPlane(small,0);
    size_t pitch=CVPixelBufferGetBytesPerRowOfPlane(small,0);
    if (src) for (int y=0;y<72;y++) memcpy(luma+y*128,src+y*pitch,128);
    CVPixelBufferUnlockBaseAddress(small,kCVPixelBufferLock_ReadOnly);
    return src ? [NSData dataWithBytes:luma length:sizeof(luma)] : nil;
}

// A seek publishes its requested clock time immediately. Do not mistake
// that time, or a transitioning surface from the prior fill, for success.
// Require a new completed fill, visible change, and a stable luma image.
static NSData *pausedSeek(ReelMedia *movie,double target,NSData *before) {
    unsigned previous=buffered;
    [movie seek:target];
    __block NSData *candidate=nil;
    __block double since=0;
    BOOL ok=waitUntil(movie,2,^BOOL{
        if (buffered<=previous || movie.playing || fabs(movie.time-target)>.01) return NO;
        NSData *frame=picture(movie);
        if (!frame || [frame isEqual:before]) { candidate=nil; return NO; }
        if (![frame isEqual:candidate]) {
            candidate=frame;
            since=CACurrentMediaTime();
            return NO;
        }
        return CACurrentMediaTime()-since>=.08;
    });
    return ok ? candidate : nil;
}

typedef struct {
    double clock, playhead, delay;
    long frames, drops, corrupt;
} Reading;
static BOOL sample(ReelMedia *movie,Reading *out) {
    __block BOOL complete=NO;
    __block AVVideoPerformanceMetrics *metrics;
    out->clock=CACurrentMediaTime();
    out->playhead=movie.time;
    [movie.layer.sampleBufferRenderer loadVideoPerformanceMetricsWithCompletionHandler:^(AVVideoPerformanceMetrics *m) {
        dispatch_async(dispatch_get_main_queue(),^{metrics=m; complete=YES;});
    }];
    if (!waitUntil(movie,1,^BOOL{return complete;}) || !metrics) return NO;
    out->frames=(long)metrics.totalNumberOfFrames;
    out->drops=(long)metrics.numberOfDroppedFrames;
    out->corrupt=(long)metrics.numberOfCorruptedFrames;
    out->delay=metrics.totalAccumulatedFrameDelay;
    return YES;
}

static BOOL check(ReelMedia *movie,NSString *name,int rate,BOOL compressed) {
    const double target=rate==2 ? 6.315 : 1.125;
    const double window=2.0;
    #define REQUIRE(expr) do { if (!(expr)) { fprintf(stderr,"FAIL %s %dx %s (time %.3f, %s)\n", \
        name.UTF8String,rate,#expr,movie.time,movie.error.UTF8String ?: "no renderer error"); return NO; } } while (0)
    REQUIRE(waitUntil(movie,5,^BOOL{return movie.ready && buffered && picture(movie)!=nil;}));
    REQUIRE(!movie.playing && movie.volume==0 && movie.duration>20);
    BOOL silent=[name isEqual:@"Silent.mp4"];
    REQUIRE(movie.audioTracks.count==(silent?0:1) && movie.audioIndex==(silent?-1:0));
    NSData *before=picture(movie);
    REQUIRE(before);
    movie.speed=rate;
    NSData *seekFrame=pausedSeek(movie,target,before);
    REQUIRE(seekFrame);
    [movie play];
    REQUIRE(waitUntil(movie,2,^BOOL{return movie.playing && movie.time>target+.5*rate;}));
    Reading a,b;
    REQUIRE(sample(movie,&a));
    REQUIRE(waitUntil(movie,window+1,^BOOL{return CACurrentMediaTime()-a.clock>=window;}));
    REQUIRE(sample(movie,&b));
    REQUIRE(movie.playing && !movie.ended);
    [movie pause];
    double elapsed=b.clock-a.clock, advance=b.playhead-a.playhead, speed=advance/elapsed;
    long frames=b.frames-a.frames, drops=b.drops-a.drops, corrupt=b.corrupt-a.corrupt;
    double paused=movie.time;
    NSData *last=picture(movie);
    REQUIRE(last && ![last isEqual:seekFrame]);
    double started=CACurrentMediaTime();
    NSData *second=pausedSeek(movie,target,last);
    double repeatMS=1000*(CACurrentMediaTime()-started);
    BOOL matched=[seekFrame isEqual:second];
    // The M2 laptop panel can present up to 60 unique pictures per second.
    // Use the lower panel limit on slower displays. Keep all raw drop counts.
    double panel=NSScreen.mainScreen.maximumFramesPerSecond;
    double possible=fmin(rate*movie.fps,panel>0 ? fmin(panel,60) : 60);
    BOOL ok=matched && elapsed<window+.2 && fabs(speed-rate)<.05 && paused>=b.playhead-.01 &&
        frames>0 && drops>=0 && corrupt==0 && frames>=.9*advance*movie.fps &&
        frames-drops>=.9*possible*elapsed &&
        !videoFallback && !audioFallback && reordered==compressed && decoded!=compressed;
    printf("%s,%d,%.3f,%.6f,%.6f,%.4f,%.3f,%d,%ld,%ld,%ld,%.6f,%lu,%d,%d,%d,%d,%s\n",
        name.UTF8String,rate,movie.fps,elapsed,advance,speed,repeatMS,matched,frames,drops,corrupt,b.delay-a.delay,
        (unsigned long)movie.audioTracks.count,(int)reordered,(int)decoded,(int)videoFallback,(int)audioFallback,ok?"pass":"fail");
    fflush(stdout);
    REQUIRE(ok);
    return YES;
    #undef REQUIRE
}

int main(int argc,char **argv) {
    if (argc<2) return 2;
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(-5000,-5000,640,360)
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView.wantsLayer=YES;
        [window orderBack:nil];
        int failed=0;
        puts("clip,requested_rate,fps,wall_s,advanced_s,observed_rate,repeat_with_80ms_hold_ms,repeat_matched,frames,drops,corrupt,frame_delay_s,audio_tracks,reordered,decoded,video_fallback,audio_fallback,status");
        for (int i=1;i<argc;i++) @autoreleasepool {
            NSURL *url=[NSURL fileURLWithPath:@(argv[i])];
            NSString *name=url.lastPathComponent;
            BOOL compressed=[name hasPrefix:@"Everyday."] || [name isEqual:@"Silent.mp4"] || [name isEqual:@"Cinema10.mkv"];
            buffered=0;
            reordered=decoded=videoFallback=audioFallback=false;
            ReelMedia *movie=[[ReelMedia alloc] initWithURL:url];
            movie.volume=0;
            movie.layer.frame=window.contentView.bounds;
            [window.contentView.layer addSublayer:movie.layer];
            if (!check(movie,name,2,compressed) || !check(movie,name,4,compressed)) failed++;
            [movie close];
            [movie.layer removeFromSuperlayer];
        }
        return failed!=0;
    }
}
