#import "EmberThumb.h"
#import "VideoPackets.h"
#import <libavformat/avformat.h>
#import <libavcodec/avcodec.h>
#import <libswscale/swscale.h>
#import <stdatomic.h>

@implementation EmberThumb {
    NSURL *_url;
    dispatch_queue_t _queue;
    dispatch_source_t _idle;
    atomic_uint _generation;
    AVFormatContext *_reader;
    AVCodecContext *_decoder;
    CMVideoFormatDescriptionRef _format;
    VTDecompressionSessionRef _video;
    VTPixelTransferSessionRef _transfer;
    struct SwsContext *_scale;
    int _track;
    NSCache *_cache;
    // Only the serial preview queue reads these. The cache owns the image.
    __weak NSImage *_lastStill;
    int64_t _lastPos, _lastPTS;
    atomic_bool _stopped;
}
- (instancetype)initWithURL:(NSURL *)url {
    if ((self = [super init])) {
        _url = url;
        _queue = dispatch_queue_create("ember.preview",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
        _cache = [NSCache new];
        _cache.countLimit = 18;
    }
    return self;
}
static int stopPreview(void *data) { return atomic_load((atomic_bool *)data); }
- (void)releaseHardware {
    if (_video) { VTDecompressionSessionInvalidate(_video); CFRelease(_video); _video=NULL; }
    if (_transfer) { CFRelease(_transfer); _transfer=NULL; }
    if (_format) { CFRelease(_format); _format=NULL; }
}
- (void)releaseDecoder {
    [self releaseHardware];
    sws_freeContext(_scale);
    _scale=NULL;
    avcodec_free_context(&_decoder);
    avformat_close_input(&_reader);
}
- (BOOL)openReader:(BOOL)probe {
    _reader = avformat_alloc_context();
    if (!_reader) return NO;
    _reader->interrupt_callback = (AVIOInterruptCB){ stopPreview, &_stopped };
    AVDictionary *opt = NULL;
    av_dict_set(&opt,"protocol_whitelist","file",0);
    int result = avformat_open_input(&_reader, _url.fileSystemRepresentation, NULL, &opt);
    av_dict_free(&opt);
    if (result < 0) return NO;
    bool light=false;
    EmberPacketQueue prefix={0};
    result=probe ? EmberInspectStreams(_reader,&prefix,&light) : avformat_find_stream_info(_reader,NULL);
    // Every preview performs a fresh seek, including the first one.
    EmberClearPackets(&prefix);
    if (result >= 0) return YES;
    avformat_close_input(&_reader);
    return light && !_stopped && [self openReader:NO];
}
- (BOOL)prepare {
    // Keep small stills, but relinquish the full-resolution decoder
    // between bursts of scrubbing. Both the timer and reads use _queue.
    if (!_idle) {
        _idle=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,_queue);
        __weak EmberThumb *weak=self;
        dispatch_source_set_event_handler(_idle,^{ [weak releaseDecoder]; });
        dispatch_activate(_idle);
    }
    dispatch_source_set_timer(_idle,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),
                              DISPATCH_TIME_FOREVER,200*NSEC_PER_MSEC);
    if (_reader) return _video || _decoder;
    if (![self openReader:YES]) return NO;
    _track = av_find_best_stream(_reader,AVMEDIA_TYPE_VIDEO,-1,-1,NULL,0);
    if (_track < 0) return NO;
    // Each decode asks for just the sync picture. With temporal processing
    // disabled, even a stream containing B-pictures can return it immediately.
    // On small reordered clips the CPU returns the first still much
    // sooner than a fresh hardware session. Large frames favor hardware.
    AVCodecParameters *p=_reader->streams[_track]->codecpar;
    if ((!p->video_delay && p->codec_id!=AV_CODEC_ID_VP9) || (int64_t)p->width*p->height>1920*1080)
        _format=EmberCopyPlaybackFormat(p);
    if (_format) {
        NSDictionary *spec=@{(id)kVTVideoDecoderSpecification_RequireHardwareAcceleratedVideoDecoder:@YES};
        if (!VTDecompressionSessionCreate(NULL,_format,(__bridge CFDictionaryRef)spec,NULL,NULL,&_video)
            && !VTPixelTransferSessionCreate(NULL,&_transfer)) return YES;
        [self releaseHardware];
    }
    return [self prepareSoftware];
}
- (BOOL)prepareSoftware {
    AVCodecParameters *params = _reader->streams[_track]->codecpar;
    const AVCodec *codec = params->codec_id==AV_CODEC_ID_AV1 ?
        avcodec_find_decoder_by_name("libdav1d") : avcodec_find_decoder(params->codec_id);
    if (!codec || !(_decoder = avcodec_alloc_context3(codec))) return NO;
    _decoder->thread_count = 1;
    _decoder->skip_frame = AVDISCARD_NONKEY;
    _decoder->max_pixels = 8192LL*4320;
    if (avcodec_parameters_to_context(_decoder,params)<0 || avcodec_open2(_decoder,codec,NULL)<0) {
        avcodec_free_context(&_decoder);
        return NO;
    }
    return YES;
}
// Transfer just one sync picture to a small surface. Neither the cache nor
// NSImage should retain the original full-size movie frame.
- (NSImage *)previewPacket:(AVPacket *)packet {
    if (packet->flags & (AV_PKT_FLAG_DISCARD|AV_PKT_FLAG_CORRUPT) ||
        av_packet_get_side_data(packet,AV_PKT_DATA_NEW_EXTRADATA,NULL)) return nil;
    CMSampleTimingInfo timing={kCMTimeInvalid,kCMTimeZero,kCMTimeInvalid};
    CMSampleBufferRef sample=EmberCopyVideoSample(packet,_format,NULL,timing);
    if (!sample) return nil;
    __block CVPixelBufferRef picture=NULL;
    OSStatus rc=VTDecompressionSessionDecodeFrameWithOutputHandler(_video,sample,0,NULL,
        ^(OSStatus status,VTDecodeInfoFlags flags,CVImageBufferRef image,CMTime pts,CMTime duration) {
            if (!status && image) picture=CVPixelBufferRetain(image);
        });
    CFRelease(sample);
    if (!picture) return nil;
    size_t w=CVPixelBufferGetWidth(picture), h=CVPixelBufferGetHeight(picture);
    double scale=fmin(320./w,180./h);
    CVPixelBufferRef small=NULL;
    CGImageRef still=NULL;
    NSDictionary *attrs=@{(id)kCVPixelBufferIOSurfacePropertiesKey:@{}};
    if (!rc && !CVPixelBufferCreate(NULL,MAX(1,(size_t)(w*scale)),MAX(1,(size_t)(h*scale)),
                                kCVPixelFormatType_32BGRA,(__bridge CFDictionaryRef)attrs,&small) &&
        !VTPixelTransferSessionTransferImage(_transfer,picture,small))
        VTCreateCGImageFromCVPixelBuffer(small,NULL,&still);
    CVPixelBufferRelease(small);
    CVPixelBufferRelease(picture);
    if (!still) return nil;
    NSImage *result=[[NSImage alloc] initWithCGImage:still size:NSZeroSize];
    CGImageRelease(still);
    return result;
}
- (NSImage *)frame:(double)t token:(unsigned)token {
    if (![self prepare]) return nil;
    AVRational scale = _reader->streams[_track]->time_base;
    double origin = _reader->start_time == AV_NOPTS_VALUE ? 0 : _reader->start_time/(double)AV_TIME_BASE;
    if (av_seek_frame(_reader,_track,(int64_t)((t+origin)/av_q2d(scale)),AVSEEK_FLAG_BACKWARD)<0) return nil;
    AVPacket *p=av_packet_alloc();
    AVFrame *f=NULL;
    NSImage *image=nil;
    for (int attempts=0;p && attempts<300 && _generation==token && av_read_frame(_reader,p)>=0;attempts++) {
        if (p->stream_index==_track && (p->flags&AV_PKT_FLAG_KEY)) {
            // Adjacent hover positions often resolve to the same keyframe.
            // Match the actual packet, without assuming a fixed key interval.
            if (p->pos>=0 && p->pts!=AV_NOPTS_VALUE && p->pos==_lastPos && p->pts==_lastPTS) {
                image=_lastStill;
                if (image) break;
            }
            if (_video) {
                image=[self previewPacket:p];
                if (!image) {
                    [self releaseHardware];
                    if (![self prepareSoftware]) break;
                }
            }
            if (!image) {
                if (!f && !(f=av_frame_alloc())) break;
                avcodec_flush_buffers(_decoder);
                if (avcodec_send_packet(_decoder,p)<0) { av_packet_unref(p); continue; }
                avcodec_send_packet(_decoder,NULL);
                if (avcodec_receive_frame(_decoder,f)>=0 && f->width>0 && f->height>0) {
                    double zoom=fmin(320.0/f->width,180.0/f->height);
                    int width=MAX(1,(int)(f->width*zoom)),height=MAX(1,(int)(f->height*zoom));
                    NSBitmapImageRep *bitmap=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:width pixelsHigh:height bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:width*4 bitsPerPixel:32];
                    _scale=sws_getCachedContext(_scale,f->width,f->height,f->format,width,height,AV_PIX_FMT_RGBA,SWS_FAST_BILINEAR,NULL,NULL,NULL);
                    uint8_t *pixels[4]={bitmap.bitmapData};
                    int stride[4]={(int)bitmap.bytesPerRow};
                    if (_scale && bitmap && sws_scale(_scale,(const uint8_t *const *)f->data,f->linesize,0,f->height,pixels,stride)==height)
                        image=[[NSImage alloc] initWithCGImage:bitmap.CGImage size:NSZeroSize];
                }
            }
            if (image) {
                _lastStill=image;
                _lastPos=p->pos;
                _lastPTS=p->pts;
            }
            break;
        }
        av_packet_unref(p);
    }
    av_packet_free(&p);
    av_frame_free(&f);
    return image;
}
- (void)request:(double)t completion:(void (^)(NSImage *))done {
    if (_stopped || !isfinite(t) || t<0) return;
    unsigned token=++_generation;
    NSNumber *key=@(floor(t*2));
    NSImage *cached=[_cache objectForKey:key];
    if (cached) { done(cached); return; }
    dispatch_async(_queue,^{
        @autoreleasepool {
            if (self->_generation != token) return;
            NSImage *im=[self->_cache objectForKey:key] ?: [self frame:t token:token];
            if (im) [self->_cache setObject:im forKey:key];
            dispatch_async(dispatch_get_main_queue(),^{ if (self->_generation==token) done(im); });
        }
    });
}
- (void)enqueue:(double)t visible:(BOOL (^)(void))visible completion:(void (^)(NSImage *))done {
    if (_stopped || !isfinite(t) || t<0) return;
    NSNumber *key=@(floor(t*2));
    NSImage *cached=[_cache objectForKey:key];
    if (cached) { done(cached);return; }
    unsigned token=_generation;
    dispatch_async(_queue,^{
        @autoreleasepool {
            if (token!=self->_generation) return;
            __block BOOL showing=NO;
            dispatch_sync(dispatch_get_main_queue(),^{ showing=visible(); });
            if (!showing || token!=self->_generation) return;
            NSImage *im=[self->_cache objectForKey:key] ?: [self frame:t token:token];
            if (!im) return;
            [self->_cache setObject:im forKey:key];
            dispatch_async(dispatch_get_main_queue(),^{ if (self->_generation==token && visible()) done(im); });
        }
    });
}
- (void)close { _stopped=true; ++_generation; [_cache removeAllObjects]; }
- (void)dealloc {
    if (_idle) dispatch_source_cancel(_idle);
    [self releaseDecoder];
}
@end
