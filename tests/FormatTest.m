// Synthetic media only. Test the player renderer and pre-output PCM, not file
// extensions or an external decoder. See formats.py for patch timing.
#import <Cocoa/Cocoa.h>
#import <VideoToolbox/VideoToolbox.h>
#import <stdatomic.h>
#import "ReelMedia.h"
#import "PixelProbe.h"

static atomic_bool heard;
BOOL rejectAudioForTest(void) { return NO; }
BOOL rejectVideoForTest(BOOL opening) { (void)opening; return NO; }
void inspectAudio(int stream, const float *pcm, size_t samples) {
    (void)stream;
    if (heard) return;
    for (size_t i=0; i<samples; i++) {
        if (isfinite(pcm[i]) && fabsf(pcm[i])>1e-5f) { heard=true; break; }
    }
}

static BOOL waitFor(ReelMedia *movie, BOOL (^predicate)(void)) {
    double deadline=CACurrentMediaTime()+3;
    do {
        @autoreleasepool {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                    beforeDate:[NSDate dateWithTimeIntervalSinceNow:.012]];
            if (movie.error) return NO;
            if (predicate()) return YES;
        }
    } while (CACurrentMediaTime() < deadline);
    return NO;
}

// Do not read a compressed/tiled IOSurface as a linear pixel array. Convert
// the displayed picture to a small, ordinary 420v buffer, then read luma.
static int luma(ReelMedia *movie) {
    CVPixelBufferRef source=[movie copyPicture];
    if (!source) return -1;
    CVPixelBufferRef small=NULL;
    static VTPixelTransferSessionRef transfer;
    if (!transfer) VTPixelTransferSessionCreate(NULL,&transfer);
    int y=-1;
    NSDictionary *attrs=@{(id)kCVPixelBufferIOSurfacePropertiesKey:@{}};
    if (transfer && !CVPixelBufferCreate(NULL,128,72,kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                 (__bridge CFDictionaryRef)attrs,&small) &&
        !VTPixelTransferSessionTransferImage(transfer,source,small) &&
        !CVPixelBufferLockBaseAddress(small,kCVPixelBufferLock_ReadOnly)) {
        const uint8_t *plane=CVPixelBufferGetBaseAddressOfPlane(small,0);
        if (plane) y=plane[36*CVPixelBufferGetBytesPerRowOfPlane(small,0)+32];
        CVPixelBufferUnlockBaseAddress(small,kCVPixelBufferLock_ReadOnly);
    }
    if (small) CVPixelBufferRelease(small);
    CVPixelBufferRelease(source);
    return y;
}

static int test(ReelMedia *movie) {
    __block int first=-1, playing=-1, forward=-1, backward=-1;
    BOOL initialAudio=NO, resumedAudio=NO;
    const char *status="pass";
    if (!waitFor(movie,^BOOL { return movie.ready && (first=luma(movie))>=0; })) {
        status="open"; goto done;
    }
    if (first>42) { status="first picture"; goto done; }
    [movie play];
    if (!waitFor(movie,^BOOL {
        return movie.time>1.04 && (playing=luma(movie))>=100 && playing<165;
    })) { status="playback"; goto done; }
    [movie pause];
    initialAudio=heard;
    [movie seek:2.44];
    if (!waitFor(movie,^BOOL {
        return !movie.playing && fabs(movie.time-2.44)<.08 && (forward=luma(movie))>200;
    })) { status="forward seek"; goto done; }
    heard=false;
    [movie seek:.36];
    if (!waitFor(movie,^BOOL {
        return !movie.playing && fabs(movie.time-.36)<.08 && (backward=luma(movie))>=52 && backward<94;
    })) { status="backward seek"; goto done; }
    [movie play];
    if (!waitFor(movie,^BOOL { return movie.time>.73; })) { status="resume"; goto done; }
    resumedAudio=heard;
    if (!resumedAudio) { status="resumed audio"; goto done; }
    if (!waitFor(movie,^BOOL {
        // Require the picture to advance beyond the dark marker after resume.
        if (movie.time<.82 || movie.time>1.9) return NO;
        int y=luma(movie);
        return y>=100 && y<165;
    })) { status="resumed picture"; goto done; }
    if (!initialAudio || movie.audioTracks.count!=1) status="audio";
done:
    if (movie.error) fprintf(stderr,"%s\n",movie.error.UTF8String);
    printf("%s,%d,%d,%d,%d,%d,%d\n",status,first,playing,forward,backward,initialAudio,resumedAudio);
    return strcmp(status,"pass")!=0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc!=2) return 2;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(-5000,-5000,640,360)
                  styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView.wantsLayer=YES;
        [window orderBack:nil];
        ReelMedia *movie=[[ReelMedia alloc] initWithURL:[NSURL fileURLWithPath:@(argv[1])]];
        movie.volume=0;
        movie.layer.frame=window.contentView.bounds;
        [window.contentView.layer addSublayer:movie.layer];
        int result=test(movie);
        fprintf(stderr,"verified %llu planar samples, %llu with nonzero low two bits in 10-bit output\n",
                (unsigned long long)verifiedSamples, (unsigned long long)verifiedLowBits);
        if ([@(argv[1]).lastPathComponent isEqualToString:@"Ten.mkv"] &&
            !VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1) && !verifiedLowBits) result=1;
        [movie close];
        [movie.layer removeFromSuperlayer];
        return result;
    }
}
