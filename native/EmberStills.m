#import "EmberStills.h"
#import "ember.h"
#import <Cocoa/Cocoa.h>
#import <libavformat/avformat.h>
#import <libavcodec/avcodec.h>
#import <libswscale/swscale.h>

// Use a separate video-only reader. A keyframe-only thumbnail can land
// before the In mark, and a short sequence can share one keyframe.
@interface SheetReader : NSObject
- (instancetype)initWithURL:(NSURL *)source;
- (CIImage *)imageAt:(int64_t)ms angle:(NSInteger)angle;
@end

@implementation SheetReader {
    AVFormatContext *_format;
    AVCodecContext *_decoder;
    AVPacket *_packet;
    AVFrame *_current, *_next;
    struct SwsContext *_scaler;
    int _video;
    double _origin, _scale, _at, _after;
    BOOL _ended;
}

- (instancetype)initWithURL:(NSURL *)source {
    if (!(self=[super init]) || !source.isFileURL) return nil;
    AVDictionary *opts=NULL;
    av_dict_set(&opts,"protocol_whitelist","file",0);
    int err=avformat_open_input(&_format,source.fileSystemRepresentation,NULL,&opts);
    av_dict_free(&opts);
    if (err<0 || avformat_find_stream_info(_format,NULL)<0) return nil;
    _video=av_find_best_stream(_format,AVMEDIA_TYPE_VIDEO,-1,-1,NULL,0);
    if (_video<0) return nil;
    AVStream *stream=_format->streams[_video];
    AVCodecParameters *p=stream->codecpar;
    const AVCodec *codec=p->codec_id==AV_CODEC_ID_AV1?avcodec_find_decoder_by_name("libdav1d"):avcodec_find_decoder(p->codec_id);
    if (!codec || !(_decoder=avcodec_alloc_context3(codec)) || avcodec_parameters_to_context(_decoder,p)<0) return nil;
    _decoder->thread_count=2;
    _decoder->max_pixels=8192LL*4320;
    _decoder->pkt_timebase=stream->time_base;
    if (p->codec_id==AV_CODEC_ID_H264 || p->codec_id==AV_CODEC_ID_HEVC || p->codec_id==AV_CODEC_ID_VP9)
        av_hwdevice_ctx_create(&_decoder->hw_device_ctx,AV_HWDEVICE_TYPE_VIDEOTOOLBOX,NULL,NULL,0);
    if (avcodec_open2(_decoder,codec,NULL)<0 || !(_packet=av_packet_alloc()) ||
        !(_current=av_frame_alloc()) || !(_next=av_frame_alloc())) return nil;
    _origin=_format->start_time==AV_NOPTS_VALUE?0:_format->start_time/(double)AV_TIME_BASE;
    _scale=av_q2d(stream->time_base);
    if (!isfinite(_scale) || _scale<=0) return nil;
    _at=_after=NAN;
    return self;
}
- (void)dealloc {
    sws_freeContext(_scaler);
    av_frame_free(&_current);
    av_frame_free(&_next);
    av_packet_free(&_packet);
    avcodec_free_context(&_decoder);
    avformat_close_input(&_format);
}

- (BOOL)readNext {
    for (int budget=8192;budget>0;budget--) {
        int status=avcodec_receive_frame(_decoder,_next);
        if (!status) {
            int64_t pts=_next->best_effort_timestamp;
            if (pts==AV_NOPTS_VALUE) continue;
            _after=pts*_scale-_origin;
            return YES;
        }
        if (status==AVERROR_EOF) _ended=YES;
        if (status!=AVERROR(EAGAIN)) return NO;
        int rc=av_read_frame(_format,_packet);
        if (rc==AVERROR_EOF) {
            if (avcodec_send_packet(_decoder,NULL)<0) return NO;
        } else if (rc<0) {
            return NO;
        } else {
            if (_packet->stream_index==_video) rc=avcodec_send_packet(_decoder,_packet);
            av_packet_unref(_packet);
            if (rc<0) return NO;
        }
    }
    return NO;
}

- (BOOL)seek:(double)time {
    int64_t stamp=av_rescale_q(llround((time+_origin)*AV_TIME_BASE),AV_TIME_BASE_Q,_decoder->pkt_timebase);
    if (av_seek_frame(_format,_video,stamp,AVSEEK_FLAG_BACKWARD)<0) return NO;
    avcodec_flush_buffers(_decoder);
    av_frame_unref(_current);
    av_frame_unref(_next);
    _at=_after=NAN;
    _ended=NO;
    return [self readNext];
}

// Track the displayed frame and one future frame, including variable rates.
// Adjacent samples decode in order, while distant samples start at a sync.
- (CIImage *)imageAt:(int64_t)ms angle:(NSInteger)angle {
    double time=ms/1000.;
    if (time>(isfinite(_at)?_at:0)+2) {
        if (![self seek:time]) return nil;
        // A DTS index may point at a B-frame group's future sync picture.
        if (_after>time+.0005 && ![self seek:time-.25]) return nil;
    }
    for (int frames=0;frames<2048;frames++) {
        if (!isfinite(_after) && ![self readNext]) break;
        if (_after>time+.0005) break;
        AVFrame *prev=_current;
        _current=_next;
        _next=prev;
        _at=_after;
        _after=NAN;
        if (fabs(_at-time)<=.0005) break;
    }
    if (!_ended && !isfinite(_after) && (!isfinite(_at) || _at<time-.0005)) return nil;
    AVFrame *f=isfinite(_at)?_current:_next;
    if (!f->width || !f->height) return nil;
    if (f->format==AV_PIX_FMT_VIDEOTOOLBOX && f->data[3])
        return [EmberStills picture:(CVPixelBufferRef)f->data[3] angle:angle];
    if (!sws_isSupportedInput(f->format)) return nil;
    double scale=fmin(360./f->width,360./f->height);
    int w=MAX(1,(int)round(f->width*scale)),h=MAX(1,(int)round(f->height*scale));
    _scaler=sws_getCachedContext(_scaler,f->width,f->height,f->format,w,h,AV_PIX_FMT_BGRA,SWS_BILINEAR,NULL,NULL,NULL);
    CVPixelBufferRef buffer=NULL;
    if (!_scaler || CVPixelBufferCreate(NULL,w,h,kCVPixelFormatType_32BGRA,NULL,&buffer)) return nil;
    CIImage *image=nil;
    if (!CVPixelBufferLockBaseAddress(buffer,0)) {
        uint8_t *pixels[4]={CVPixelBufferGetBaseAddress(buffer)};
        int stride[4]={(int)CVPixelBufferGetBytesPerRow(buffer)};
        BOOL ok=sws_scale(_scaler,(const uint8_t *const *)f->data,f->linesize,0,f->height,pixels,stride)==h;
        CVPixelBufferUnlockBaseAddress(buffer,0);
        if (ok) image=[EmberStills picture:buffer angle:angle];
    }
    CVPixelBufferRelease(buffer);
    return image;
}
@end

// Offscreen composition. Fit cells to the video, keep labels below the
// image, and never include the original path or player decorations.
static NSData *contactPNG(CIContext *context,NSArray<NSString *> *samples,NSURL *url,NSInteger angle) {
    SheetReader *reader=[[SheetReader alloc] initWithURL:url];
    if (!reader || !samples.count || samples.count>12) return nil;
    NSBitmapImageRep *sheet=nil;
    NSDictionary *style=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:14 weight:NSFontWeightMedium],
                           NSForegroundColorAttributeName:[NSColor colorWithWhite:.88 alpha:1]};
    NSInteger columns=0, rows=0, width=0, height=0;
    for (NSUInteger i=0;i<samples.count;i++) @autoreleasepool {
        NSArray<NSString *> *pair=[samples[i] componentsSeparatedByString:@"|"];
        if (pair.count!=2) return nil;
        CIImage *picture=[reader imageAt:pair[0].longLongValue angle:angle];
        if (!picture) return nil;
        CGSize size=picture.extent.size;
        CGFloat ratio=MIN((width?:360)/size.width,(height?:288)/size.height);
        picture=[picture imageByApplyingTransform:CGAffineTransformMakeScale(ratio,ratio)];
        CGImageRef cg=[context createCGImage:picture fromRect:picture.extent];
        if (!cg) return nil;
        NSImage *im=[[NSImage alloc] initWithCGImage:cg size:NSZeroSize];
        CGImageRelease(cg);
        if (!sheet) {
            width=MAX(140,ceil(im.size.width));
            height=ceil(im.size.height);
            columns=ember_sheet_columns(samples.count,height>width);
            if (!columns) return nil;
            rows=samples.count/columns;
            sheet=[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:(width+12)*columns+12
                pixelsHigh:(height+40)*rows+12 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
                isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
            if (!sheet) return nil;
        }
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext=[NSGraphicsContext graphicsContextWithBitmapImageRep:sheet];
        if (!i) {
            [[NSColor colorWithWhite:.075 alpha:1] setFill];
            NSRectFill(NSMakeRect(0,0,sheet.pixelsWide,sheet.pixelsHigh));
        }
        CGFloat left=12+(i%columns)*(width+12), base=12+(rows-1-i/columns)*(height+40);
        [im drawAtPoint:NSMakePoint(round(left+(width-im.size.width)/2),base+28) fromRect:NSZeroRect
              operation:NSCompositingOperationSourceOver fraction:1];
        [pair[1] drawAtPoint:NSMakePoint(round(left+(width-[pair[1] sizeWithAttributes:style].width)/2),base+4)
              withAttributes:style];
        [NSGraphicsContext restoreGraphicsState];
    }
    return [sheet representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

@implementation EmberStills {
    dispatch_queue_t _queue;
    CIContext *_context;
    NSUInteger _pending;
    NSURL *_lastFolder;
    uint64_t _nextNumber;
}

- (instancetype)init {
    if ((self=[super init])) {
        _queue=dispatch_queue_create("Ember.stills",dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
    }
    return self;
}
- (BOOL)busy { return _pending>=3; }
+ (CIImage *)picture:(CVPixelBufferRef)buffer angle:(NSInteger)angle {
    CIImage *image=[CIImage imageWithCVPixelBuffer:buffer];
    return [image imageByApplyingOrientation:(int[]){1,6,3,8}[angle&3]];
}

// Publish with an exclusive rename. Concurrent instances and existing
// numbered screenshots both win over us. Only retry the cheap rename.
- (NSURL *)numbered:(NSData *)png in:(NSURL *)folder {
    if (![_lastFolder isEqual:folder]) { _nextNumber=1; _lastFolder=folder; }
    NSFileManager *fm=NSFileManager.defaultManager;
    NSURL *tmp=[fm URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask
                appropriateForURL:folder create:YES error:nil];
    if (!tmp) return nil;
    NSURL *file=[tmp URLByAppendingPathComponent:@"frame.png"];
    NSURL *saved=nil;
    if ([png writeToURL:file options:NSDataWritingWithoutOverwriting error:nil]) {
        for (int attempts=0;attempts<100000;attempts++) @autoreleasepool {
            uint8_t bytes[32];
            size_t length=ember_frame_name(bytes,sizeof(bytes),_nextNumber++);
            if (!length) break;
            NSString *name=[[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
            NSURL *destination=[folder URLByAppendingPathComponent:name];
            if (!renamex_np(file.fileSystemRepresentation,destination.fileSystemRepresentation,RENAME_EXCL)) {
                saved=destination;
                break;
            }
            if (errno!=EEXIST) break;
        }
    }
    [fm removeItemAtURL:tmp error:nil];
    return saved;
}

- (void)render:(NSData *(^)(CIContext *))work to:(NSURL *)destination numbered:(BOOL)numbered completion:(EmberStillResult)done {
    if (self.busy) { done(nil,@"Finishing previous captures"); return; }
    _pending++;
    dispatch_async(_queue,^{
        @autoreleasepool {
            if (!self->_context) self->_context=[CIContext contextWithOptions:@{kCIContextCacheIntermediates:@NO}];
            NSData *png=work(self->_context);
            NSURL *saved=nil;
            if (png && destination.isFileURL) {
                if (numbered) saved=[self numbered:png in:destination];
                else if ([destination.pathExtension.lowercaseString isEqual:@"png"] &&
                         [png writeToURL:destination options:NSDataWritingAtomic error:nil]) saved=destination;
            }
            NSString *error=saved?nil:(png?@"Couldn’t write PNG":@"Couldn’t render frames");
            dispatch_async(dispatch_get_main_queue(),^{
                self->_pending--;
                done(saved,error);
            });
        }
    });
}

- (void)save:(CIImage *)image to:(NSURL *)destination numbered:(BOOL)numbered completion:(EmberStillResult)done {
    [self render:^NSData *(CIContext *ctx) {
        return [ctx PNGRepresentationOfImage:image format:kCIFormatRGBA8 colorSpace:NSColorSpace.sRGBColorSpace.CGColorSpace options:@{}];
    } to:destination numbered:numbered completion:done];
}
- (void)sheet:(NSArray<NSString *> *)samples from:(NSURL *)source angle:(NSInteger)angle
           to:(NSURL *)destination completion:(EmberStillResult)done {
    [self render:^NSData *(CIContext *ctx) {
        return contactPNG(ctx,samples,source,angle);
    } to:destination numbered:NO completion:done];
}
@end
