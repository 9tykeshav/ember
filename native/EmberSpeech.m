#import "EmberSpeech.h"
#import "ember.h"
#import <libavformat/avformat.h>
#import <libavcodec/avcodec.h>
#import <libswresample/swresample.h>
#import <stdatomic.h>
#import <sys/stat.h>

enum { BucketsPerSecond=50, MaxDuration=8*3600, MaxBars=8192 };

static int interrupted(void *flag) { return atomic_load((atomic_bool *)flag); }

typedef struct {
    SwrContext *converter;
    int rate,channels,format;
    int16_t *samples;
    size_t capacity;
    uint8_t *bins;
    int count;
    double origin;
    AVRational timeBase;
    bool mapped;
} Overview;

// Convert sample representation only. Keep rate, layout and every channel,
// including quiet commentary or out-of-phase speech. A changed stream
// format aborts analysis rather than indexing the wrong bytes.
static BOOL collect(Overview *wave, AVFrame *frame) {
    int rate=frame->sample_rate,channels=frame->ch_layout.nb_channels,n=frame->nb_samples;
    if (n<=0 || n>262144 || channels<1 || channels>16 || rate<8000 || rate>384000 ||
        frame->best_effort_timestamp==AV_NOPTS_VALUE) return NO;
    double t=frame->best_effort_timestamp*av_q2d(wave->timeBase)-wave->origin;
    if (!isfinite(t)) return NO;
    if (t>=MaxDuration || t< -60) return YES;
    if (!wave->converter) {
        wave->rate=rate;
        wave->channels=channels;
        wave->format=frame->format;
        if (swr_alloc_set_opts2(&wave->converter,&frame->ch_layout,AV_SAMPLE_FMT_S16,rate,
                                &frame->ch_layout,frame->format,rate,0,NULL)<0 || swr_init(wave->converter)<0) return NO;
    }
    if (channels!=wave->channels || rate!=wave->rate || frame->format!=wave->format) return NO;
    size_t need=(size_t)channels*n;
    if (need>wave->capacity) {
        int16_t *p=realloc(wave->samples,need*sizeof(int16_t));
        if (!p) return NO;
        wave->samples=p;
        wave->capacity=need;
    }
    uint8_t *out=(uint8_t *)wave->samples;
    if (swr_convert(wave->converter,&out,n,(const uint8_t **)frame->extended_data,n)!=n) return NO;
    int64_t sample=llround(t*rate);
    for (int64_t i=MAX(0,-sample); i<n; ) {
        int64_t bin=(sample+i)*BucketsPerSecond/rate;
        if (bin>=wave->count) break;
        int64_t next=MIN(n,((bin+1)*rate+BucketsPerSecond-1)/BucketsPerSecond-sample);
        uint8_t peak=ember_wave_level(wave->samples+i*channels,(next-i)*channels);
        wave->bins[bin]=MAX(wave->bins[bin],peak);
        wave->mapped=true;
        i=next;
    }
    return YES;
}

static BOOL decode(NSURL *url, NSInteger index, Overview *wave, atomic_bool *cancel) {
    struct stat st;
    if (*cancel || !url.isFileURL || !url.fileSystemRepresentation ||
        stat(url.fileSystemRepresentation,&st) || !S_ISREG(st.st_mode) || index<0 || index>=256) return NO;
    BOOL success=NO;
    AVFormatContext *f=avformat_alloc_context();
    if (!f) return NO;
    AVCodecContext *d=NULL;
    AVFrame *frame=NULL;
    AVPacket *packet=NULL;
    AVDictionary *opts=NULL;
    f->interrupt_callback=(AVIOInterruptCB){interrupted,cancel};
    f->max_streams=256;
    av_dict_set(&opts,"protocol_whitelist","file",0);
    av_dict_set(&opts,"format_whitelist","matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,avi,mpegts,flv,asf,mpeg,ogg",0);
    if (avformat_open_input(&f,url.fileSystemRepresentation,NULL,&opts)<0 || *cancel ||
        avformat_find_stream_info(f,NULL)<0 || *cancel) goto done;
    // Match ReelMedia's enumeration of playable audio streams.
    AVStream *stream=NULL;
    for (unsigned i=0; i<f->nb_streams; ++i) {
        AVStream *s=f->streams[i];
        if (s->codecpar->codec_type==AVMEDIA_TYPE_AUDIO && avcodec_find_decoder(s->codecpar->codec_id) && index--==0)
            stream=s;
        else s->discard=AVDISCARD_ALL;
    }
    if (!stream) goto done;
    wave->origin+=f->start_time==AV_NOPTS_VALUE?0:f->start_time/(double)AV_TIME_BASE;
    wave->timeBase=stream->time_base;
    const AVCodec *codec=avcodec_find_decoder(stream->codecpar->codec_id);
    d=avcodec_alloc_context3(codec);
    frame=av_frame_alloc();
    packet=av_packet_alloc();
    if (!d || !frame || !packet || avcodec_parameters_to_context(d,stream->codecpar)<0) goto done;
    d->thread_count=1;
    d->pkt_timebase=stream->time_base;
    if (avcodec_open2(d,codec,NULL)<0) goto done;
    while (!*cancel) {
        int read=av_read_frame(f,packet);
        if (read<0 && read!=AVERROR_EOF) break;
        if (read>=0 && packet->stream_index!=stream->index) { av_packet_unref(packet); continue; }
        int r=avcodec_send_packet(d,read<0?NULL:packet);
        av_packet_unref(packet);
        if (r<0) break;
        while (!*cancel && (r=avcodec_receive_frame(d,frame))==0) {
            if (!collect(wave,frame)) goto done;
            av_frame_unref(frame);
        }
        if (read<0) { success=r==AVERROR_EOF && wave->mapped; break; }
        if (r!=AVERROR(EAGAIN)) break;
    }
done:
    av_dict_free(&opts);
    swr_free(&wave->converter);
    free(wave->samples);
    av_packet_free(&packet);
    av_frame_free(&frame);
    avcodec_free_context(&d);
    avformat_close_input(&f);
    return success;
}

@implementation EmberSpeech {
    atomic_bool _cancel;
}

- (void)scan:(NSURL *)url track:(NSInteger)index duration:(double)duration delay:(double)delay
    finished:(void (^)(EmberSpeech *))finished {
    // Serialize rapid track changes to cap the number of live decoders.
    static dispatch_queue_t worker;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        worker=dispatch_queue_create("dev.emberplayer.audio-overview",
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_UTILITY,0));
    });
    dispatch_async(worker,^{ @autoreleasepool {
        if (self->_cancel) return;
        NSString *levels=nil;
        NSMutableData *bars=nil;
        if (isfinite(duration) && duration>0 && duration<=MaxDuration && isfinite(delay) && fabs(delay)<=5) {
            NSUInteger count=(NSUInteger)ceil(duration*BucketsPerSecond);
            NSMutableData *raw=[NSMutableData dataWithLength:count];
            Overview wave={.bins=raw.mutableBytes,.count=(int)count,.origin=-delay};
            if (decode(url,index,&wave,&self->_cancel) && !self->_cancel) {
                levels=[[NSString alloc] initWithData:raw encoding:NSASCIIStringEncoding];
                NSUInteger columns=MIN(count,MaxBars);
                bars=[NSMutableData dataWithLength:columns];
                uint8_t *peaks=bars.mutableBytes;
                for (NSUInteger i=0;i<count;i++) {
                    NSUInteger j=i*columns/count;
                    peaks[j]=MAX(peaks[j],wave.bins[i]);
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(),^{
            if (self->_cancel) return;
            self->_levels=levels;
            self->_overview=bars;
            finished(self);
        });
    }});
}
- (void)cancel { _cancel=true; }
@end

// The main thread sees at most 8K peaks. Draw all bars in two batches
// without loading samples, touching the file or allocating a view per bar.
void EmberDrawWaveform(NSData *data, CGFloat width, CGFloat middle, double fraction) {
    if (!data.length || width<2) return;
    const uint8_t *peaks=data.bytes;
    NSUInteger columns=MIN(data.length,(NSUInteger)(width/2));
    CGFloat step=width/columns;
    CGContextRef c=NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(c);
    CGContextSetLineWidth(c,MAX(1,step*.69));
    NSUInteger played=(NSUInteger)(columns*fmax(0,fmin(1,fraction)));
    for (NSUInteger part=0;part<2;part++) {
        CGContextBeginPath(c);
        for (NSUInteger i=part?played:0;i<(part?columns:played);i++) {
            uint8_t peak=0;
            for (NSUInteger j=i*data.length/columns;j<(i+1)*data.length/columns;j++) peak=MAX(peak,peaks[j]);
            if (peak<=1) continue;
            CGFloat x=6+(i+.5)*step, d=2+fmin(9,middle-3)*sqrt(peak/127.);
            CGContextMoveToPoint(c,x,middle-d);
            CGContextAddLineToPoint(c,x,middle+d);
        }
        if (!part) CGContextSetRGBStrokeColor(c,1,.65,.36,.88);
        else CGContextSetRGBStrokeColor(c,1,1,1,.68);
        CGContextStrokePath(c);
    }
    CGContextRestoreGState(c);
}
