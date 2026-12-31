// Exercise the real demuxer and muted renderer through their existing probes.
#import <Cocoa/Cocoa.h>
#import <stdatomic.h>
#import "ReelMedia.h"
#import "ember.h"

#define CHECK(x) do { if (!(x)) { NSLog(@"FAIL engine %s at line %d",#x,__LINE__); exit(1); } } while (0)
static atomic_int prepared,adopted,submitted,compressed;

static dispatch_semaphore_t audioGate;
void measure(const char *label) {
    if (!strcmp(label,"opening audio") && audioGate)
        CHECK(dispatch_semaphore_wait(audioGate,dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_SEC))==0);
    if (!strcmp(label,"next input ready")) ++prepared;
    if (!strcmp(label,"adopted next input")) ++adopted;
}

static void waitFor(BOOL (^done)(void)) {
    double start=CACurrentMediaTime();
    while (!done()) @autoreleasepool {
        if (CACurrentMediaTime()-start>10) {
            NSLog(@"FAIL engine timeout, prepared %d adopted %d PCM %d AAC %d",
                  (int)prepared,(int)adopted,(int)submitted,(int)compressed);
            exit(1);
        }
        [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.001]];
    }
}

static void prepare(NSURL *url) {
    int previous=prepared;
    [ReelMedia preloadURL:url];
    waitFor(^BOOL{ return prepared>previous; });
}

static ReelMedia *openMovie(NSWindow *window, NSURL *url) {
    ReelMedia *m=[[ReelMedia alloc] initWithURL:url];
    m.volume=0;
    m.layer.frame=window.contentView.bounds;
    [window.contentView.layer addSublayer:m.layer];
    m.onError=^(NSString *message){ NSLog(@"FAIL %@",message); exit(1); };
    m.onAudioNotice=m.onError;
    waitFor(^BOOL{ return m.ready; });
    return m;
}

// Optional in-process benchmark. Give the worker time to finish before
// starting the timer, as it would near the end of the preceding video.
// Measure the wait at the transition, including the new audio route.
static void benchmarkOpen(NSWindow *window, NSURL *url) {
    for (int round=0; round<9; ++round) {
        for (int pass=0; pass<2; ++pass) @autoreleasepool {
            BOOL preload=(round+pass)%2;
            int previous=adopted;
            if (preload) prepare(url);
            double start=CACurrentMediaTime();
            ReelMedia *movie=openMovie(window,url);
            [movie play];
            waitFor(^BOOL{
                CVPixelBufferRef picture=[movie copyPicture];
                if (!picture) return NO;
                CVPixelBufferRelease(picture);
                return YES;
            });
            double elapsed=(CACurrentMediaTime()-start)*1000;
            CHECK(adopted==previous+preload);
            [movie close];
            [movie.layer removeFromSuperlayer];
            if (round) printf("%s %s %.2f ms\n",preload?"prepared":"regular",url.lastPathComponent.UTF8String,elapsed);
        }
    }
}

// Capture the first 1024 stereo frames at a fixed paused position. Only
// the decoder queue writes, and each capture publishes to the main thread.
enum { Values=1024*2 };
static float snapshots[4][Values];
static int streams[4];
void restoredAAC(void) { ++compressed; }
void inspectPCM(CMSampleBufferRef sample,int stream,double shift,double target) {
    double pts=CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample));
    if (shift!=.125 || fabs(target-2.125)>.00002 || fabs(pts-target)>.00002) return;
    int i=submitted;
    CHECK(i<4);
    const AudioStreamBasicDescription *fmt=CMAudioFormatDescriptionGetStreamBasicDescription(
        CMSampleBufferGetFormatDescription(sample));
    CHECK(fmt && fmt->mFormatID==kAudioFormatLinearPCM && fmt->mSampleRate==48000 && fmt->mChannelsPerFrame==2);
    CHECK(!CMBlockBufferCopyDataBytes(CMSampleBufferGetDataBuffer(sample),0,sizeof(snapshots[i]),snapshots[i]));
    streams[i]=stream;
    ++submitted;
}

static void checkPair(int dry,int wet) {
    float expected[Values], state[18]={0};
    memcpy(expected,snapshots[dry],sizeof(expected));
    ember_enhance(expected,Values,state,18,2,48000,3,-2,4,3);
    double change=0;
    for (int j=0;j<Values;j++) {
        float actual=snapshots[wet][j];
        CHECK(isfinite(actual) && fabs(actual-expected[j])<.00001);
        change=fmax(change,fabs(actual-snapshots[dry][j]));
    }
    CHECK(change>.001 && streams[dry]==streams[wet]);
}

// Hold audio initialization independently of the media queue to reproduce
// a cold launch without changing the system audio device or volume.
static void slowSound(NSWindow *window,NSURL *url) {
    audioGate=dispatch_semaphore_create(0);
    ReelMedia *m=[[ReelMedia alloc] initWithURL:url];
    m.volume=0;
    m.layer.frame=window.contentView.bounds;
    [window.contentView.layer addSublayer:m.layer];
    __block BOOL shown=NO;
    __block CVPixelBufferRef first=NULL;
    [m showOpeningPicture:^{ shown=YES; }];
    waitFor(^BOOL{
        if (!shown) return NO;
        first=[m copyPicture];
        return first!=NULL;
    });
    CHECK(!m.ready && m.time==0 && m.size.width>0);
    dispatch_semaphore_signal(audioGate);
    waitFor(^BOOL{ return m.ready; });
    audioGate=nil;
    [m play];
    waitFor(^BOOL{
        if (m.time<.25) return NO;
        CVPixelBufferRef playing=[m copyPicture];
        BOOL advanced=playing && playing!=first;
        if (playing) CVPixelBufferRelease(playing);
        return advanced;
    });
    CVPixelBufferRelease(first);
    CHECK(m.playing && !m.error && m.audioIndex==0);
    [m close];
    [m.layer removeFromSuperlayer];
    puts("PASS first picture during delayed audio initialization and normal playback after handoff");
}

int main(int argc,char **argv) {
    @autoreleasepool {
        CHECK(argc>=2);
        NSURL *dir=[NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSURL *next=[dir URLByAppendingPathComponent:@"Next.mp4"];
        NSURL *replacement=[dir URLByAppendingPathComponent:@"Replacement.mp4"];
        NSFileManager *fm=NSFileManager.defaultManager;
        CHECK([fm copyItemAtURL:[NSURL fileURLWithPath:@"build/fixtures/Orbit.mp4"] toURL:next error:nil]);
        CHECK([fm copyItemAtURL:[NSURL fileURLWithPath:@"build/fixtures/Small.mp4"] toURL:replacement error:nil]);
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(-4000,-4000,320,180)
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView.wantsLayer=YES;
        [window orderBack:nil];
        slowSound(window,next);
        prepare(next);
        ReelMedia *m=openMovie(window,next);
        CHECK(adopted==1 && m.audioTracks.count==2 && m.audioIndex==0);
        // An audio offset forces the unprocessed reference through PCM even
        // on devices that would usually pass AAC straight to the renderer.
        m.audioDelay=.125;
        [m seek:2.125];
        waitFor(^BOOL{ return submitted==1; });
        [m setDialogueBoost:YES normalize:YES bass:-2 mid:4 treble:3];
        waitFor(^BOOL{ return submitted==2; });
        m.audioIndex=1;
        waitFor(^BOOL{ return submitted==3; });
        [m setDialogueBoost:NO normalize:NO bass:0 mid:0 treble:0];
        waitFor(^BOOL{ return submitted==4; });
        CHECK(streams[0]!=streams[2] && !m.playing && fabs(m.time-2.125)<.001);
        checkPair(0,1);
        checkPair(3,2);
        [m seek:3];
        m.speed=2;
        int before=compressed;
        m.audioDelay=0;
        [m play];
        waitFor(^BOOL{ return compressed>before && m.time>3.2; });
        [m close];
        [m.layer removeFromSuperlayer];
        puts("PASS next input adopted, enhanced PCM on both tracks, flat reset and AAC recovery");

        prepare(replacement);
        [ReelMedia preloadURL:nil];
        m=openMovie(window,replacement);
        CHECK(adopted==1 && m.size.width==320);
        [m close];
        [m.layer removeFromSuperlayer];
        prepare(next);
        CHECK(!rename(replacement.fileSystemRepresentation,next.fileSystemRepresentation));
        m=openMovie(window,next);
        CHECK(adopted==1 && m.size.width==320 && m.audioTracks.count==0);
        [m close];
        [m.layer removeFromSuperlayer];
        puts("PASS cancelled and replaced queue inputs fall back to a fresh open");
        for (int i=2;i<argc;i++) benchmarkOpen(window,[NSURL fileURLWithPath:@(argv[i])]);
    }
    return 0;
}
