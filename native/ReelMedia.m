#import "VideoPackets.h"
#import "CaptionReader.h"
#import "ReelMedia.h"
#import "EmberSound.h"
#import <malloc/malloc.h>
#import "ember.h"
#import "PixelPack.h"
#import "VideoColor.h"
#ifdef EMBER_PIXEL_PROBE
extern void inspectPixels(const AVFrame *frame, CVPixelBufferRef pixels);
#endif
#import <libavformat/avformat.h>
#import <libavcodec/avcodec.h>
#import <libavutil/hwcontext.h>
#import <libswresample/swresample.h>
#import <libswscale/swscale.h>
#import <stdatomic.h>
#import <sys/stat.h>
#import <libavutil/display.h>
#ifdef EMBER_SOUND_TEST
extern void inspectPCM(CMSampleBufferRef sample, int stream, double shift, double target);
extern void restoredAAC(void);
#endif
#ifdef EMBER_TESTS
extern void measure(const char *label);
#else
#define measure(x) ((void)0)
#endif

#ifdef EMBER_AUDIO_PROBE
extern void inspectAudio(int stream, const float *pcm, size_t samples);
extern BOOL rejectVideoForTest(BOOL opening);
#import "../tests/AACProbe.h"
#endif

// The demuxer and decoders belong to a single serial queue. Only the display
// layer and the shared Core Media clock cross over to the main thread.
static CMTime stamp(double t) { return CMTimeMakeWithSeconds(t, 1000000); }
static int interrupted(void *flag) { return atomic_load((atomic_bool *)flag); }

static AVFormatContext *openLocal(NSURL *url, atomic_bool *closed) {
    if (!url.isFileURL || !url.fileSystemRepresentation) return NULL;
    AVFormatContext *f = avformat_alloc_context();
    if (!f) return NULL;
    f->interrupt_callback = (AVIOInterruptCB){ interrupted, closed };
    f->max_streams = 256;
    AVDictionary *opts = NULL;
    av_dict_set(&opts, "protocol_whitelist", "file", 0);
    av_dict_set(&opts, "format_whitelist", "matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,avi,mpegts,flv,asf,mpeg,ogg", 0);
    int rc = avformat_open_input(&f, url.fileSystemRepresentation, NULL, &opts);
    av_dict_free(&opts);
    if (rc < 0) avformat_close_input(&f);
    return f;
}

// One speculative demuxer, no extra display layer, audio device or running
// decoder. Only the main thread owns the pending slot. A published reader
// transfers to exactly one media queue. Keep its interrupt flag alive until
// avformat_close_input, including the protocol's own copy of that pointer.
@interface EmberNextInput : NSObject {
@public
    NSURL *url;
    atomic_bool cancelled, ready;
    struct stat identity;
    AVFormatContext *reader;
    EmberPacketQueue prefix;
}
@end

static EmberNextInput *pendingInput;
static dispatch_queue_t preloadQueue(void) {
    static dispatch_once_t once;
    static dispatch_queue_t queue;
    dispatch_once(&once,^{
        queue=dispatch_queue_create("ember.next",dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
    });
    return queue;
}

@implementation EmberNextInput
- (BOOL)unchanged {
    struct stat now;
    return !stat(url.fileSystemRepresentation,&now) && now.st_dev==identity.st_dev &&
        now.st_ino==identity.st_ino && now.st_size==identity.st_size &&
        now.st_mtimespec.tv_sec==identity.st_mtimespec.tv_sec &&
        now.st_mtimespec.tv_nsec==identity.st_mtimespec.tv_nsec;
}

- (void)discard {
    EmberClearPackets(&prefix);
    avformat_close_input(&reader);
}
- (void)prepare {
    if (cancelled) return;
    NSNumber *local=nil;
    if (![url getResourceValue:&local forKey:NSURLVolumeIsLocalKey error:nil] || !local.boolValue ||
        stat(url.fileSystemRepresentation,&identity) || !S_ISREG(identity.st_mode)) return;
    reader=openLocal(url,&cancelled);
    if (!reader) return;
    // Decline large indices or probes. Never guess stream timing from a
    // truncated probe. A miss takes the regular open path.
    const int64_t budget=4*1024*1024;
    bool light=false;
    if (cancelled || !reader->pb || reader->nb_streams>32 || reader->nb_chapters>1000 ||
        reader->pb->bytes_read>budget || EmberInspectStreams(reader,&prefix,&light)<0 ||
        cancelled || reader->pb->bytes_read>budget || prefix.bytes>budget || ![self unchanged]) {
        [self discard];
        return;
    }
    ready=true;
    measure("next input ready");
}
- (void)dealloc { [self discard]; }
@end

static EmberNextInput *takeInput(NSURL *url) {
    EmberNextInput *input=pendingInput;
    if (!input) return nil;
    pendingInput=nil;
    if (url && input->ready && [input->url.path isEqual:url.path]) return input;
    input->cancelled=true;
    // Discarding an open file must not block an AppKit event. This queue
    // also serializes cleanup with an in-progress probe.
    dispatch_async(preloadQueue(),^{ [input discard]; });
    return nil;
}

static NSString *tag(AVDictionary *tags, const char *name) {
    AVDictionaryEntry *e = av_dict_get(tags, name, NULL, 0);
    return e ? [NSString stringWithUTF8String:e->value] : nil;
}
static NSInteger trackRole(AVStream *s) {
    if (s->disposition & AV_DISPOSITION_FORCED) return 1;
    if (s->disposition & AV_DISPOSITION_COMMENT) return 2;
    if (s->disposition & AV_DISPOSITION_HEARING_IMPAIRED) return 3;
    if (s->disposition & AV_DISPOSITION_VISUAL_IMPAIRED) return 4;
    return 0;
}
static NSDictionary *trackDetails(AVStream *s) {
    NSString *lang=tag(s->metadata,"language").lowercaseString;
    return @{@"language": [lang isEqual:@"und"] ? @"" : (lang ?: @""),
             @"role": @(trackRole(s)), @"default": @((s->disposition & AV_DISPOSITION_DEFAULT)!=0),
             @"channels": @(s->codecpar->ch_layout.nb_channels)};
}
static NSString *trackName(AVStream *stream, NSUInteger number) {
    NSString *title = tag(stream->metadata, "title");
    NSString *lang = tag(stream->metadata, "language");
    if ([lang isEqual:@"und"]) lang = nil;
    NSString *name = title.length ? title : ([NSLocale.currentLocale localizedStringForLanguageCode:lang ?: @""] ?: lang);
    if (!name.length) name = [NSString stringWithFormat:@"Track %lu", (unsigned long)number];
    NSString *codec = @(avcodec_get_name(stream->codecpar->codec_id)).uppercaseString;
    if (lang.length && title.length) {
        NSString *language=[NSLocale.currentLocale localizedStringForLanguageCode:lang] ?: lang;
        if (![title localizedCaseInsensitiveContainsString:language]) name=[NSString stringWithFormat:@"%@ · %@",language,title];
    }
    NSInteger role=trackRole(stream);
    if (role) {
        NSString *label=@[@"",@"Forced",@"Commentary",@"SDH",@"Audio description"][role];
        if (![name localizedCaseInsensitiveContainsString:label]) name=[name stringByAppendingFormat:@" · %@",label];
    }
    int channels=stream->codecpar->ch_layout.nb_channels;
    if (channels>2) codec=[codec stringByAppendingFormat:@" · %d ch",channels];
    return [NSString stringWithFormat:@"%@ · %@", name, codec];
}

static enum AVPixelFormat pixelChoice(AVCodecContext *decoder, const enum AVPixelFormat *options) {
    enum AVPixelFormat fallback = AV_PIX_FMT_NONE;
    for (; *options != AV_PIX_FMT_NONE; ++options) {
        if (*options == AV_PIX_FMT_VIDEOTOOLBOX && decoder->hw_device_ctx) return *options;
        if (fallback == AV_PIX_FMT_NONE && sws_isSupportedInput(*options)) fallback = *options;
    }
    return fallback;
}

static AVCodecContext *createDecoder(AVStream *stream, BOOL av1Hardware) {
    AVCodecParameters *p = stream->codecpar;
    // FFmpeg's native av1 decoder requires a hardware backend on macOS.
    const AVCodec *codec = p->codec_id == AV_CODEC_ID_AV1 ?
        avcodec_find_decoder_by_name(av1Hardware ? "av1" : "libdav1d") :
        avcodec_find_decoder(p->codec_id);
    if (!codec) return NULL;
    AVCodecContext *d = avcodec_alloc_context3(codec);
    if (!d || avcodec_parameters_to_context(d, p) < 0) {
        avcodec_free_context(&d);
        return NULL;
    }
    d->pkt_timebase = stream->time_base;
    d->thread_count = 1;
    if (p->codec_type == AVMEDIA_TYPE_VIDEO) {
        d->max_pixels = 8192LL * 4320;
        d->get_format = pixelChoice;
        if (p->codec_id == AV_CODEC_ID_H264 || p->codec_id == AV_CODEC_ID_HEVC ||
            p->codec_id == AV_CODEC_ID_VP9 || av1Hardware)
            av_hwdevice_ctx_create(&d->hw_device_ctx, AV_HWDEVICE_TYPE_VIDEOTOOLBOX, NULL, NULL, 0);
        if (av1Hardware && !d->hw_device_ctx) {
            avcodec_free_context(&d);
            return NULL;
        }
        if (!d->hw_device_ctx && (p->codec_id == AV_CODEC_ID_AV1 || p->codec_id == AV_CODEC_ID_VP8)) {
            AVRational rate = stream->avg_frame_rate;
            d->thread_count = (int)ember_decode_workers(p->width,p->height,rate.num,rate.den);
        } else if (!d->hw_device_ctx || p->codec_id == AV_CODEC_ID_VP9) d->thread_count = 3;
    }
    if (avcodec_open2(d, codec, NULL) < 0) avcodec_free_context(&d);
    return d;
}

static AVCodecContext *decoderFor(AVStream *stream) {
    AVCodecParameters *p = stream->codecpar;
    if (p->codec_id == AV_CODEC_ID_AV1 && p->profile <= AV_PROFILE_AV1_MAIN &&
        VTIsHardwareDecodeSupported(kCMVideoCodecType_AV1)) {
        AVCodecContext *d = createDecoder(stream, YES);
        if (d) return d;
    }
    return createDecoder(stream, NO);
}

typedef struct {
    uint8_t flags; // Bit 0 raises centered dialogue, bit 1 enables linked RMS normalization.
    int8_t bass, mid, treble;
} EmberTone;
static BOOL hasTone(EmberTone t) { return t.flags || t.bass || t.mid || t.treble; }

@implementation ReelMedia {
    NSURL *_url;
    EmberNextInput *_seed;
    AVSampleBufferAudioRenderer *_audio;
    AVSampleBufferDisplayLayer *_layer;
    AVSampleBufferVideoRenderer *_video;
    dispatch_group_t _setup;
    // EmberSound stands in for the clock and audio renderer while active. The
    // system pair is created on first need and kept for the rest of the movie.
    EmberSound *_direct;
    AVSampleBufferRenderSynchronizer *_systemClock;
    AVSampleBufferAudioRenderer *_systemAudio;
    BOOL _declineDirect, _deviceChanged, _attached;
    float _routeSpeed;
    AVSampleBufferRenderSynchronizer *_clock;
    id _observer;
    int _observerHz;
    int64_t _frameUS;
    double _reserve;
    dispatch_queue_t _queue;
    atomic_bool _closed;
    atomic_uint _generation;
    BOOL _waiting;
    double _pending;
    // Decoder state. Worker access only after open.
    AVFormatContext *_format;
    AVCodecContext *_vd, *_ad;
    AVFrame *_frame;
    AVPacket *_packet;
    AVPacket *_leading[8];
    EmberPacketQueue _held;
    BOOL _sparse;
    unsigned _leadingCount;
    BOOL _primed, _openingPicture;
    CGSize _openingSize;
    NSInteger _openingRotation;
    int _vi, _ai;
    NSArray<NSNumber *> *_audios, *_pendingCaptions;
    struct SwsContext *_converter;
    CVPixelBufferPoolRef _pool;
    int _poolWidth, _poolHeight;
    OSType _poolType;
    SwrContext *_mixer;
    AVFormatContext *_delayReader;
    double _shift;
    BOOL _delayEnd, _wide, _rejectWide;
    int _channels;
    atomic_int _outputCount;
    AVChannelLayout _inputLayout;
    enum AVSampleFormat _audioFormat;
    int _inputRate;
    CMAudioFormatDescriptionRef _pcm;
    CMAudioFormatDescriptionRef _aac;
    AudioStreamPacketDescription _aacPackets[24];
    uint8_t *_aacData;
    int _aacBytes, _aacCount, _aacRate, _aacTail;
    double _aacTime;
    BOOL _haveAAC, _declineAAC;
    #ifdef EMBER_AUDIO_PROBE
    AACProbe _probe;
    #endif
    EmberTone _requestedTone, _tone; // Main and decoder queue copies, respectively.
    BOOL _enhancing;
    float _filter[18];
    atomic_int _decoder;
    float *_batch;
    int _capacity, _samples;
    double _batchTime;
    CMVideoFormatDescriptionRef _videoDesc, _compressed;
    NSData *_masteringData, *_lightData;
    int _sourcePrimary, _sourceTransfer;
    int _reorderDepth;
    int64_t _order[4];
    BOOL _missingDTS, _checkSync;
    double _lastDTS, _decodeUntil;
    unsigned _prerollFrames;
    size_t _prerollBytes;
    id _decodeFailure;
    CMMemoryPoolRef _packetPool;
    unsigned _active;
    double _videoTarget, _lastSkippedPTS;
    BOOL _retriedEnd;
    double _origin, _target, _videoUntil, _audioUntil, _frameInterval, _length;
    BOOL _eof, _sentEnd, _failed, _started;
}

+ (void)preloadURL:(NSURL *)url {
    if (pendingInput && [pendingInput->url.path isEqual:url.path]) return;
    takeInput(nil);
    if (!url.isFileURL || !url.fileSystemRepresentation) return;
    EmberNextInput *input=[EmberNextInput new];
    input->url=url;
    pendingInput=input;
    dispatch_async(preloadQueue(),^{ [input prepare]; });
}

- (instancetype)initWithURL:(NSURL *)url {
    if (!(self = [super init])) return nil;
    _url = url;
    _seed=takeInput(url);
    _waiting = YES;
    _generation = 1;
    _speed = _volume = _routeSpeed = 1;
    #ifdef EMBER_AUDIO_PROBE
    // Capture the entire stream at 2x. Changing speed after opening would
    // switch renderers and seek past the initial AAC priming packet.
    if (getenv("EMBER_PCM_DUMP")) _speed = _routeSpeed = 2;
    #endif
    _audioIndex = -1;
    _audioTracks = _subtitleTracks = _unavailableTracks = @[];
    _chapters = @[];
    _setup = dispatch_group_create();
    dispatch_group_enter(_setup);
    _queue = dispatch_queue_create("ember.media.decode", dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    // AVFoundation connects to the system media services on first use. Do
    // this in parallel with file probing, never on AppKit's event thread.
    dispatch_async(_queue, ^{ [self open]; });
    // AppKit owns the display layer. The first framework connection and
    // file probe can run during application startup, before the next turn
    // of the main queue. A caller attaching immediately gets the same layer.
    dispatch_async(dispatch_get_main_queue(), ^{ (void)self.layer; });
    return self;
}

- (AVSampleBufferDisplayLayer *)layer {
    if (!_layer) {
        measure("creating layer");
        _layer = [AVSampleBufferDisplayLayer layer];
        _layer.videoGravity = AVLayerVideoGravityResizeAspect;
        _video = _layer.sampleBufferRenderer;
        measure("layer created");
        dispatch_group_leave(_setup);
    }
    return _layer;
}

- (void)fail:(NSString *)reason {
    if (_failed || _closed) return;
    _failed = YES;
    _clock.rate = 0;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_closed) return;
        self->_error = reason;
        self->_playing = NO;
        if (self.onError) self.onError(reason);
    });
}

- (void)open {
    measure("open worker");
    if (_closed) return;
    BOOL warmed=_seed && [_seed unchanged];
    if (warmed) {
        _format=_seed->reader; _seed->reader=NULL;
        _held=_seed->prefix; _seed->prefix=(EmberPacketQueue){0};
        measure("adopted next input");
    } else {
        [_seed discard];
        _format = openLocal(_url, &_closed);
    }
    if (!_format) { [self fail:@"The file is unreadable or its container isn’t supported."]; return; }
    bool light=false;
    int result=warmed ? 0 : EmberInspectStreams(_format,&_held,&light);
    if (result<0 && light && !_closed) {
        EmberClearPackets(&_held);
        avformat_close_input(&_format);
        _format=openLocal(_url,&_closed);
        result=_format ? avformat_find_stream_info(_format,NULL) : -1;
        light=false;
    }
    if (result < 0) {
        [self fail:@"The file is unreadable or its container isn’t supported."];
        return;
    }
    if (light) measure("Blood AVC probe");
    _vi = av_find_best_stream(_format, AVMEDIA_TYPE_VIDEO, -1, -1, NULL, 0);
    if (_vi < 0) { [self fail:@"No video track was found."]; return; }
    // Audio device discovery and VideoToolbox initialization can both
    // block on system services on first launch. Join them only when the
    // display layer is available. All later route changes stay serialized.
    int best = av_find_best_stream(_format, AVMEDIA_TYPE_AUDIO, -1, _vi, NULL, 0);
    __block EmberSound *initialSound=nil;
    if (best>=0 && _routeSpeed==1 && avcodec_find_decoder(_format->streams[best]->codecpar->codec_id)) {
        dispatch_group_async(_setup,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            measure("opening audio");
            if (!self->_closed) initialSound=[EmberSound soundOnQueue:self->_queue];
            measure("route prepared");
        });
    }
    AVStream *v = _format->streams[_vi];
    const char *container=_format->iformat->name;
    _sparse=!strcmp(container,"mpeg") || !strcmp(container,"ogg");
    [self prepareCompressed];
    if (!_compressed) _vd = decoderFor(v);
    _decoder=_compressed ? 1 : 0;
    measure("decoder created");
    if (!_vd && !_compressed) {
        [self fail:[NSString stringWithFormat:@"Unable to decode %s video.",avcodec_get_name(v->codecpar->codec_id)]];
        return;
    }
    _frame = av_frame_alloc();
    _packet = av_packet_alloc();
    if (!_frame || !_packet) { [self fail:@"Not enough memory for playback."]; return; }
    int primary=v->codecpar->color_primaries, transfer=v->codecpar->color_trc;
    AVRational ratio = av_guess_sample_aspect_ratio(_format,v,NULL);
    CGSize size = CGSizeMake(v->codecpar->width * (ratio.num > 0 && ratio.den > 0 ? av_q2d(ratio) : 1),
                             v->codecpar->height);
    const AVPacketSideData *matrix = av_packet_side_data_get(v->codecpar->coded_side_data, v->codecpar->nb_coded_side_data, AV_PKT_DATA_DISPLAYMATRIX);
    double angle = matrix && matrix->size >= 9*sizeof(int32_t) ? av_display_rotation_get((const int32_t *)matrix->data) : 0;
    NSInteger rotation = isfinite(angle) ? ((int)llround(-angle / 90) + 4) % 4 : 0;
    AVRational rate = av_guess_frame_rate(_format,v,NULL);
    double fps = rate.den && rate.num > 0 ? av_q2d(rate) : 30;
    if (fps < 0.1 || fps > 1000) fps = 30;
    double duration = _format->duration > 0 ? (double)_format->duration / AV_TIME_BASE : 0;
    _origin = _format->start_time != AV_NOPTS_VALUE ? (double)_format->start_time / AV_TIME_BASE : 0;
    NSMutableArray *indices = [NSMutableArray array], *tracks = [NSMutableArray array];
    NSMutableArray *unavailable = [NSMutableArray array];
    NSMutableArray *audioDetails=[NSMutableArray array],*subDetails=[NSMutableArray array];
    BOOL imageSubs=NO;
    NSMutableArray *subs = [NSMutableArray array], *subIndices = [NSMutableArray array], *chapters = [NSMutableArray array];
    NSInteger preferred = -1;
    for (unsigned i=0; i<_format->nb_streams; ++i) {
        AVStream *s = _format->streams[i];
        AVCodecParameters *p = s->codecpar;
        if (p->codec_type == AVMEDIA_TYPE_AUDIO && avcodec_find_decoder(p->codec_id)) {
            if ((int)i == best || preferred < 0) preferred = indices.count;
            [indices addObject:@(i)];
            [tracks addObject:trackName(s, tracks.count+1)];
            [audioDetails addObject:trackDetails(s)];
        } else if (p->codec_type == AVMEDIA_TYPE_SUBTITLE && textTrack(p->codec_id)) {
            [subIndices addObject:@(i)];
            [subs addObject:trackName(s, subs.count+1)];
            [subDetails addObject:trackDetails(s)];
        } else if (p->codec_type == AVMEDIA_TYPE_AUDIO || p->codec_type == AVMEDIA_TYPE_SUBTITLE) {
            if (p->codec_id==AV_CODEC_ID_HDMV_PGS_SUBTITLE || p->codec_id==AV_CODEC_ID_DVD_SUBTITLE ||
                p->codec_id==AV_CODEC_ID_DVB_SUBTITLE) imageSubs=YES;
            NSString *kind = p->codec_type == AVMEDIA_TYPE_AUDIO ? @"Audio" : @"Subtitles";
            [unavailable addObject:[NSString stringWithFormat:@"%@ · %@",kind,trackName(s,i+1)]];
        }
    }
    _audios = indices.copy;
    _ai = -1;
    // Initialize VideoToolbox while the audio device is connecting. Hold a
    // bounded prefix of interleaved audio for the normal, synchronized path.
    if (_vd && _vd->hw_device_ctx && !_held.count) [self primeDecoder];
    for (unsigned i=0; i < _format->nb_chapters && i < 10000; ++i) {
        AVChapter *c = _format->chapters[i];
        NSString *title = tag(c->metadata,"title") ?: [NSString stringWithFormat:@"Chapter %u", i + 1];
        [chapters addObject:@{@"time":@(fmax(0, c->start * av_q2d(c->time_base) - _origin)), @"title":title}];
    }
    _frameInterval = 1.0 / fps;
    _length = duration;
    _openingSize=size;
    _openingRotation=rotation;
    // Prime the first frames while AppKit is still constructing the window.
    // The main thread may only use the clock and audio renderer after ready.
    dispatch_group_notify(_setup,_queue, ^{
        if (self->_closed) return;
        // Keep the displayed still until the normally timed stream takes
        // over. The held prefix starts at the original demux position.
        if (self->_openingPicture) [self->_video flush];
        [self chooseRoute:initialSound];
        measure("renderers connected");
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_closed) return;
            self->_audio.volume=self->_volume;
            self->_pendingCaptions=subIndices.copy;
            self->_fps = fps;
            self->_rotation = rotation;
            self->_sourcePrimary=primary;
            self->_sourceTransfer=transfer;
            self->_size = size;
            self->_duration = duration;
            self->_audioTracks = tracks.copy;
            self->_audioDetails=audioDetails.copy;
            self->_subtitleDetails=subDetails.copy;
            self->_imageSubtitles=imageSubs;
            self->_unavailableTracks = unavailable.copy;
            self->_subtitleTracks = subs.copy;
            self->_audioIndex = preferred;
            self->_chapters = chapters.copy;
            self->_ready = YES;
            if (self.onReady) self.onReady();
            if (self->_generation==1 && (self->_pending>0 ||
                (self->_audioIndex>=0 && (self->_audioDelay || hasTone(self->_requestedTone) ||
                  (self->_surroundEnabled && [self mayUseSurround])))))
                [self seek:self->_pending];
            [self startCaptions];
            // Probing, AppKit and the first decode leave empty heap pages.
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC),dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
                malloc_zone_pressure_relief(NULL,0);
            });
        });
        [self reset:0 audio:preferred token:1];
    });
}

// Only requested after the progress window delay. Keep every packet,
// including interleaved audio, for the normal decoder. Allocate the slot
// before reading so even allocation failure cannot lose a packet.
- (void)showOpeningPicture:(void (^)(void))shown {
    if (_ready || _error || _closed) return;
    dispatch_async(_queue,^{
        if (self->_clock || self->_closed || self->_failed || !self->_compressed ||
            self->_openingPicture || !self->_video.readyForMoreMediaData) return;
        EmberPacketQueue *q=&self->_held;
        for (unsigned i=0;i<MIN(16,EmberQueueLimit) && q->bytes<1024*1024 && !self->_closed;i++) {
            unsigned slot=(q->head+i)%EmberQueueLimit;
            if (i==q->count) {
                AVPacket *next=av_packet_alloc();
                if (!next || av_read_frame(self->_format,next)<0) { av_packet_free(&next); return; }
                q->packets[slot]=next;
                q->count++;
                q->bytes+=next->size;
            }
            AVPacket *packet=q->packets[slot];
            if (packet->stream_index!=self->_vi) continue;
            if (q->bytes>1024*1024 || !(packet->flags&AV_PKT_FLAG_KEY) ||
                (packet->flags&(AV_PKT_FLAG_DISCARD|AV_PKT_FLAG_CORRUPT)) ||
                av_packet_get_side_data(packet,AV_PKT_DATA_NEW_EXTRADATA,NULL)) return;
            CMSampleTimingInfo timing={kCMTimeInvalid,kCMTimeZero,kCMTimeInvalid};
            CMSampleBufferRef sample=EmberCopyVideoSample(packet,self->_compressed,self->_packetPool,timing);
            if (!sample) return;
            CFArrayRef attrs=CMSampleBufferGetSampleAttachmentsArray(sample,YES);
            if (attrs) {
                CFMutableDictionaryRef d=(CFMutableDictionaryRef)CFArrayGetValueAtIndex(attrs,0);
                CFDictionarySetValue(d,kCMSampleAttachmentKey_DisplayImmediately,kCFBooleanTrue);
                [self->_video enqueueSampleBuffer:sample];
                self->_openingPicture=YES;
                dispatch_async(dispatch_get_main_queue(),^{
                    if (self->_closed || self->_ready || self->_error) return;
                    self->_size=self->_openingSize;
                    self->_rotation=self->_openingRotation;
                    shown();
                });
            }
            CFRelease(sample);
            return;
        }
    });
}

// Pick a sound output on the media queue. The main thread only sees the swap
// between turns, while the transport is waiting for this seek to finish.
- (void)chooseRoute:(EmberSound *)initialSound {
    BOOL direct=_audios.count && !_declineDirect && !_wide && _routeSpeed==1 && EmberSound.deviceSuitable;
    if (_clock && direct==(_direct!=nil) && !(_direct && _deviceChanged)) return;
    _deviceChanged=NO;
    EmberSound *next=direct ? (initialSound ?: [EmberSound soundOnQueue:_queue]) : nil, *old=_direct;
    if (direct && !next) _declineDirect=YES;
    if (!next && !_systemClock) {
        _systemClock=[AVSampleBufferRenderSynchronizer new];
        _systemClock.delaysRateChangeUntilHasSufficientMediaData=NO;
        if (_audios.count) {
            _systemAudio=[AVSampleBufferAudioRenderer new];
            [_systemClock addRenderer:_systemAudio];
        }
    }
    if (!_clock && _compressed) [self observeVideoErrors];
    if (_observer) { [_clock removeTimeObserver:_observer]; _observer=nil; }
    if (_clock) { _clock.rate=0; [_video flush]; [_audio flush]; }
    // One clock at a time may drive the layer.
    if (next && _attached) {
        dispatch_semaphore_t gone=dispatch_semaphore_create(0);
        [_systemClock removeRenderer:_video atTime:kCMTimeInvalid completionHandler:^(__unused BOOL ok) { dispatch_semaphore_signal(gone); }];
        dispatch_semaphore_wait(gone,dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC));
        _attached=NO;
    }
    __weak ReelMedia *weak=self;
    next.onRefill=^{ [weak tick]; };
    next.onFailure=^{ [weak leaveDirect]; };
    next.onDeviceChange=^{ [weak deviceChanged]; };
    if (!_clock) {
        _direct=next;
        _clock=next ? (id)next : _systemClock;
        _audio=next ? (id)next : _systemAudio;
        if (next) dispatch_async(dispatch_get_main_queue(), ^{
            if (!self->_closed) self->_layer.controlTimebase=next.timebase;
        });
    } else dispatch_sync(dispatch_get_main_queue(), ^{
        self->_layer.controlTimebase=next ? next.timebase : NULL;
        self->_direct=next;
        self->_clock=next ? (id)next : self->_systemClock;
        self->_audio=next ? (id)next : self->_systemAudio;
        self->_audio.volume=self->_volume;
    });
    if (!next && !_attached) { [_systemClock addRenderer:_video]; _attached=YES; }
    [old close];
    [self configureReserve];
}

- (void)leaveDirect {
    if (_closed || !_direct || !_active) return;
    measure("leaving direct sound");
    double now=CMTimeGetSeconds(_clock.currentTime);
    _declineDirect=YES;
    NSInteger track=_ai<0 ? -1 : (NSInteger)[_audios indexOfObject:@(_ai)];
    [self reset:isfinite(now)?fmax(0,now):_target audio:track token:_generation];
}
- (void)deviceChanged {
    if (_closed || !_direct || !_active || _deviceChanged) return;
    _deviceChanged=YES;
    // Let the new device settle. Several notifications arrive per change.
    __weak ReelMedia *weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,150*NSEC_PER_MSEC),dispatch_get_main_queue(), ^{
        ReelMedia *m=weak;
        if (m && !m->_closed && m->_ready && !m->_ended) [m seek:m.time];
    });
}
- (BOOL)usingDirectOutput { return _ready && _direct!=nil; }
- (CVPixelBufferRef)copyPicture { return [_video copyDisplayedPixelBuffer]; }

// The media queue owns the observer. Blood sets the queue budget on open or
// decoder fallback and chooses a cadence from the actual runway on each fill.
- (void)configureReserve {
    _frameUS=llround(_frameInterval*1e6);
    int64_t us=ember_reserve_us(_frameUS,_compressed!=NULL);
    _reserve=us>0 ? us/1e6 : .12;
}

- (void)observeFrom:(double)now {
    if (_closed || _failed || _active!=_generation) return;
    double until=_reorderDepth?_decodeUntil:_videoUntil;
    if (_ai>=0 && !_delayEnd) until=fmin(until,_audioUntil);
    int64_t queued=llround(fmin(1,fmax(0,until-now))*1e6);
    int hz=(int)ember_refill_hz(_frameUS,_compressed && !_eof,queued);
    if (hz<=0) hz=30;
    if (_direct) { [_direct refillAtHz:hz]; return; }
    if (_observer && _observerHz==hz) return;
    if (_observer) [_clock removeTimeObserver:_observer];
    _observerHz=hz;
    __weak ReelMedia *weak=self;
    _observer=[_clock addPeriodicTimeObserverForInterval:CMTimeMake(1,hz) queue:_queue
        usingBlock:^(__unused CMTime time){ [weak tick]; }];
}

- (void)primeDecoder {
    size_t bytes=0;
    for (int i=0; i<16 && !_closed && _leadingCount<8 && bytes<256*1024; i++) {
        AVPacket *p=av_packet_alloc();
        if (!p || av_read_frame(_format,p)<0) { av_packet_free(&p); break; }
        if (p->stream_index==_vi) {
            _primed=avcodec_send_packet(_vd,p)>=0;
            // A hardware-capable machine may reject this particular AV1 stream.
            if (!_primed && _vd->codec_id == AV_CODEC_ID_AV1 && _vd->hw_device_ctx) {
                AVCodecContext *software=createDecoder(_format->streams[_vi], NO);
                if (software) {
                    avcodec_free_context(&_vd);
                    _vd=software;
                    _primed=avcodec_send_packet(_vd,p)>=0;
                }
            }
            av_packet_free(&p);
            measure("video packet primed");
            break;
        }
        if ([_audios containsObject:@(p->stream_index)]) {
            bytes+=p->size;
            _leading[_leadingCount++]=p;
        } else av_packet_free(&p);
    }
}

@synthesize onCaptions = _onCaptions;
- (void)setOnCaptions:(void (^)(NSData *))callback {
    _onCaptions=[callback copy];
    [self startCaptions];
}
- (void)startCaptions {
    if (!_ready || !_pendingCaptions.count || !_onCaptions) return;
    NSArray *indices=_pendingCaptions;
    _pendingCaptions=nil;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{ [self readCaptions:indices]; });
}

- (void)sendCues:(NSData *)cues {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self->_closed && self.onCaptions) self.onCaptions(cues);
    });
}

// A separate, low-priority reader can skip picture and sound packets without
// seeking the live playback cursor. Publish partial results as soon as possible.
- (void)readCaptions:(NSArray<NSNumber *> *)indices {
    if (_closed) return;
    AVFormatContext *f = openLocal(_url, &_closed);
    if (!f) return;
    EmberReadCaptions(f,indices,_origin,&_closed,^(NSData *batch){ [self sendCues:batch]; });
    avformat_close_input(&f);
}

- (NSString *)colorDescription {
    return EmberSourceColor(_sourcePrimary,_sourceTransfer);
}

// VideoToolbox output already owns an IOSurface. This conversion path only
// runs for software frames such as VP8 or an unsupported codec profile.
- (CVPixelBufferRef)copyPixels:(AVFrame *)f CF_RETURNS_RETAINED {
    if (f->format == AV_PIX_FMT_VIDEOTOOLBOX) return CVPixelBufferRetain((CVPixelBufferRef)f->data[3]);
    if (f->width <= 0 || f->height <= 0 || f->width > 8192 || f->height > 4320) return NULL;
    // The JPEG aliases have full-range values. Their ordinary planar
    // counterparts avoid an implicit reduction to studio range by swscale.
    int src=f->format;
    switch (src) {
        case AV_PIX_FMT_YUVJ420P: src=AV_PIX_FMT_YUV420P; break;
        case AV_PIX_FMT_YUVJ422P: src=AV_PIX_FMT_YUV422P; break;
        case AV_PIX_FMT_YUVJ444P: src=AV_PIX_FMT_YUV444P; break;
        case AV_PIX_FMT_YUVJ440P: src=AV_PIX_FMT_YUV440P; break;
        case AV_PIX_FMT_YUVJ411P: src=AV_PIX_FMT_YUV411P; break;
    }
    BOOL full = f->color_range == AVCOL_RANGE_JPEG || src!=f->format ||
        (f->color_range==AVCOL_RANGE_UNSPECIFIED && _format->streams[_vi]->codecpar->color_range==AVCOL_RANGE_JPEG);
    BOOL ten = f->format == AV_PIX_FMT_YUV420P10LE || f->format == AV_PIX_FMT_YUV420P12LE ||
               f->format == AV_PIX_FMT_YUV422P10LE || f->format == AV_PIX_FMT_YUV444P10LE ||
               f->format == AV_PIX_FMT_YUV422P12LE || f->format == AV_PIX_FMT_YUV444P12LE ||
               f->format == AV_PIX_FMT_P010LE;
    OSType type = ten ? (full ? kCVPixelFormatType_420YpCbCr10BiPlanarFullRange :
                               kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange) :
                        (full ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange :
                                kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange);
    if (!_pool || _poolWidth != f->width || _poolHeight != f->height || _poolType != type) {
        CVPixelBufferPoolRelease(_pool);
        _pool = NULL;
        _poolWidth = f->width;
        _poolHeight = f->height;
        _poolType = type;
        NSDictionary *attrs = @{ (id)kCVPixelBufferPixelFormatTypeKey:@(type),
            (id)kCVPixelBufferWidthKey:@(_poolWidth), (id)kCVPixelBufferHeightKey:@(_poolHeight),
            (id)kCVPixelBufferIOSurfacePropertiesKey:@{} };
        if (CVPixelBufferPoolCreate(NULL, NULL, (__bridge CFDictionaryRef)attrs, &_pool)) return NULL;
    }
    CVPixelBufferRef pixels = NULL;
    if (CVPixelBufferPoolCreatePixelBuffer(NULL,_pool,&pixels)) return NULL;
    size_t w = f->width, h = f->height, cw = (w+1)/2, ch = (h+1)/2;
    if (CVPixelBufferGetPlaneCount(pixels) != 2 ||
        CVPixelBufferGetWidthOfPlane(pixels,0) < w || CVPixelBufferGetHeightOfPlane(pixels,0) < h ||
        CVPixelBufferGetWidthOfPlane(pixels,1) < cw || CVPixelBufferGetHeightOfPlane(pixels,1) < ch ||
        CVPixelBufferLockBaseAddress(pixels,0)) { CVPixelBufferRelease(pixels); return NULL; }
    uint8_t *planes[4] = { CVPixelBufferGetBaseAddressOfPlane(pixels,0), CVPixelBufferGetBaseAddressOfPlane(pixels,1) };
    int strides[4] = { (int)CVPixelBufferGetBytesPerRowOfPlane(pixels,0), (int)CVPixelBufferGetBytesPerRowOfPlane(pixels,1) };
    BOOL converted = NO;
    if (planes[0] && planes[1] && strides[0] >= f->width*(ten?2:1) && strides[1] >= (int)cw*(ten?4:2)) {
        converted = packPlanar10(f,planes,strides);
        if (!converted) {
            _converter = sws_getCachedContext(_converter,f->width,f->height,src,f->width,f->height,
                                         ten ? AV_PIX_FMT_P010LE : AV_PIX_FMT_NV12,SWS_BILINEAR,NULL,NULL,NULL);
            converted = _converter && sws_scale(_converter,(const uint8_t *const *)f->data,f->linesize,
                                               0,f->height,planes,strides) == f->height;
        }
        #ifdef EMBER_PIXEL_PROBE
        if (converted) inspectPixels(f,pixels);
        #endif
    }
    CVPixelBufferUnlockBaseAddress(pixels,0);
    if (!converted) { CVPixelBufferRelease(pixels); return NULL; }
    return pixels;
}

- (void)picture:(AVFrame *)f at:(double)pts {
    double span = f->duration > 0 ? f->duration * av_q2d(_format->streams[_vi]->time_base) : _frameInterval;
    // Half-open frame intervals. At an exact boundary show the following
    // frame, including when the clock is stopped for single-frame stepping.
    if (pts + span <= _videoTarget + .0005 && pts + span < _length - .001) {
        _lastSkippedPTS=fmax(_lastSkippedPTS,pts);
        return;
    }
    if (!_started) _decoder=f->format==AV_PIX_FMT_VIDEOTOOLBOX ? 2 : 3;
    CVPixelBufferRef pixels=[self copyPixels:f];
    if (pixels) EmberTagPicture(pixels,f,_format->streams[_vi]->codecpar,&_masteringData,&_lightData);
    [self showPixels:pixels pts:pts span:span];
}

- (void)showPixels:(CVPixelBufferRef)pixels pts:(double)pts span:(double)span {
    if (!pixels) { [self fail:@"This video’s pixel format couldn’t be displayed."]; return; }
    if (!_videoDesc || !CMVideoFormatDescriptionMatchesImageBuffer(_videoDesc,pixels)) {
        if (_videoDesc) CFRelease(_videoDesc);
        _videoDesc = NULL;
        CMVideoFormatDescriptionCreateForImageBuffer(NULL,pixels,&_videoDesc);
    }
    CMSampleTimingInfo timing = { stamp(span), stamp(pts), kCMTimeInvalid };
    CMSampleBufferRef sample = NULL;
    if (_videoDesc) CMSampleBufferCreateReadyWithImageBuffer(NULL,pixels,_videoDesc,&timing,&sample);
    CVPixelBufferRelease(pixels);
    if (!sample) { [self fail:@"Unable to display this video frame."]; return; }
    if (!_started) {
        measure("decoded first frame");
        CFArrayRef a = CMSampleBufferGetSampleAttachmentsArray(sample,YES);
        if (a) CFDictionarySetValue((CFMutableDictionaryRef)CFArrayGetValueAtIndex(a,0),
                                    kCMSampleAttachmentKey_DisplayImmediately,kCFBooleanTrue);
        _started = YES;
    }
    [_video enqueueSampleBuffer:sample];
    if (_videoUntil==0) measure("submitted first frame");
    _videoUntil = pts + span;
    CFRelease(sample);
}

// Keep the mixer for surround, mono, HE-AAC, nonstandard frame sizes and
// containers that may carry ADTS. Only accept unambiguous AAC-LC stereo
// AudioSpecificConfigs, optionally with the explicit "no SBR" extension.
static CMAudioFormatDescriptionRef copyAACFormat(const char *container, const AVCodecParameters *p) {
    int n=p->extradata_size, rate=p->sample_rate;
    const uint8_t *asc=p->extradata;
    if ((strncmp(container,"mov,",4) && strncmp(container,"matroska,",9)) ||
        p->codec_id!=AV_CODEC_ID_AAC || p->profile!=AV_PROFILE_AAC_LOW ||
        !asc || n<=0 || !ember_stereo_aac(asc,n,rate,p->ch_layout.nb_channels,p->frame_size)) return NULL;
    AudioStreamBasicDescription asbd={.mSampleRate=rate,.mFormatID=kAudioFormatMPEG4AAC,
        .mFormatFlags=kMPEG4Object_AAC_LC,.mFramesPerPacket=1024,.mChannelsPerFrame=2};
    // Core Audio expects an MPEG-4 ES Descriptor cookie, including the
    // DecoderConfig, DecoderSpecificInfo and SLConfig descriptors.
    uint8_t esds[30]={3,23+n,0,1,0,4,15+n,0x40,0x15,0,0,0,0,0,0,0,0,0,0,0,5,n};
    memcpy(esds+22,asc,n);
    memcpy(esds+22+n,(uint8_t[]){6,1,2},3);
    CMAudioFormatDescriptionRef desc=NULL;
    if (CMAudioFormatDescriptionCreate(NULL,&asbd,0,NULL,25+n,esds,NULL,&desc)) return NULL;
    return desc;
}

- (BOOL)sendAAC {
    if (!_aacCount) return YES;
    if (_closed || _failed || _active!=_generation) return NO;
    CMBlockBufferRef block=NULL;
    if (CMBlockBufferCreateWithMemoryBlock(NULL,_aacData,_aacBytes,kCFAllocatorMalloc,
                                           NULL,0,_aacBytes,0,&block)) return NO;
    _aacData=NULL;
    int count=_aacCount, rate=_aacRate, tail=_aacTail;
    _aacCount=_aacBytes=_aacTail=0;
    CMSampleBufferRef sample=NULL;
    OSStatus result=CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL,block,_aac,count,
        CMTimeMake(llround(_aacTime*rate),rate),_aacPackets,&sample);
    CFRelease(block);
    if (result) return NO;
    // Decode the overlap needed by the first audible packet. Core Media
    // trims priming samples and fractional seeks at the exact sample rate.
    if (tail>0) {
        CFDictionaryRef time=CMTimeCopyAsDictionary(CMTimeMake(tail,rate),NULL);
        CMSetAttachment(sample,kCMSampleBufferAttachmentKey_TrimDurationAtEnd,time,kCMAttachmentMode_ShouldPropagate);
        CFRelease(time);
    }
    if (_aacTime<_target) {
        int trim=(int)fmin(count*1024-tail,round((_target-_aacTime)*rate));
        if (trim>0) {
            CFDictionaryRef time=CMTimeCopyAsDictionary(CMTimeMake(trim,rate),NULL);
            CMSetAttachment(sample,kCMSampleBufferAttachmentKey_TrimDurationAtStart,time,kCMAttachmentMode_ShouldPropagate);
            CFRelease(time);
        }
    }
    #ifdef EMBER_AUDIO_PROBE
    inspectAAC(&_probe,_ai,sample,_target);
    #endif
    #ifdef EMBER_SOUND_TEST
    restoredAAC();
    #endif
    [_audio enqueueSampleBuffer:sample];
    CFRelease(sample);
    return YES;
}

- (int)finalAACPadding:(int64_t)pts duration:(int64_t)duration rate:(int)rate {
    AVStream *s=_format->streams[_ai];
    // A final AAC access unit is still coded as 1024 samples even
    // when the MOV track ends partway through it. Ignore rounded MKV
    // packet durations and never trim an interior edit by accident.
    int tail=0;
    if (s->codecpar->codec_id==AV_CODEC_ID_AAC && s->time_base.num==1 && s->time_base.den==rate && duration>0 &&
        duration<1024 && s->duration>0 && s->start_time!=AV_NOPTS_VALUE &&
        !strncmp(_format->iformat->name,"mov,",4) &&
        pts>=s->start_time && (uint64_t)pts-(uint64_t)s->start_time==(uint64_t)(s->duration-duration))
        tail=1024-(int)duration;
    return tail;
}

- (BOOL)queueAAC:(AVPacket *)p {
    #ifdef EMBER_AUDIO_PROBE
    if (rejectAudioForTest()) return NO;
    #endif
    if (!p->data || p->size<=0 || p->size>8192 || p->pts==AV_NOPTS_VALUE ||
        (p->flags&AV_PKT_FLAG_CORRUPT) || av_packet_get_side_data(p,AV_PKT_DATA_NEW_EXTRADATA,NULL) ||
        av_packet_get_side_data(p,AV_PKT_DATA_PARAM_CHANGE,NULL)) return NO;
    AVStream *s=_format->streams[_ai];
    double pts=p->pts*av_q2d(s->time_base)-_origin;
    if (!isfinite(pts) || fabs(pts)>INT64_MAX/1000000 || s->codecpar->sample_rate!=_aacRate) return NO;
    double span=1024.0/_aacRate;
    if (_haveAAC) {
        if (fabs(pts-_audioUntil)>=.002) return NO;
        pts=_audioUntil; // quantized Matroska timestamps
    }
    // A full negative pre-roll packet marked for discard is common in MP4.
    // A later edit or partial padding needs the general decoder's handling.
    size_t size=0;
    const uint8_t *skip=av_packet_get_side_data(p,AV_PKT_DATA_SKIP_SAMPLES,&size);
    if (skip && (size<8 || memcmp(skip,(uint8_t[]){0,4,0,0,0,0,0,0},8))) return NO;
    if ((skip || p->flags&AV_PKT_FLAG_DISCARD) && pts+span>_target+.000001) return NO;
    int tail=[self finalAACPadding:p->pts duration:p->duration rate:_aacRate];
    _haveAAC=YES;
    _audioUntil=pts+span-(double)tail/_aacRate;
    if (pts+3*span<=_target) return YES;
    if ((_aacCount==24 || _aacBytes+p->size>8192) && ![self sendAAC]) return NO;
    if (!_aacCount) {
        _aacData=malloc(8192);
        if (!_aacData) return NO;
        _aacTime=pts;
    }
    memcpy(_aacData+_aacBytes,p->data,p->size);
    _aacPackets[_aacCount++]=(AudioStreamPacketDescription){_aacBytes,0,p->size};
    _aacBytes+=p->size;
    _aacTail=tail;
    return !tail || [self sendAAC];
}

- (void)retryAudio:(double)now {
    if (_closed || _failed || _active!=_generation) return;
    _declineAAC=YES;
    measure("falling back to PCM");
    [self reset:isfinite(now)?fmax(0,now):_target audio:[_audios indexOfObject:@(_ai)] token:_active];
}

// FFmpeg native masks list the speakers in ascending bit order. The WAVE
// tags preserve that order, including rear before side speakers in 7.1.
// Keep the stereo mix for unknown, custom and height-channel layouts.
static AudioChannelLayoutTag surroundLayout(const AVChannelLayout *layout) {
    if (layout->order!=AV_CHANNEL_ORDER_NATIVE) return 0;
    switch (layout->u.mask) {
        case AV_CH_LAYOUT_5POINT1: return kAudioChannelLayoutTag_WAVE_5_1_A;
        case AV_CH_LAYOUT_5POINT1_BACK: return kAudioChannelLayoutTag_WAVE_5_1_B;
        case AV_CH_LAYOUT_7POINT1: return kAudioChannelLayoutTag_WAVE_7_1;
        default: return 0;
    }
}

- (void)audioNotice:(NSString *)message {
    unsigned token=_active;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_closed || self->_generation!=token) return;
        if (self.onAudioNotice) self.onAudioNotice(message);
    });
}

- (BOOL)configureMixer:(AVFrame *)f layout:(AudioChannelLayoutTag)tag {
    swr_free(&_mixer);
    if (_pcm) CFRelease(_pcm);
    _pcm=NULL;
    AVChannelLayout stereo=AV_CHANNEL_LAYOUT_STEREO;
    AVChannelLayout *output=tag?&f->ch_layout:&stereo;
    int rate=f->sample_rate, channels=output->nb_channels;
    if (swr_alloc_set_opts2(&_mixer,output,AV_SAMPLE_FMT_FLT,rate,&f->ch_layout,
                            f->format,rate,0,NULL)<0 || swr_init(_mixer)<0) return NO;
    AudioChannelLayout layout={.mChannelLayoutTag=tag};
    UInt32 bytes=channels*sizeof(float);
    AudioStreamBasicDescription fmt={.mSampleRate=rate,.mFormatID=kAudioFormatLinearPCM,
        .mFormatFlags=kAudioFormatFlagsNativeFloatPacked,.mBytesPerPacket=bytes,.mFramesPerPacket=1,
        .mBytesPerFrame=bytes,.mChannelsPerFrame=channels,.mBitsPerChannel=32};
    if (CMAudioFormatDescriptionCreate(NULL,&fmt,tag?sizeof(layout):0,tag?&layout:NULL,0,NULL,NULL,&_pcm))
        return NO;
    memset(_filter,0,sizeof(_filter));
    _channels=channels;
    _outputCount=channels;
    return YES;
}

// Coalesce contiguous PCM within one fill. The mixer writes into
// the actual storage handed to Core Media. Flush before gaps or a new format.
- (void)sendAudio {
    if (!_samples) return;
    float *pcm=_batch;
    int n=_samples;
    _batch=NULL; _samples=_capacity=0;
    if (_closed || _failed || _active!=_generation) { free(pcm); return; }
    // Never touch the Core Audio callback. Enabled filters run once per
    // contiguous batch before either PCM renderer takes ownership.
    if (_enhancing)
        ember_enhance(pcm,(size_t)n*_channels,_filter,18,_channels,_inputRate,
                      _tone.flags,_tone.bass,_tone.mid,_tone.treble);
    size_t bytes=(size_t)n*_channels*sizeof(float);
    CMBlockBufferRef block=NULL;
    if (CMBlockBufferCreateWithMemoryBlock(NULL,pcm,bytes,kCFAllocatorMalloc,NULL,0,bytes,0,&block)) {
        free(pcm);
        [self fail:@"Couldn’t prepare the audio buffer."];
        return;
    }
    CMSampleBufferRef sample=NULL;
    if (CMAudioSampleBufferCreateReadyWithPacketDescriptions(NULL,block,_pcm,n,stamp(_batchTime),NULL,&sample))
        [self fail:@"Couldn’t prepare audio for playback."];
    else {
        #ifdef EMBER_AUDIO_PROBE
        inspectAudio(_ai,pcm,_channels*(size_t)n);
        #endif
        #ifdef EMBER_SOUND_TEST
        inspectPCM(sample,_ai,_shift,_target);
        #endif
        [_audio enqueueSampleBuffer:sample];
        CFRelease(sample);
    }
    CFRelease(block);
}

- (void)sound:(AVFrame *)f at:(double)pts {
    int rate = f->sample_rate;
    if (rate <= 0 || f->nb_samples <= 0 || !f->ch_layout.nb_channels) return;
    if (pts + (double)f->nb_samples / rate <= _target) return;
    if (_delayReader && _length>0 && pts>=_length) { _delayEnd=YES; return; }
    if (!_mixer || rate != _inputRate || _audioFormat != f->format ||
        av_channel_layout_compare(&_inputLayout,&f->ch_layout)) {
        [self sendAudio];
        free(_batch);
        _batch=NULL;
        _capacity=0;
        av_channel_layout_uninit(&_inputLayout);
        if (av_channel_layout_copy(&_inputLayout,&f->ch_layout)<0) {
            [self fail:@"Unable to read the audio channel layout."];
            return;
        }
        _inputRate = rate;
        _audioFormat = f->format;
        AudioChannelLayoutTag tag=_wide && !_rejectWide ? surroundLayout(&f->ch_layout) : 0;
        if (![self configureMixer:f layout:tag]) {
            if (!tag || ![self configureMixer:f layout:0]) {
                [self fail:@"Unable to configure audio playback."];
                return;
            }
            _rejectWide=YES;
            [self audioNotice:@"Surround output unavailable. Using stereo."];
        }
    }
    // Preserve continuous output despite Matroska timestamp rounding.
    if (_audioUntil > 0 && fabs(pts-_audioUntil)<.002) pts=_audioUntil;
    if (_samples && (pts!=_audioUntil || _capacity-_samples<f->nb_samples)) [self sendAudio];
    if (_failed) return;
    if (!_batch || _capacity<f->nb_samples) {
        free(_batch);
        _capacity=MAX(f->nb_samples,MIN(16384,rate/4));
        _batch=malloc((size_t)_capacity*_channels*sizeof(float));
        if (!_batch) { [self fail:@"Couldn’t allocate the audio buffer."]; return; }
    }
    float *dst=_batch+_channels*(size_t)_samples;
    uint8_t *out=(uint8_t *)dst;
    int count=swr_convert(_mixer,&out,f->nb_samples,(const uint8_t **)f->extended_data,f->nb_samples);
    if (count<0) { [self fail:@"Audio conversion failed."]; return; }
    if (count==1024 && f->duration>0 && f->duration<1024)
        count-=[self finalAACPadding:f->best_effort_timestamp duration:f->duration rate:rate];
    if (_delayReader && _length>0 && pts+(double)count/rate>=_length) {
        count=(int)fmin(count,fmax(0,round((_length-pts)*rate)));
        _delayEnd=YES;
    }
    int trim=(int)fmin(count,fmax(0,round((_target-pts)*rate)));
    _audioUntil=pts+(double)count/rate;
    if (trim==count) return;
    if (!_samples) _batchTime=pts+(double)trim/rate;
    if (trim) memmove(dst,dst+_channels*(size_t)trim,_channels*sizeof(float)*(size_t)(count-trim));
    _samples+=count-trim;
}

// Feed compressed pictures in decode order. AVFoundation schedules the
// display using each presentation timestamp, including AVC B-pictures.
- (void)prepareCompressed {
    AVCodecParameters *p=_format->streams[_vi]->codecpar;
    _compressed=EmberCopyPlaybackFormat(p);
    if (!_compressed) return;
    _reorderDepth=p->video_delay;
    if (_reorderDepth) measure("reordered path enabled");
    if (p->codec_id==AV_CODEC_ID_VP9) measure("compressed vp9 enabled");
    // Compressed data is short-lived. Reuse page-sized blocks between frames.
    _packetPool=CMMemoryPoolCreate(NULL);
}

- (void)observeVideoErrors {
    __weak ReelMedia *weak=self;
    _decodeFailure=[NSNotificationCenter.defaultCenter addObserverForName:AVSampleBufferVideoRendererDidFailToDecodeNotification
        object:_video queue:nil usingBlock:^(NSNotification *note) {
            ReelMedia *m=weak;
            if (!m) return;
            unsigned token=m->_generation;
            dispatch_async(m->_queue,^{
                if (m->_closed || token!=m->_active || token!=m->_generation || !m->_compressed) return;
                [m retryVideo:CMTimeGetSeconds(m->_clock.currentTime)];
            });
        }];
}

- (void)disableCompressed {
    _reorderDepth=0;
    if (_decodeFailure) [NSNotificationCenter.defaultCenter removeObserver:_decodeFailure];
    _decodeFailure=nil;
    if (_packetPool) { CMMemoryPoolInvalidate(_packetPool); CFRelease(_packetPool); _packetPool=NULL; }
    if (_compressed) { CFRelease(_compressed); _compressed=NULL; }
}

- (void)retryVideo:(double)now {
    // Only one retry. Rewind both tracks to the same instant.
    measure("falling back to general decoder");
    [self disableCompressed];
    _decoder=0;
    [self configureReserve];
    _vd=decoderFor(_format->streams[_vi]);
    if (!_vd) { [self fail:@"Unable to restart the video decoder."]; return; }
    NSInteger track=_ai<0 ? -1 : (NSInteger)[_audios indexOfObject:@(_ai)];
    [self reset:isfinite(now)?fmax(0,now):_target audio:track token:_active];
}

- (BOOL)submitPacket:(AVPacket *)p {
    BOOL first=!isfinite(_lastDTS);
    #ifdef EMBER_AUDIO_PROBE
    if (first && rejectVideoForTest(_target==0)) return NO;
    #endif
    if (p->size<=0 || p->pts==AV_NOPTS_VALUE || p->flags & (AV_PKT_FLAG_DISCARD|AV_PKT_FLAG_CORRUPT) ||
        (first && !(p->flags & AV_PKT_FLAG_KEY)) ||
        av_packet_get_side_data(p,AV_PKT_DATA_NEW_EXTRADATA,NULL)) return NO;
    double tb=av_q2d(_format->streams[_vi]->time_base);
    double pts=p->pts*tb-_origin;
    double span=p->duration>0?p->duration*tb:_frameInterval;
    double dts=pts;
    if (_reorderDepth) {
        // Matroska may only carry PTS. Resolve the decode order in
        // stream units so variable frame durations and rounding survive.
        // Once real DTS arrives, any later gap requires a decoder retry.
        if (p->dts!=AV_NOPTS_VALUE) {
            dts=p->dts*tb-_origin;
            _missingDTS=NO;
        } else if (_missingDTS) {
            int64_t raw=ember_order_time(_order,_reorderDepth,p->pts);
            if (!raw && blood_last_trap_code()) return NO;
            if (raw!=AV_NOPTS_VALUE) dts=raw*tb-_origin;
            else {
                // A seek can land at a CRA before its leading pictures.
                // Allow additional headroom only for this prefix.
                int lead=(_target>0 && _format->streams[_vi]->codecpar->codec_id==AV_CODEC_ID_HEVC) ? 5 : 0;
                dts=first ? pts-fmin(.99,(_reorderDepth+lead)*_frameInterval) : _lastDTS+_frameInterval;
            }
        } else return NO;
        if (dts>pts || pts-dts>1 || pts<-.0005) return NO;
    } else if (p->dts!=AV_NOPTS_VALUE && p->dts!=p->pts) return NO;
    if (!isfinite(dts) || dts<=_lastDTS) return NO;
    _lastDTS=dts;
    _decodeUntil=dts+span;
    BOOL preroll=pts + span <= _videoTarget + .0005 && pts + span < _length - .001;
    if (preroll) _lastSkippedPTS=fmax(_lastSkippedPTS,pts);
    // During preroll there may be no running clock to drain a full queue.
    // Bound work before the first displayed frame even on enormous GOPs.
    size_t size=p->size;
    if (preroll || (_reorderDepth && _target>0 && dts<_target)) {
        _prerollBytes+=size;
        if (++_prerollFrames>120 || _prerollBytes>8*1024*1024) return NO;
    }
    CMSampleTimingInfo timing={stamp(span),stamp(pts),_reorderDepth?stamp(dts):kCMTimeInvalid};
    CMSampleBufferRef sample=EmberCopyVideoSample(p,_compressed,_packetPool,timing);
    if (!sample) return NO;
    // On a reordered seek the first decoded picture past the target may
    // belong later. DisplayImmediately would discard queued references.
    BOOL immediately=!_started && (!_reorderDepth || _target==0 || _retriedEnd);
    if (!(p->flags&AV_PKT_FLAG_KEY) || preroll || immediately) {
        CFArrayRef attrs=CMSampleBufferGetSampleAttachmentsArray(sample,YES);
        if (!attrs) { CFRelease(sample); return NO; }
        CFMutableDictionaryRef d=(CFMutableDictionaryRef)CFArrayGetValueAtIndex(attrs,0);
        if (!(p->flags&AV_PKT_FLAG_KEY)) CFDictionarySetValue(d,kCMSampleAttachmentKey_NotSync,kCFBooleanTrue);
        if (preroll || immediately) CFDictionarySetValue(d,preroll?kCMSampleAttachmentKey_DoNotDisplay:
                                             kCMSampleAttachmentKey_DisplayImmediately,kCFBooleanTrue);
    }
    [_video enqueueSampleBuffer:sample];
    CFRelease(sample);
    if (!preroll) {
        if (!_started) measure("submitted first compressed frame");
        _started=YES;
        // Stop playback at the final presentation end, even if an earlier
        // reference picture has a later PTS than the last B-frame.
        _videoUntil=fmax(_videoUntil,pts+span);
    }
    return YES;
}

- (void)decode:(AVCodecContext *)d packet:(AVPacket *)p {
    if (!d || avcodec_send_packet(d,p) < 0) return;
    [self drain:d];
}

- (void)drain:(AVCodecContext *)d {
    BOOL picture = d == _vd;
    while (_active == _generation && !_failed && avcodec_receive_frame(d,_frame) == 0) {
        int64_t raw = _frame->best_effort_timestamp;
        double pts = (raw == AV_NOPTS_VALUE ? (picture ? _videoUntil : _audioUntil)
                       : raw * av_q2d(d->pkt_timebase) - _origin);
        if (isfinite(pts)) {
            if (picture) [self picture:_frame at:pts];
            else [self sound:_frame at:raw==AV_NOPTS_VALUE ? _audioUntil : pts+_shift];
        }
        av_frame_unref(_frame);
    }
}

// Keep the very first priming packet, including during audio read-ahead.
// Seeking to zero can drop negative timestamps in a file without B-frames.
// If compression already consumed a packet we must instead restart in sync.
- (BOOL)recoverFirstAAC:(AVPacket *)packet {
    if (_haveAAC) return NO;
    _declineAAC=YES;
    CFRelease(_aac);
    _aac=NULL;
    _ad=decoderFor(_format->streams[_ai]);
    if (!_ad) [self fail:@"Unable to open the selected audio track."];
    else [self decode:_ad packet:packet];
    return YES;
}

// For a nonzero offset only, position an independent audio reader on the
// source timeline. A negative correction can then cross several video GOPs
// without filling the video queue. Seek and trim in media time at all rates.
- (BOOL)positionSound:(int)stream {
    BOOL first=!_delayReader;
    if (first) {
        _delayReader=openLocal(_url,&_closed);
        if (!_delayReader) return NO;
        // MOV and Matroska already identify each stream in their headers.
        // Do not probe and decode the opening video a second time.
        const char *name=_delayReader->iformat->name;
        if (strncmp(name,"mov,",4) && strncmp(name,"matroska,",9) &&
            avformat_find_stream_info(_delayReader,NULL)<0) return NO;
    }
    if ((unsigned)stream>=_delayReader->nb_streams) return NO;
    AVStream *s=_delayReader->streams[stream], *original=_format->streams[stream];
    if (s->codecpar->codec_id!=original->codecpar->codec_id ||
        av_cmp_q(s->time_base,original->time_base)) return NO;
    for (unsigned i=0;i<_delayReader->nb_streams;i++)
        _delayReader->streams[i]->discard=i==(unsigned)stream ? AVDISCARD_DEFAULT : AVDISCARD_ALL;
    if (_length>0 && _target-_shift>=_length) { _delayEnd=YES; return YES; }
    int64_t us=ember_audio_anchor_us(llround(fmin(_target,31536000)*1e6),llround(_shift*1e6));
    if (first && !us) return YES;
    int64_t pos=us+llround(_origin*AV_TIME_BASE);
    // Include preroll earlier than the first visible frame when rewinding.
    if (!us) pos-=AV_TIME_BASE;
    int64_t ts=av_rescale_q(pos,AV_TIME_BASE_Q,s->time_base);
    return av_seek_frame(_delayReader,stream,ts,AVSEEK_FLAG_BACKWARD)>=0 ||
           av_seek_frame(_delayReader,-1,pos,AVSEEK_FLAG_BACKWARD)>=0;
}

- (void)clearDelay {
    avformat_close_input(&_delayReader);
    _shift=0;
    _delayEnd=NO;
    unsigned token=_active;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_closed || self->_generation!=token) return;
        self->_audioDelay=0;
        if (self.onAudioNotice) self.onAudioNotice(@"Couldn’t adjust this soundtrack. Reset audio timing.");
    });
}

- (BOOL)fillShiftedSound:(double)until {
    for (int i=0; i<512 && !_closed && !_failed && _active==_generation &&
            !_delayEnd && _audioUntil<until && _audio.readyForMoreMediaData; ++i) {
        int status=av_read_frame(_delayReader,_packet);
        if (status==AVERROR(EAGAIN)) break;
        if (status<0) {
            if (status!=AVERROR_EOF) return NO;
            [self decode:_ad packet:NULL];
            _delayEnd=YES;
            break;
        }
        if (_packet->stream_index==_ai) [self decode:_ad packet:_packet];
        av_packet_unref(_packet);
    }
    return YES;
}

// Find audio beyond a page of video without decoding all its pictures.
// Hold at most 64 packets. Check the 4 MiB threshold before each read.
- (BOOL)fillAudio:(double)until {
    for (int i=0; i<256 && !_closed && !_failed && _active==_generation &&
            _held.count<EmberQueueLimit && _held.bytes<4*1024*1024 && _audioUntil<until &&
            _audio.readyForMoreMediaData; ++i) {
        if (av_read_frame(_format,_packet)<0) break;
        if (_packet->stream_index==_vi) {
            if (!EmberHoldPacket(&_held,_packet)) {
                av_packet_unref(_packet);
                [self fail:@"Not enough memory for playback."];
                break;
            }
        } else {
            if (_packet->stream_index==_ai) {
                if (!_aac) [self decode:_ad packet:_packet];
                else if (![self queueAAC:_packet] && ![self recoverFirstAAC:_packet]) {
                    av_packet_unref(_packet);
                    return NO;
                }
            }
            av_packet_unref(_packet);
        }
    }
    return YES;
}

- (void)pump:(double)now {
    if (_video.status == AVQueuedSampleBufferRenderingStatusFailed) {
        if (_compressed) { [self retryVideo:now]; return; }
        [self fail:_video.error.localizedDescription ?: @"Video playback failed."];
        return;
    }
    if (_audio.status == AVQueuedSampleBufferRenderingStatusFailed) {
        if (_aac) { [self retryAudio:now]; return; }
        if (_channels>2 && !_rejectWide && _ai>=0) {
            _rejectWide=YES;
            [self audioNotice:@"Surround output unavailable. Using stereo."];
            [self reset:now audio:[_audios indexOfObject:@(_ai)] token:_active];
            return;
        }
        [self fail:_audio.error.localizedDescription ?: @"Audio playback failed."];
        return;
    }
    // Keep a little more compressed data in reserve. Limit the raw path to a
    // few live surfaces and honor backpressure from either renderer.
    // Avoid extra work before the first picture and on every scrub.
    double ahead = _started ? _reserve : fmin(.36,_reserve);
    while (!_eof && !_closed && !_failed && _active == _generation) {
        // The first non-preroll picture can be a *future* reference. A
        // paused clock will not tick to request the missing B-pictures.
        // Finish this bounded decode prefix before obeying backpressure.
        if (_started && (!_reorderDepth || _lastDTS>=_target || _target==0)) {
            // A future reference frame can be decoded before nearer pictures.
            double queued=_reorderDepth?_decodeUntil:_videoUntil;
            if (queued >= now + ahead) break;
            if (!_video.readyForMoreMediaData || (_ai>=0 && !_delayReader && !_held.count &&
                !_audio.readyForMoreMediaData)) break;
        }
        int status=EmberReadPacket(&_held,_format,_packet);
        if (status < 0) {
            if (status == AVERROR(EAGAIN)) break;
            int io=_format->pb ? _format->pb->error : 0;
            if (status==AVERROR(EIO) || status==AVERROR(ENXIO) || status==AVERROR(ENODEV) ||
                (io<0 && io!=AVERROR_EOF && io!=AVERROR(EAGAIN))) {
                if (!_closed && _active==_generation) [self fail:@"Can’t read this video. Check the drive or reconnect it."];
                return;
            }
            _eof = YES;
            [self decode:_vd packet:NULL];
            if (!_delayReader) [self decode:_ad packet:NULL];
            // Audio and container rounding can outlast the last picture.
            // Retry once at its observed presentation time. Keep the clock
            // and audio trims at the user's actual target.
            if (!_started && !_retriedEnd && _target>0 && isfinite(_lastSkippedPTS) &&
                _lastSkippedPTS>=0 && _lastSkippedPTS<_target) {
                _retriedEnd=YES;
                _videoTarget=_lastSkippedPTS;
                NSInteger track=_ai<0 ? -1 : (NSInteger)[_audios indexOfObject:@(_ai)];
                [self reset:_target audio:track token:_active anchor:_videoTarget];
                return;
            }
            if (!_started && _active == _generation && !_closed && _target == 0)
                [self fail:@"Unable to decode video frames from this file."];
            break;
        }
        if (_packet->stream_index==_vi && _checkSync) {
            _checkSync=NO;
            AVStream *v=_format->streams[_vi];
            // A sync packet can be indexed by decode time, even when
            // pictures immediately BEFORE its PTS need earlier references.
            if ((_packet->flags&AV_PKT_FLAG_KEY) && _packet->pts!=AV_NOPTS_VALUE &&
                _packet->pts*av_q2d(v->time_base)-_origin>_target+.0005) {
                double dts=_packet->dts==AV_NOPTS_VALUE ? _target-1 :
                    _packet->dts*av_q2d(v->time_base)-_origin;
                double anchor=fmax(0,fmin(_target,dts)-_frameInterval);
                av_packet_unref(_packet);
                NSInteger track=_ai<0?-1:(NSInteger)[_audios indexOfObject:@(_ai)];
                [self reset:_target audio:track token:_active anchor:anchor];
                return;
            }
        }
        if (_packet->stream_index == _vi && _compressed) {
            if (![self submitPacket:_packet]) {
                av_packet_unref(_packet);
                [self retryVideo:now];
                return;
            }
        } else if (_packet->stream_index == _vi) [self decode:_vd packet:_packet];
        else if (_packet->stream_index == _ai && !_delayReader) {
            if (!_aac) [self decode:_ad packet:_packet];
            else if (![self queueAAC:_packet] && ![self recoverFirstAAC:_packet]) {
                av_packet_unref(_packet);
                [self retryAudio:now];
                return;
            }
        }
        av_packet_unref(_packet);
    }
    // References can arrive before pictures with earlier presentation
    // times. submitPacket requires increasing DTS and PTS >= DTS, so the
    // latest DTS is a safe lower bound for every subsequent picture.
    // Advance that bound once per batch. A seek flushes the promise.
    if (_reorderDepth && isfinite(_lastDTS))
        [_video expectMinimumUpcomingSampleBufferPresentationTime:stamp(_lastDTS)];
    // A VFR still may last seconds despite a high nominal frame rate.
    // Read sound independently while holding a bounded video prefix.
    double runway=_sparse ? .24 : ahead;
    if (_delayReader) {
        if (![self fillShiftedSound:now+runway]) {
            [self clearDelay];
            [self reset:now audio:[_audios indexOfObject:@(_ai)] token:_active];
            return;
        }
    } else if (_ai>=0 && !_eof && _audioUntil<now+runway/2 &&
        ![self fillAudio:now+runway]) { [self retryAudio:now]; return; }
    if (_aac) {
        if (![self sendAAC]) { [self retryAudio:now]; return; }
    } else [self sendAudio];
    [self observeFrom:now];
}

- (void)tick {
    if (_closed || _failed || !_active || _active != _generation || _sentEnd) return;
    double t = CMTimeGetSeconds(_clock.currentTime);
    if (!isfinite(t)) return;
    [self pump:t];
    if (_eof && _clock.rate > 0 && t >= fmax(_videoUntil,_audioUntil) && _active == _generation) {
        _clock.rate = 0;
        _sentEnd = YES;
        unsigned token = _active;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_closed || self->_generation != token) return;
            self->_ended = YES;
            self->_playing = NO;
            if (self.onEnd) self.onEnd();
        });
    }
}

// MPEG transport and program stream seeks can hit delta pictures. Find a key at or
// before the requested PTS, then let the caller rewind both tracks to its
// decode timestamp. Bound the scan and stop immediately on a newer seek.
- (int64_t)mpegStart:(double)seconds {
    AVRational tb=_format->streams[_vi]->time_base;
    double target=seconds+_origin;
    for (int back=2; back<=16 && !_closed && _active==_generation; back*=2) {
        // The first DTS can precede the file's advertised presentation start.
        if (seconds<=back) return av_rescale_q((int64_t)floor(fmin(0,_origin-1)*AV_TIME_BASE),AV_TIME_BASE_Q,tb);
        int64_t ts=av_rescale_q((int64_t)floor((target-back)*AV_TIME_BASE),AV_TIME_BASE_Q,tb);
        if (back==16) return ts;
        if (av_seek_frame(_format,_vi,ts,AVSEEK_FLAG_BACKWARD)<0) continue;
        for (int i=0; i<2048 && !_closed && _active==_generation; ++i) {
            if (av_read_frame(_format,_packet)<0) break;
            BOOL picture=_packet->stream_index==_vi;
            BOOL key=picture && (_packet->flags&AV_PKT_FLAG_KEY);
            int64_t pts=_packet->pts, dts=_packet->dts;
            av_packet_unref(_packet);
            if (!picture || dts==AV_NOPTS_VALUE) continue;
            if (key && pts!=AV_NOPTS_VALUE && pts*av_q2d(tb)<=target+.0005) return dts;
            if (dts*av_q2d(tb)>target) break;
        }
    }
    return 0;
}

- (void)reset:(double)seconds audio:(NSInteger)track token:(unsigned)token {
    if (_closed || _failed || token != _generation) return;
    _retriedEnd=NO;
    _videoTarget=seconds;
    [self reset:seconds audio:track token:token anchor:seconds];
}

- (void)reset:(double)seconds audio:(NSInteger)track token:(unsigned)token anchor:(double)anchor {
    if (_closed || _failed || token != _generation) return;
    BOOL first = !_active;
    if (!first || seconds>0) EmberClearPackets(&_held);
    _samples=0;
    free(_aacData);
    _aacData=NULL;
    _aacBytes=_aacCount=_aacTail=0;
    _haveAAC=NO;
    #ifdef EMBER_AUDIO_PROBE
    closeAACProbe(&_probe);
    #endif
    _prerollFrames=0;
    _prerollBytes=0;
    _lastDTS=-INFINITY;
    for (int i=0;i<_reorderDepth;i++) _order[i]=AV_NOPTS_VALUE;
    _missingDTS=!strcmp(_format->iformat->name,"matroska,webm");
    _decodeUntil=0;
    _active = token;
    _target = seconds;
    _lastSkippedPTS=-INFINITY;
    _videoUntil = _audioUntil = 0;
    _eof = _sentEnd = _started = NO;
    BOOL wasDirect=_direct!=nil;
    [self chooseRoute:nil];
    wasDirect=wasDirect && !_direct;
    [_clock setRate:0 time:stamp(seconds)];
    measure("clock positioned");
    if (!first) {
        [_video flush];
        [_audio flush];
    }
    if (!_reorderDepth) [_video expectMonotonicallyIncreasingUpcomingSampleBufferPresentationTimes];
    int ai = track >= 0 ? _audios[track].intValue : -1;
    _delayEnd=NO;
    BOOL wasShifted=_delayReader!=NULL;
    if (!_shift || ai<0) {
        if (_delayReader) avformat_close_input(&_delayReader);
    }
    else if (![self positionSound:ai]) [self clearDelay];
    BOOL changed=wasShifted!=(_delayReader!=NULL) || _enhancing!=hasTone(_tone);
    _enhancing=hasTone(_tone);
    if (_enhancing) memset(_filter,0,sizeof(_filter));
    if (ai!=_ai) _rejectWide=NO;
    _outputCount=ai<0 ? 0 : 2;
    if (ai != _ai || changed || (_aac && (_declineAAC || !_compressed || _direct)) || (!_aac && _ad && !_direct && wasDirect)) {
        if (_aac) { CFRelease(_aac); _aac=NULL; }
        avcodec_free_context(&_ad);
        _ai = ai;
        if (_ai >= 0) {
            AVStream *stream=_format->streams[_ai];
            if (_compressed && !_declineAAC && !_delayReader && !_direct && !_enhancing)
                _aac=copyAACFormat(_format->iformat->name,stream->codecpar);
            if (_aac) _aacRate=stream->codecpar->sample_rate;
            else {
                _ad = decoderFor(stream);
                if (!_ad) { [self fail:@"Unable to open the selected audio track."]; return; }
            }
        }
    }
    AVCodecParameters *params=_format->streams[_vi]->codecpar;
    _checkSync=seconds>0 && seconds==anchor && params->video_delay>0 &&
        (params->codec_id==AV_CODEC_ID_HEVC || params->codec_id==AV_CODEC_ID_H264);
    if (!first || seconds > 0) {
        double start = anchor + _origin;
        int64_t ts = av_rescale_q((int64_t)floor(start*AV_TIME_BASE), AV_TIME_BASE_Q, _format->streams[_vi]->time_base);
        const char *name=_format->iformat->name;
        if (!strcmp(name,"mpegts") || !strcmp(name,"mpeg")) ts=[self mpegStart:seconds];
        if (_closed || _active!=_generation) return;
        if (av_seek_frame(_format,_vi,ts,AVSEEK_FLAG_BACKWARD) < 0 &&
            av_seek_frame(_format,-1,0,AVSEEK_FLAG_BACKWARD) < 0) {
            [self fail:@"Unable to seek in this file."];
            return;
        }
        if (_vd) avcodec_flush_buffers(_vd);
        if (_ad) avcodec_flush_buffers(_ad);
        swr_free(&_mixer);
    }
    measure("buffering");
    if (first) {
        for (unsigned i=0; i<_leadingCount; ++i) {
            if (seconds==0 && !_delayReader && _leading[i]->stream_index==_ai) [self decode:_ad packet:_leading[i]];
            av_packet_free(&_leading[i]);
        }
        _leadingCount=0;
        if (_primed && seconds==0) [self drain:_vd];
        #ifdef EMBER_AUDIO_PROBE
        // Force a rejected priming packet through the read-ahead path.
        // Fail if it never reached that path, even if normal playback works.
        if (getenv("EMBER_REJECT_FIRST_AHEAD") &&
            (!_aac || _held.count || ![self fillAudio:.12] || !_ad || _aac)) {
            [self fail:@"Audio read-ahead recovery was not exercised."];
            return;
        }
        #endif
    }
    [self pump:seconds];
    measure("buffered");
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_closed || self->_error || self->_generation != token) return;
        self->_waiting = NO;
        if (self->_playing) self->_clock.rate = self->_speed;
    });
}

- (void)seek:(double)seconds {
    if (_closed || _error || !isfinite(seconds)) return;
    _pending = fmax(0, _duration > 0 ? fmin(seconds, _duration) : seconds);
    _ended = NO;
    _waiting = YES;
    if (!_ready) return;
    _clock.rate = 0;
    double t = _pending;
    NSInteger index = _audioIndex;
    double shift=_audioDelay;
    BOOL wide=_surroundEnabled && [self mayUseSurround];
    float speed=_speed;
    EmberTone tone=_requestedTone;
    unsigned token = ++_generation;
    dispatch_async(_queue, ^{
        if (self->_closed || token!=self->_generation) return;
        self->_shift=shift;
        if (self->_wide!=wide) self->_rejectWide=NO;
        self->_wide=wide;
        self->_routeSpeed=speed;
        self->_tone=tone;
        [self reset:t audio:index token:token];
    });
}

- (double)time {
    if (_waiting || !_ready) return _pending;
    if (_ended && _duration > 0) return _duration;
    double now = CMTimeGetSeconds(_clock.currentTime);
    return isfinite(now) ? fmax(0,now) : 0;
}

- (void)play {
    if (_closed || _error) return;
    if (_ended) [self seek:0];
    _playing = YES;
    if (_ready && !_waiting) _clock.rate = _speed;
}
- (void)pause { _playing = NO; if (_ready) _clock.rate = 0; }

- (void)setAudioIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)_audioTracks.count || index == _audioIndex) return;
    _audioIndex = index;
    [self seek:self.time];
}
- (NSString *)decoderLabel {
    switch (atomic_load(&_decoder)) {
        case 1: return @"AVFoundation";
        case 2: return @"VideoToolbox";
        case 3: return @"Software";
        default: return @"Preparing";
    }
}

- (void)setDialogueBoost:(BOOL)boost normalize:(BOOL)normalize
                    bass:(NSInteger)bass mid:(NSInteger)mid treble:(NSInteger)treble {
    EmberTone tone={ (boost?1:0)|(normalize?2:0), MIN(12,MAX(-12,bass)),
                     MIN(12,MAX(-12,mid)), MIN(12,MAX(-12,treble)) };
    if (memcmp(&_requestedTone,&tone,sizeof(tone))==0) return;
    _requestedTone=tone;
    // Flush queued samples to apply the new gain at the current position.
    if (_ready && _audioIndex>=0 && !_ended) [self seek:self.time];
}

- (NSInteger)audioChannels { return atomic_load(&_outputCount); }
- (BOOL)mayUseSurround {
    if (_audioIndex<0) return NO;
    NSInteger n=[_audioDetails[_audioIndex][@"channels"] integerValue];
    return n<=0 || n>2 || self.audioChannels>2;
}
- (void)setAudioDelay:(double)offset {
    if (!isfinite(offset)) return;
    double value=round(fmin(5,fmax(-5,offset))*1000)/1000;
    if (value==_audioDelay) return;
    _audioDelay=value;
    if (_ready && _audioIndex>=0 && !_ended) [self seek:self.time];
}
- (void)setSurroundEnabled:(BOOL)enabled {
    if (_surroundEnabled==enabled) return;
    _surroundEnabled=enabled;
    if (_ready && [self mayUseSurround] && !_ended) [self seek:self.time];
}
- (void)setSpeed:(float)rate {
    if (isfinite(rate) && rate > 0 && _speed != rate) {
        BOOL reroute=_ready && !_ended && (rate==1)!=(_speed==1);
        _speed = rate;
        if (reroute) { [self seek:self.time]; return; }
        if (_playing && _ready && !_waiting) _clock.rate = _speed;
    }
}
- (void)setVolume:(float)value {
    _volume = fmin(1, fmax(0, value));
    if (_ready) _audio.volume = _volume;
}
- (void)close {
    if (atomic_exchange(&_closed,true)) return;
    if (_seed) _seed->cancelled=true;
    _onAudioNotice=nil;
    ++_generation;
    [self pause];
    if (!_ready) { _onReady=nil; _onCaptions=nil; _onEnd=nil; _onError=nil; return; }
    _onReady = _onEnd = nil;
    _onCaptions = nil;
    _onError = nil;
    dispatch_async(_queue, ^{
        [self->_direct close];
        if (self->_observer) {
            [self->_clock removeTimeObserver:self->_observer];
            self->_observer=nil;
        }
        [self->_video flushWithRemovalOfDisplayedImage:YES completionHandler:nil];
        [self->_audio flush];
    });
}
- (void)dealloc {
    for (unsigned i=0; i<_leadingCount; ++i) av_packet_free(&_leading[i]);
    if (_observer) [_clock removeTimeObserver:_observer];
    EmberClearPackets(&_held);
    av_frame_free(&_frame);
    av_packet_free(&_packet);
    avcodec_free_context(&_ad);
    avcodec_free_context(&_vd);
    avformat_close_input(&_delayReader);
    avformat_close_input(&_format);
    free(_batch);
    free(_aacData);
    if (_aac) CFRelease(_aac);
    #ifdef EMBER_AUDIO_PROBE
    closeAACProbe(&_probe);
    #endif
    if (_pcm) CFRelease(_pcm);
    if (_videoDesc) CFRelease(_videoDesc);
    [self disableCompressed];
    if (_pool) CVPixelBufferPoolRelease(_pool);
    av_channel_layout_uninit(&_inputLayout);
    swr_free(&_mixer);
    sws_freeContext(_converter);
}
@end
