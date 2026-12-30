#import <Cocoa/Cocoa.h>
#import <CoreImage/CoreImage.h>
#import <VideoToolbox/VideoToolbox.h>
#import "ReelMedia.h"
#import "EmberThumb.h"
#import <stdatomic.h>

// Tap the interleaved stereo samples just before submission to AVFoundation.
// The physical audio renderer stays muted for the entire test.
static atomic_int lastAudibleStream;
static atomic_int rejectedSessions;
static atomic_int aacAttempts;
static atomic_uint_fast64_t submittedFrames;
static atomic_bool heardAfterRejection;
BOOL rejectAudioForTest(void) {
    const char *rejection=getenv("EMBER_REJECT_AAC");
    int n=++aacAttempts;
    return rejection && n==atoi(rejection);
}
#ifdef EMBER_TESTS
static atomic_bool reordered, fallback;
void measure(const char *label) {
    if (!strcmp(label,getenv("EMBER_SILENT_VP9")?"compressed vp9 enabled":"reordered path enabled")) reordered=true;
    if (!strcmp(label,"falling back to general decoder")) fallback=true;
}
#endif
BOOL rejectVideoForTest(BOOL opening) {
    if (!getenv(opening?"EMBER_REJECT_OPEN":"EMBER_REJECT_SEEK")) return NO;
    ++rejectedSessions;
    return YES;
}
void inspectAudio(int stream, const float *pcm, size_t samples) {
    submittedFrames+=samples/2;
    if (getenv("EMBER_PCM_DUMP")) fwrite(pcm,sizeof(float),samples,stdout);
    for (size_t i=0;i<samples;i++) {
        if (isfinite(pcm[i]) && fabs(pcm[i])>.00001) {
            const char *rejection=getenv("EMBER_REJECT_AAC");
            if (rejection && aacAttempts>=atoi(rejection)) heardAfterRejection=true;
            lastAudibleStream=stream;
            return;
        }
    }
}

static double until(BOOL (^ready)(void), double timeout) {
    double t = CACurrentMediaTime();
    do {
        @autoreleasepool {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
        }
        if (ready()) return CACurrentMediaTime() - t;
    } while (CACurrentMediaTime() - t < timeout);
    return -1;
}

// The system renderer can return a compressed/tiled IOSurface. Only linear
// bi-planar surfaces permit direct luma reads at row * stride + column.
static CVPixelBufferRef copyReadablePicture(ReelMedia *m) {
    CVPixelBufferRef p = [m copyPicture];
    if (!p) return NULL;
    OSType type=CVPixelBufferGetPixelFormatType(p);
    if (type==kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ||
        type==kCVPixelFormatType_420YpCbCr8BiPlanarFullRange ||
        type==kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange) return p;
    static VTPixelTransferSessionRef transfer;
    if (!transfer) VTPixelTransferSessionCreate(NULL,&transfer);
    CVPixelBufferRef linear=NULL;
    NSDictionary *attrs=@{(id)kCVPixelBufferIOSurfacePropertiesKey:@{}};
    if (!transfer || CVPixelBufferCreate(NULL,CVPixelBufferGetWidth(p),CVPixelBufferGetHeight(p),
            kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,(__bridge CFDictionaryRef)attrs,&linear)
            || VTPixelTransferSessionTransferImage(transfer,p,linear)) {
        NSLog(@"Unable to read renderer output of type %08x",type);
        CVPixelBufferRelease(linear);
        linear=NULL;
    }
    CVPixelBufferRelease(p);
    return linear;
}

static uint64_t frameHash(ReelMedia *m) {
    CVPixelBufferRef p = copyReadablePicture(m);
    if (!p) return 0;
    if (CVPixelBufferLockBaseAddress(p,kCVPixelBufferLock_ReadOnly)) { CVPixelBufferRelease(p); return 0; }
    uint8_t *bytes = (uint8_t *)CVPixelBufferGetBaseAddressOfPlane(p,0);
    size_t length = CVPixelBufferGetBytesPerRowOfPlane(p,0)*CVPixelBufferGetHeightOfPlane(p,0);
    uint64_t result = 1;
    for (size_t i = 0; i<length; i+=31) result = result * 33 + bytes[i];
    CVPixelBufferUnlockBaseAddress(p,kCVPixelBufferLock_ReadOnly);
    CVPixelBufferRelease(p);
    return result;
}

#define CHECK(expr) do { if (!(expr)) { NSLog(@"FAIL %s (%@, time %.2f, status %ld)",#expr,m.error,m.time,(long)m.layer.sampleBufferRenderer.status); [m close]; return 1; } } while (0)

#include "SeekTest.inc"
#ifdef EMBER_TESTS
#include "ProbeTest.inc"
#endif

// Request one preview per cache bucket across the first six seconds. Adjacent
// buckets can share an image, but crossing a keyframe must change the still.
static int verifyPreviews(NSString *path) {
    EmberThumb *thumb=[[EmberThumb alloc] initWithURL:[NSURL fileURLWithPath:path]];
    NSMutableArray *images=[NSMutableArray array];
    double start=CACurrentMediaTime();
    for (int i=0;i<12;i++) {
        [thumb request:.25+.5*i completion:^(NSImage *im){ if (im) [images addObject:im]; }];
        if (until(^BOOL{ return images.count==(NSUInteger)(i+1); },2)<0) {
            NSLog(@"FAIL preview %d missing",i); [thumb close]; return 1;
        }
    }
    double ms=(CACurrentMediaTime()-start)*1000;
    [thumb close];
    NSUInteger distinct=[NSSet setWithArray:images].count;
    if (distinct<3 || distinct>=images.count ||
        [[images.firstObject TIFFRepresentation] isEqual:[images.lastObject TIFFRepresentation]]) {
        NSLog(@"FAIL preview reuse or stale image (%lu distinct)",distinct); return 1;
    }
    NSLog(@"PASS %@ 12 timeline previews, %lu distinct images in %.1f ms",path,distinct,ms);
    return 0;
}

static int test(NSString *path,NSView *container) {
    lastAudibleStream=-1;
    aacAttempts=0;
    submittedFrames=0;
    heardAfterRejection=false;
    double started = CACurrentMediaTime();
    ReelMedia *m = [[ReelMedia alloc] initWithURL:[NSURL fileURLWithPath:path]];
    __block int cues = 0, ends = 0;
    m.onCaptions = ^(NSData *batch) {
        const uint8_t *data=batch.bytes;
        for (size_t pos=0;pos<batch.length;) {
            EmberCueHeader h;
            if (batch.length-pos<sizeof(h)) abort();
            memcpy(&h,data+pos,sizeof(h));
            pos+=sizeof(h);
            if (batch.length-pos<h.length) abort();
            NSRange body=NSMakeRange(pos,h.length);
            if (!h.track && h.startMS<h.endMS &&
                ([batch rangeOfData:[@"suitcase" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:body].location!=NSNotFound ||
                 [batch rangeOfData:[@"lighthouse" dataUsingEncoding:NSUTF8StringEncoding] options:0 range:body].location!=NSNotFound)) ++cues;
            pos+=h.length;
        }
    };
    m.onError = ^(NSString *message) { NSLog(@"error %@", message); };
    m.onEnd = ^{ ++ends; };
    m.volume = 0;
    m.layer.frame = container.bounds;
    [container.layer addSublayer:m.layer];
    if ([path hasSuffix:@".bad"]) {
        CHECK(until(^BOOL{ return m.error != nil; },3) >= 0);
        NSLog(@"PASS invalid input reported an error");
        [m close];
        [m.layer removeFromSuperlayer];
        return 0;
    }
    CHECK(until(^BOOL{ return m.ready; }, 5) >= 0);
    CHECK(!m.error && m.size.width >= 320 && m.duration > 5);
    CHECK(m.audioTracks.count == 2);
    if (getenv("EMBER_PCM_DUMP")) {
        CHECK(m.speed==2 && !m.usingDirectOutput);
        [m play];
        if (getenv("EMBER_REQUIRE_RUNWAY")) {
            __block int checks=0;
            __block BOOL underrun=NO;
            CHECK(until(^BOOL{
                double now=m.time;
                if (now>=2.2 && now<=3.8) {
                    checks++;
                    if (submittedFrames < now*48000) underrun=YES;
                }
                return now>=4;
            },5)>=0);
            CHECK(checks>=10 && !underrun);
            NSLog(@"PASS audio kept up during the VFR hold, %d checks",checks);
        }
        CHECK(until(^BOOL{ return m.ended && ends==1; },8)>=0);
        if (getenv("EMBER_REQUIRE_AAC")) CHECK(aacAttempts==atoi(getenv("EMBER_REQUIRE_AAC")));
        if (getenv("EMBER_REJECT_AAC")) CHECK(heardAfterRejection && aacAttempts==atoi(getenv("EMBER_REJECT_AAC")));
        [m close];
        [m.layer removeFromSuperlayer];
        return 0;
    }
    uint64_t first = 0;
    CHECK(until(^BOOL{ return frameHash(m) != 0; }, 3) >= 0);
    first = frameHash(m);
    double cold = CACurrentMediaTime() - started;
    if ([path.lastPathComponent hasPrefix:@"paired."]) {
        // Match the Copy Frame conversion without touching the clipboard.
        CVPixelBufferRef buffer=[m copyPicture];
        CHECK(buffer);
        CIImage *ci=[CIImage imageWithCVPixelBuffer:buffer];
        CGImageRef image=[[CIContext context] createCGImage:ci fromRect:ci.extent];
        CVPixelBufferRelease(buffer);
        CHECK(image && CGImageGetWidth(image)==3840 && CGImageGetHeight(image)==2160);
        CGImageRelease(image);
    }
    [m play];
    CHECK(until(^BOOL{ return m.time > .35; }, 3) >= 0);
    int stream=lastAudibleStream;
    CHECK(stream>=0);
    [m pause];
    CHECK(!m.playing && !m.ended);
    if (![path hasSuffix:@".webm"]) CHECK(cues == 2);
    uint64_t before = frameHash(m);
    [m seek:3.45];
    double latency = until(^BOOL{ uint64_t f=frameHash(m); return f && f != first && f != before; }, 3);
    CHECK(latency >= 0 && fabs(m.time - 3.45) < .1);
    m.audioIndex = 1;
    CHECK(m.audioIndex == 1);
    [m play];
    CHECK(until(^BOOL{ return m.time > 3.9; },3) >= 0);
    CHECK(lastAudibleStream>=0 && lastAudibleStream!=stream);
    m.speed = 1.5;
    [m seek:2];
    [m seek:.4];
    [m seek:5.5];
    CHECK(until(^BOOL{ return m.ended && ends == 1; },3) >= 0);
    [m play];
    CHECK(until(^BOOL{ return m.time > .05 && m.time < .5 && m.playing && !m.ended; },3) >= 0);
    [m close];
    [m.layer removeFromSuperlayer];
    NSLog(@"PASS %@ first displayed %.0fms, paused seek %.0fms, %d cues, %@",path,cold*1e3,latency*1e3,cues,m.audioTracks);
    if ([path.lastPathComponent hasPrefix:@"paired."])
        return verifySeeks(path,container,NO) || verifyPreviews(path);
    return 0;
}
int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(-2000,-2000,640,360)
              styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        w.contentView.wantsLayer = YES;
        [w orderBack:nil];
        int failures = 0;
        for (int i = 1; i < argc; ++i) @autoreleasepool {
            #ifdef EMBER_TESTS
            if (getenv("EMBER_COMPARE_PROBE")) {
                failures+=compareProbe(argv[i]);
                continue;
            }
            if (getenv("EMBER_VERIFY_ORDER")) {
                reordered=fallback=false;
                lastAudibleStream=-1;
                failures+=verifySeeks(@(argv[i]),w.contentView,YES) || verifyPreviews(@(argv[i]));
                if (!getenv("EMBER_SOFTWARE_CASE") && (!reordered || fallback)) {
                    NSLog(@"FAIL compressed playback path did not stay active");
                    ++failures;
                }
                continue;
            }
            #endif
            failures+=test(@(argv[i]),w.contentView);
        }
        if (getenv("EMBER_REJECT_SEEK") || getenv("EMBER_REJECT_OPEN")) {
            if (rejectedSessions<2) { NSLog(@"FAIL fallback was not exercised on both players"); return 1; }
            if (!failures) NSLog(@"PASS automatic recovery after %d native decoder rejections",(int)rejectedSessions);
        }
        return failures;
    }
}
