// Test only. Independently decode the exact compressed buffers sent to
// AVFoundation, honoring their presentation timestamps and trim metadata.
#import <AudioToolbox/AudioToolbox.h>
extern BOOL rejectAudioForTest(void);
typedef struct {
    AudioConverterRef decoder;
    CMTime nextPTS;
} AACProbe;

static void closeAACProbe(AACProbe *p) {
    if (p->decoder) AudioConverterDispose(p->decoder);
    *p=(AACProbe){0};
}

typedef struct {
    char *data;
    AudioStreamPacketDescription packet;
} AACInput;

static OSStatus provideAAC(AudioConverterRef converter, UInt32 *n, AudioBufferList *data,
                           AudioStreamPacketDescription **desc, void *context) {
    AACInput *in=context;
    if (!in->data || !*n) { *n=0; return -1; }
    data->mBuffers[0]=(AudioBuffer){2,in->packet.mDataByteSize,in->data};
    *desc=&in->packet;
    *n=1;
    in->data=NULL;
    return noErr;
}

#define PROBE(expr) do { if (!(expr)) { NSLog(@"FAIL AAC probe %s",#expr); exit(1); } } while(0)
static void inspectAAC(AACProbe *probe, int stream, CMSampleBufferRef sample, double target) {
    CMAudioFormatDescriptionRef f=CMSampleBufferGetFormatDescription(sample);
    const AudioStreamBasicDescription *src=CMAudioFormatDescriptionGetStreamBasicDescription(f);
    PROBE(src && src->mChannelsPerFrame==2 && src->mFramesPerPacket==1024);
    int rate=src->mSampleRate;
    CMTime pts=CMSampleBufferGetPresentationTimeStamp(sample);
    if (!probe->decoder) {
        AudioStreamBasicDescription dst={.mFormatID=kAudioFormatLinearPCM,.mFormatFlags=kAudioFormatFlagsNativeFloatPacked,
            .mBytesPerFrame=8,.mBytesPerPacket=8,.mFramesPerPacket=1,.mBitsPerChannel=32,.mChannelsPerFrame=2,.mSampleRate=rate};
        PROBE(!AudioConverterNew(src,&dst,&probe->decoder));
        size_t len=0;
        const void *cookie=CMAudioFormatDescriptionGetMagicCookie(f,&len);
        PROBE(cookie && !AudioConverterSetProperty(probe->decoder,kAudioConverterDecompressionMagicCookie,len,cookie));
    } else PROBE(CMTimeCompare(pts,probe->nextPTS)==0);
    const AudioStreamPacketDescription *descs=NULL;
    size_t bytes=0;
    PROBE(!CMSampleBufferGetAudioStreamPacketDescriptionsPtr(sample,&descs,&bytes));
    int n=CMSampleBufferGetNumSamples(sample);
    PROBE(n>0 && bytes==n*sizeof(*descs));
    char *buffer=NULL;
    size_t length=0;
    PROBE(!CMBlockBufferGetDataPointer(CMSampleBufferGetDataBuffer(sample),0,&length,NULL,&buffer));
    CMTime duration=CMSampleBufferGetDuration(sample);
    PROBE(CMTimeCompare(duration,CMTimeMake(n*1024,rate))==0);
    probe->nextPTS=CMTimeAdd(pts,duration);
    CFDictionaryRef trim=CMGetAttachment(sample,kCMSampleBufferAttachmentKey_TrimDurationAtStart,NULL);
    int skip=trim ? CMTimeConvertScale(CMTimeMakeFromDictionary(trim),rate,kCMTimeRoundingMethod_Default).value : 0;
    CFDictionaryRef end=CMGetAttachment(sample,kCMSampleBufferAttachmentKey_TrimDurationAtEnd,NULL);
    int tail=end ? CMTimeConvertScale(CMTimeMakeFromDictionary(end),rate,kCMTimeRoundingMethod_Default).value : 0;
    PROBE(tail>=0 && tail<1024);
    PROBE(CMTimeCompare(CMSampleBufferGetOutputDuration(sample),CMTimeMake(n*1024-skip-tail,rate))==0);
    PROBE(skip>=0 && skip<=n*1024-tail && fabs(skip-fmin(n*1024-tail,fmax(0,(target-CMTimeGetSeconds(pts))*rate)))<=1);
    PROBE(CMTimeCompare(CMSampleBufferGetOutputPresentationTimeStamp(sample),CMTimeAdd(pts,CMTimeMake(skip,rate)))==0);
    size_t offset=0;
    for (int i=0;i<n;i++) {
        PROBE(descs[i].mStartOffset==(int64_t)offset && descs[i].mDataByteSize<=length-offset);
        float pcm[2048];
        AudioBufferList out={1,{{2,sizeof(pcm),pcm}}};
        UInt32 frames=1024;
        AACInput in={buffer+offset,descs[i]};
        in.packet.mStartOffset=0;
        PROBE(!AudioConverterFillComplexBuffer(probe->decoder,provideAAC,&in,&frames,&out,NULL));
        PROBE(frames==1024 && !in.data);
        int discarded=MIN(skip,1024);
        skip-=discarded;
        int endFrame=1024-(i==n-1?tail:0);
        if (discarded<endFrame) inspectAudio(stream,pcm+discarded*2,2*(endFrame-discarded));
        offset+=descs[i].mDataByteSize;
    }
    PROBE(offset==length);
}
#undef PROBE
