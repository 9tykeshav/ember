#import "EmberSound.h"
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#import <QuartzCore/QuartzCore.h>
#import <stdatomic.h>
#import <os/lock.h>
#import <arm_neon.h>

static double seconds(uint64_t host) { return CMTimeGetSeconds(CMClockMakeHostTimeFromSystemUnits(host)); }

// Shared with the audio thread. Samples are addressed by their absolute
// position on the media timeline, so gaps play as silence and late data is
// skipped without moving the clock.
enum { RingFrames=1<<16 };
typedef struct {
    float *ring;
    double rate;             // Sample rate of the ring
    _Atomic int64_t start, end; // Valid range of absolute samples
    _Atomic int64_t next;    // Next sample to play
    atomic_bool open;
    _Atomic float volume;
    float gain;
    atomic_uint sequence;    // Odd while the clock pair changes
    _Atomic double host, media;
    double latency;
    dispatch_source_t started;
    atomic_bool signalled;
} Sound;

static void setClock(Sound *s, double host, double media) {
    atomic_fetch_add(&s->sequence,1);
    s->host=host; s->media=media;
    atomic_fetch_add(&s->sequence,1);
}

// The device pulls contiguous stereo floats. Split at the ring boundary
// once per span, so the common steady-volume path has no per-frame branches.
static void copyStereo(float *restrict out, const float *restrict in, UInt32 frames, float gain) {
    if (gain==1) { memcpy(out,in,frames*2*sizeof(float)); return; }
    while (frames>=4) {
        float32x4_t a=vld1q_f32(in),b=vld1q_f32(in+4);
        vst1q_f32(out,vmulq_n_f32(a,gain));
        vst1q_f32(out+4,vmulq_n_f32(b,gain));
        in+=8; out+=8; frames-=4;
    }
    for (UInt32 i=0;i<frames*2;i++) out[i]=in[i]*gain;
}

static OSStatus render(void *info, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                       UInt32 bus, UInt32 count, AudioBufferList *list) {
    Sound *s=info;
    float *out=list->mBuffers[0].mData;
    UInt32 bytes=list->mBuffers[0].mDataByteSize;
    if (!s->open) {
        memset(out,0,bytes);
        s->gain=0;
        *flags|=kAudioUnitRenderAction_OutputIsSilence;
        return noErr;
    }
    int64_t at=s->next, first=s->start, last=s->end;
    UInt32 begin=(UInt32)MIN(count,MAX(0,first-at));
    UInt32 end=(UInt32)MIN(count,MAX(begin,last-at));
    float gain=s->gain, target=s->volume;
    UInt32 ramp=gain==target ? 0 : MIN(count,480u);
    float step=ramp ? (target-gain)/ramp : 0;
    // A fade advances in media time, including silence and underruns.
    if (begin) memset(out,0,begin*2*sizeof(float));
    for (UInt32 i=0;i<MIN(ramp,begin);i++) gain+=step;
    UInt32 i=begin;
    while (i<end) {
        UInt32 slot=(at+i)&(RingFrames-1);
        UInt32 limit=MIN(end,i+RingFrames-slot);
        const float *in=s->ring+2*slot;
        for (;i<MIN(ramp,limit);i++,in+=2) {
            gain+=step;
            out[2*i]=in[0]*gain;
            out[2*i+1]=in[1]*gain;
        }
        if (i<limit) copyStereo(out+2*i,in,limit-i,gain);
        i=limit;
    }
    size_t filled=end*2*sizeof(float);
    if (bytes>filled) memset(out+2*end,0,bytes-filled);
    s->gain=target;
    s->next=at+count;
    return noErr;
}

// Runs once per device cycle, before the unit pulls (and resamples) input.
static OSStatus cycle(void *info, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *time,
                      UInt32 bus, UInt32 count, AudioBufferList *list) {
    Sound *s=info;
    if (!(*flags&kAudioUnitRenderAction_PreRender) || !s->open || !(time->mFlags&kAudioTimeStampHostTimeValid)) return noErr;
    setClock(s,seconds(time->mHostTime)+s->latency,s->next/s->rate);
    if (!atomic_exchange(&s->signalled,true)) dispatch_source_merge_data(s->started,1);
    return noErr;
}

static AudioObjectID outputDevice(void) {
    AudioObjectID device=kAudioObjectUnknown;
    UInt32 size=sizeof device;
    AudioObjectPropertyAddress a={kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal,0};
    AudioObjectGetPropertyData(kAudioObjectSystemObject,&a,0,NULL,&size,&device);
    return device;
}
static const AudioObjectPropertyAddress DefaultDevice={kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal,0};
static const AudioObjectPropertyAddress DeviceRate={kAudioDevicePropertyNominalSampleRate,kAudioObjectPropertyScopeGlobal,0};
static UInt32 number(AudioObjectID object, AudioObjectPropertySelector key, AudioObjectPropertyScope scope) {
    UInt32 value=0, size=sizeof value;
    AudioObjectPropertyAddress a={key,scope,0};
    AudioObjectGetPropertyData(object,&a,0,NULL,&size,&value);
    return value;
}

@implementation EmberSound {
    dispatch_queue_t _queue, _audioQueue;
    dispatch_source_t _timer;
    int _hz;
    os_unfair_lock _timeLock; // Transport state
    float _rate, _volume;
    double _base;             // Media time while stopped
    AudioUnit _unit;
    Sound *_sound;
    AudioObjectID _device;
    AudioObjectPropertyListenerBlock _listener;
    atomic_bool _failed, _closed;
    atomic_int _generation;
}

+ (BOOL)deviceSuitable {
    // Leave wireless and AirPlay routes to the system renderer, which manages
    // their long, varying delay and head tracking.
    AudioObjectID device=outputDevice();
    if (device==kAudioObjectUnknown) return NO;
    switch (number(device,kAudioDevicePropertyTransportType,kAudioObjectPropertyScopeGlobal)) {
        case kAudioDeviceTransportTypeBuiltIn: case kAudioDeviceTransportTypeUSB: case kAudioDeviceTransportTypeHDMI:
        case kAudioDeviceTransportTypeDisplayPort: case kAudioDeviceTransportTypeThunderbolt: return YES;
        default: return NO;
    }
}

+ (instancetype)soundOnQueue:(dispatch_queue_t)queue {
    if (!self.deviceSuitable) return nil;
    EmberSound *s=[self new];
    s->_queue=queue;
    if (CMTimebaseCreateWithSourceClock(NULL,CMClockGetHostTimeClock(),&s->_timebase) || ![s openAudio]) { [s close]; return nil; }
    __weak EmberSound *weak=s;
    s->_timer=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,queue);
    dispatch_source_set_event_handler(s->_timer, ^{ [weak wake]; });
    dispatch_source_set_timer(s->_timer,DISPATCH_TIME_FOREVER,DISPATCH_TIME_FOREVER,0);
    dispatch_activate(s->_timer);
    return s;
}

- (instancetype)init {
    if (!(self=[super init])) return nil;
    _timeLock=OS_UNFAIR_LOCK_INIT;
    _volume=1;
    return self;
}

- (BOOL)openAudio {
    AudioObjectID device=outputDevice();
    AudioComponentDescription kind={kAudioUnitType_Output,kAudioUnitSubType_HALOutput,kAudioUnitManufacturer_Apple,0,0};
    AudioComponent component=AudioComponentFindNext(NULL,&kind);
    if (!component || AudioComponentInstanceNew(component,&_unit)) return NO;
    if (AudioUnitSetProperty(_unit,kAudioOutputUnitProperty_CurrentDevice,kAudioUnitScope_Global,0,&device,sizeof device)) return NO;
    // This size belongs to our process only. Other apps keep their own.
    AudioValueRange range={0};
    UInt32 size=sizeof range;
    AudioObjectPropertyAddress a={kAudioDevicePropertyBufferFrameSizeRange,kAudioObjectPropertyScopeGlobal,0};
    AudioObjectGetPropertyData(device,&a,0,NULL,&size,&range);
    UInt32 frames=(UInt32)fmin(4096,range.mMaximum>0?range.mMaximum:512), slice=8192;
    AudioUnitSetProperty(_unit,kAudioDevicePropertyBufferFrameSize,kAudioUnitScope_Global,0,&frames,sizeof frames);
    AudioUnitSetProperty(_unit,kAudioUnitProperty_MaximumFramesPerSlice,kAudioUnitScope_Global,0,&slice,sizeof slice);
    _sound=calloc(1,sizeof *_sound);
    _sound->ring=calloc(RingFrames,2*sizeof(float));
    if (!_sound->ring) return NO;
    double hz=0;
    size=sizeof hz;
    a.mSelector=kAudioDevicePropertyNominalSampleRate;
    if (AudioObjectGetPropertyData(device,&a,0,NULL,&size,&hz) || hz<=0) return NO;
    UInt32 delay=number(device,kAudioDevicePropertyLatency,kAudioObjectPropertyScopeOutput);
    AudioObjectID stream=0;
    size=sizeof stream;
    a=(AudioObjectPropertyAddress){kAudioDevicePropertyStreams,kAudioObjectPropertyScopeOutput,0};
    AudioObjectGetPropertyData(device,&a,0,NULL,&size,&stream);
    if (stream) delay+=number(stream,kAudioStreamPropertyLatency,kAudioObjectPropertyScopeGlobal);
    _sound->latency=delay/hz;
    _sound->volume=_volume;
    AURenderCallbackStruct pull={render,_sound};
    if (AudioUnitSetProperty(_unit,kAudioUnitProperty_SetRenderCallback,kAudioUnitScope_Input,0,&pull,sizeof pull) ||
        AudioUnitAddRenderNotify(_unit,cycle,_sound)) return NO;
    _audioQueue=dispatch_queue_create("ember.audio.transport",dispatch_queue_attr_make_with_qos_class(NULL,QOS_CLASS_USER_INITIATED,0));
    __weak EmberSound *weak=self;
    _sound->started=dispatch_source_create(DISPATCH_SOURCE_TYPE_DATA_ADD,0,0,_queue);
    dispatch_source_set_event_handler(_sound->started, ^{ [weak wake]; });
    dispatch_activate(_sound->started);
    // Headphones, a new default device or a rate change need a fresh route.
    _device=device;
    _listener=^(__unused UInt32 n, __unused const AudioObjectPropertyAddress *changed) {
        EmberSound *d=weak;
        if (d && !d->_closed && d.onDeviceChange) d.onDeviceChange();
    };
    AudioObjectAddPropertyListenerBlock(kAudioObjectSystemObject,&DefaultDevice,_queue,_listener);
    AudioObjectAddPropertyListenerBlock(device,&DeviceRate,_queue,_listener);
    return [self soundRate:48000];
}

- (BOOL)soundRate:(double)rate {
    if (_sound->rate==rate) return YES;
    AudioStreamBasicDescription f={rate,kAudioFormatLinearPCM,kAudioFormatFlagsNativeFloatPacked,8,1,8,2,32,0};
    AudioUnitUninitialize(_unit);
    if (AudioUnitSetProperty(_unit,kAudioUnitProperty_StreamFormat,kAudioUnitScope_Input,0,&f,sizeof f) || AudioUnitInitialize(_unit)) return NO;
    _sound->rate=rate;
    return YES;
}

// MARK: Transport

// Media time and the host time at which it is audible.
- (BOOL)host:(double *)host media:(double *)media {
    if (!_sound || !_sound->signalled) return NO;
    unsigned a,b;
    do { a=_sound->sequence; *host=_sound->host; *media=_sound->media; b=_sound->sequence; } while (a!=b || a&1);
    return YES;
}
- (double)now {
    os_unfair_lock_lock(&_timeLock);
    double base=_base, h, m;
    BOOL running=_rate>0;
    os_unfair_lock_unlock(&_timeLock);
    if (!running || ![self host:&h media:&m]) return base;
    return fmax(base,m+CACurrentMediaTime()-h);
}
- (CMTime)currentTime { return CMTimeMakeWithSeconds(self.now,1000000); }
- (float)rate { return _rate; }
- (void)setRate:(float)rate {
    rate=rate>0;
    if (_closed || rate==_rate) return;
    if (!rate) { [self setRate:0 time:self.currentTime]; return; }
    os_unfair_lock_lock(&_timeLock);
    _rate=1;
    double base=_base;
    os_unfair_lock_unlock(&_timeLock);
    int token=++_generation;
    dispatch_async(_audioQueue, ^{
        if (token!=self->_generation || self->_closed) return;
        self->_sound->next=llround(base*self->_sound->rate);
        self->_sound->signalled=false;
        self->_sound->open=true;
        if (AudioOutputUnitStart(self->_unit)) [self fail];
    });
}
- (void)setRate:(float)rate time:(CMTime)time {
    if (_closed) return;
    ++_generation;
    os_unfair_lock_lock(&_timeLock);
    BOOL running=_rate>0;
    _rate=0;
    _base=CMTimeGetSeconds(time);
    CMTimebaseSetRate(_timebase,0);
    CMTimebaseSetTime(_timebase,time);
    os_unfair_lock_unlock(&_timeLock);
    _sound->open=false;
    _sound->signalled=false;
    if (running) dispatch_async(_audioQueue, ^{
        // A quick pause and play keeps the device running.
        if (!self->_sound->open) AudioOutputUnitStop(self->_unit);
    });
    if (rate>0) self.rate=rate;
}
- (float)volume { return _volume; }
- (void)setVolume:(float)v { _volume=v; if (_sound) _sound->volume=v; }

// Pictures start with the first audible sample, then follow the audio device.
// Correct them only once the two hardware clocks have drifted by 2 ms.
- (void)followSound {
    double host,media;
    os_unfair_lock_lock(&_timeLock);
    if (_rate>0 && !_closed && [self host:&host media:&media]) {
        CMTime wall=CMClockGetTime(CMClockGetHostTimeClock());
        double shown=CMTimeGetSeconds(CMTimebaseGetTime(_timebase)), heard=media+CMTimeGetSeconds(wall)-host;
        if (CMTimebaseGetRate(_timebase)==0) {
            // Hold the first picture until the sound reaches it.
            CMTimebaseSetRateAndAnchorTime(_timebase,1,CMTimeMakeWithSeconds(media,1000000),CMTimeMakeWithSeconds(host,1000000000));
        } else if (fabs(shown-heard)>.002)
            CMTimebaseSetRateAndAnchorTime(_timebase,1,CMTimeMakeWithSeconds(heard,1000000),wall);
    }
    os_unfair_lock_unlock(&_timeLock);
}
- (void)wake {
    if (_closed || _failed) return;
    [self followSound];
    void (^refill)(void)=self.onRefill;
    if (refill) refill();
}
- (void)refillAtHz:(int)hz {
    if (_closed || hz==_hz) return;
    _hz=hz;
    uint64_t gap=NSEC_PER_SEC/MAX(1,hz);
    dispatch_source_set_timer(_timer,dispatch_time(DISPATCH_TIME_NOW,gap),gap,gap/10);
}

// MARK: Input

// Hold up to a second. The ring keeps the rest for what is still playing.
- (BOOL)isReadyForMoreMediaData { return _sound->end-llround(self.now*_sound->rate)<RingFrames*3/4; }
- (AVQueuedSampleBufferRenderingStatus)status { return AVQueuedSampleBufferRenderingStatusRendering; }
- (NSError *)error { return nil; }
- (void)fail {
    if (atomic_exchange(&_failed,true) || _closed) return;
    dispatch_async(_queue, ^{ void (^failure)(void)=self.onFailure; if (failure) failure(); });
}

- (void)enqueueSampleBuffer:(CMSampleBufferRef)sample {
    CMFormatDescriptionRef format=CMSampleBufferGetFormatDescription(sample);
    const AudioStreamBasicDescription *f=CMAudioFormatDescriptionGetStreamBasicDescription(format);
    if (!_sound || !f || f->mFormatID!=kAudioFormatLinearPCM || f->mChannelsPerFrame!=2 || f->mBytesPerFrame!=8) { [self fail]; return; }
    if (_sound->rate!=f->mSampleRate) {
        // Decided by the first buffer after a flush. Never mid-stream.
        if (_sound->end>_sound->start || _rate>0) { [self fail]; return; }
        __block BOOL ok;
        dispatch_sync(_audioQueue, ^{ ok=[self soundRate:f->mSampleRate]; });
        if (!ok) { [self fail]; return; }
    }
    char *data=NULL;
    size_t contiguous=0, bytes=0;
    CMBlockBufferRef block=CMSampleBufferGetDataBuffer(sample);
    if (!block || CMBlockBufferGetDataPointer(block,0,&contiguous,&bytes,&data) || contiguous<bytes) { [self fail]; return; }
    int64_t at=llround(CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))*_sound->rate), count=bytes/8;
    const float *pcm=(const float *)data;
    if (at<0) { pcm-=2*at; count+=at; at=0; }
    if (count<=0) return;
    int64_t end=_sound->end;
    if (end<=_sound->start) { _sound->start=at; end=at; }
    // Silence across gaps, within the ring. Absolute addresses stay exact.
    for (int64_t i=end;i<at && at-i<=RingFrames;i++) memset(_sound->ring+2*(i&(RingFrames-1)),0,2*sizeof(float));
    int64_t floor=at+count-RingFrames;
    if (floor>_sound->start) _sound->start=floor;
    for (int64_t i=0;i<count;) {
        int64_t slot=(at+i)&(RingFrames-1), n=MIN(count-i,RingFrames-slot);
        memcpy(_sound->ring+2*slot,pcm+2*i,n*2*sizeof(float));
        i+=n;
    }
    _sound->end=MAX(end,at+count);
}

- (void)flush { _sound->start=_sound->end=0; }

- (void)close {
    if (atomic_exchange(&_closed,true)) return;
    ++_generation;
    self.onRefill=nil; self.onFailure=nil; self.onDeviceChange=nil;
    if (_timer) dispatch_source_cancel(_timer);
    if (_timebase) CMTimebaseSetRate(_timebase,0);
    if (_listener) {
        AudioObjectRemovePropertyListenerBlock(kAudioObjectSystemObject,&DefaultDevice,_queue,_listener);
        AudioObjectRemovePropertyListenerBlock(_device,&DeviceRate,_queue,_listener);
        _listener=nil;
    }
    if (_sound) _sound->open=false;
    if (_unit) { AudioOutputUnitStop(_unit); AudioUnitUninitialize(_unit); }
}

- (void)dealloc {
    [self close];
    if (_unit) AudioComponentInstanceDispose(_unit);
    if (_sound) {
        if (_sound->started) dispatch_source_cancel(_sound->started);
        _sound->started=nil;
        free(_sound->ring);
        free(_sound);
    }
    if (_timebase) CFRelease(_timebase);
}
@end
