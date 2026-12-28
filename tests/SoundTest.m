// Muted, offscreen test. Check the actual Core Media buffers and their PTS,
// including both channel order and source position against FFmpeg's decode.
#import <Cocoa/Cocoa.h>
#import <stdatomic.h>
#import "ReelMedia.h"

#define CHECK(x) do { if (!(x)) { NSLog(@"FAIL %s at line %d",#x,__LINE__); exit(1); } } while(0)

static NSData *references[4];
static BOOL surround;
static atomic_int captured, restored, track, offset, width, targetMS;
static atomic_ulong values;
static atomic_int worstMicro;
static atomic_int finalSample;

void restoredAAC(void) { ++restored; }

void inspectPCM(CMSampleBufferRef sample, int stream, double shift, double target) {
    const CMAudioFormatDescriptionRef format=CMSampleBufferGetFormatDescription(sample);
    const AudioStreamBasicDescription *fmt=CMAudioFormatDescriptionGetStreamBasicDescription(format);
    CHECK(fmt && fmt->mFormatID==kAudioFormatLinearPCM && fmt->mSampleRate==48000);
    int channels=fmt->mChannelsPerFrame;
    CHECK(stream>0 && stream<4 && references[stream]);
    CHECK(channels==2 || channels==6 || channels==8);
    int count=(int)CMSampleBufferGetNumSamples(sample);
    double pts=CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample));
    CHECK(isfinite(pts) && pts>=target-.00002 && pts>=shift-.00002);
    int source=(int)llround((pts-shift)*48000);
    int end=(int)llround(pts*48000)+count;
    CHECK(source>=0 && count>0 && end<=6*48000);
    size_t bytes=0;
    char *raw=NULL;
    CHECK(!CMBlockBufferGetDataPointer(CMSampleBufferGetDataBuffer(sample),0,&bytes,NULL,&raw));
    CHECK(bytes==(size_t)channels*count*sizeof(float));
    if (channels>2) {
        size_t n=0;
        const AudioChannelLayout *layout=CMAudioFormatDescriptionGetChannelLayout(format,&n);
        AudioChannelLayoutTag tag=stream==1?kAudioChannelLayoutTag_WAVE_5_1_B:
            (stream==2?kAudioChannelLayoutTag_WAVE_7_1:kAudioChannelLayoutTag_WAVE_5_1_A);
        CHECK(surround && layout && n && layout->mChannelLayoutTag==tag);
        CHECK(channels==(stream==2?8:6));
    }
    // The stereo downmix has its own matrix. Check preserved layouts and
    // shifted stereo AAC directly, allowing for fractional AAC decode noise.
    if (channels>2 || !surround) {
        CHECK(((size_t)source+count)*channels*sizeof(float)<=references[stream].length);
        const float *ref=(const float *)references[stream].bytes+source*channels;
        const float *data=(const float *)raw;
        double err=0;
        for (int i=0; i<count*channels; ++i) {
            CHECK(isfinite(data[i]));
            err=fmax(err,fabs(ref[i]-data[i]));
        }
        if (err>(surround?1e-6:1e-4)) {
            NSLog(@"FAIL track %d %d channels, target %.6f pts %.6f shift %.6f, sample %d, error %.8f",
                  stream,channels,target,pts,shift,source,err);
            exit(1);
        }
        values+=(unsigned long)count*channels;
        if (err*1e6>worstMicro) worstMicro=(int)ceil(err*1e6);
    }
    track=stream;
    offset=(int)lround(shift*1000);
    width=channels;
    targetMS=(int)lround(target*1000);
    finalSample=end;
    ++captured;
}

static void waitFor(BOOL (^done)(void)) {
    double start=CACurrentMediaTime();
    while (!done()) {
        @autoreleasepool {
            if (CACurrentMediaTime()-start>6) {
                NSLog(@"FAIL timeout, track %d delay %d ms channels %d target %d ms PCM %d AAC %d",
                      (int)track,(int)offset,(int)width,(int)targetMS,(int)captured,(int)restored);
                exit(1);
            }
            [[NSRunLoop mainRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
        }
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        CHECK(argc==2);
        NSString *path=@(argv[1]);
        surround=[path hasSuffix:@".mkv"];
        for (int i=1; i<=(surround?3:2); ++i) {
            references[i]=[NSData dataWithContentsOfFile:[path stringByAppendingFormat:@".%d",i]];
            CHECK(references[i].length>0);
        }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(-4000,-4000,320,180)
                   styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView.wantsLayer=YES;
        [window orderBack:nil];
        ReelMedia *m=[[ReelMedia alloc] initWithURL:[NSURL fileURLWithPath:path]];
        m.volume=0;
        m.layer.frame=window.contentView.bounds;
        [window.contentView.layer addSublayer:m.layer];
        m.onError=^(NSString *message){ NSLog(@"FAIL %@",message); exit(1); };
        m.onAudioNotice=m.onError;
        m.audioDelay=.25;
        m.surroundEnabled=surround;
        [m play];
        waitFor(^BOOL{ return m.ready && m.time>.42 && offset==250; });
        CHECK(m.audioChannels==(surround?6:2) && track==1);
        [m pause];
        m.audioDelay=-.35;
        [m seek:2.125];
        waitFor(^BOOL{ return targetMS==2125 && offset==-350; });
        CHECK(!m.playing && fabs(m.time-2.125)<.001);
        m.audioIndex=1;
        waitFor(^BOOL{ return track==2 && targetMS==2125 && offset==-350; });
        CHECK(m.audioChannels==(surround?8:2));
        m.speed=2;
        [m play];
        waitFor(^BOOL{ return m.time>2.63; });
        m.audioDelay=.45;
        waitFor(^BOOL{ return offset==450 && m.time>3; });
        [m pause];
        if (surround) {
            m.audioIndex=2;
            waitFor(^BOOL{ return track==3 && width==6; });
            m.surroundEnabled=NO;
            waitFor(^BOOL{ return width==2; });
            m.audioDelay=0;
            waitFor(^BOOL{ return offset==0; });
            m.surroundEnabled=YES;
            waitFor(^BOOL{ return width==6; });
        } else {
            int n=restored;
            m.audioDelay=0;
            waitFor(^BOOL{ return restored>n; });
        }
        m.audioIndex=0;
        m.audioDelay=-10;
        CHECK(m.audioDelay==-5);
        [m seek:0];
        waitFor(^BOOL{ return offset==-5000 && !targetMS && track==1; });
        m.audioDelay=10;
        CHECK(m.audioDelay==5);
        [m seek:5.05];
        waitFor(^BOOL{ return offset==5000 && targetMS==5050; });
        [m play];
        waitFor(^BOOL{ return m.ended; });
        CHECK(finalSample==6*48000 && !m.error && values>100000);
        [m close];
        [m.layer removeFromSuperlayer];
        printf("PASS %s, %lu PCM values, max error <= %d ppm, signed shifts, pause, seek, tracks, 2x, reset, EOF\n",
               path.lastPathComponent.UTF8String,(unsigned long)values,(int)worstMicro);
    }
    return 0;
}
