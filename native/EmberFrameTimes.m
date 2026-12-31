#import "EmberFrameTimes.h"
#import "ember.h"
#import <libavformat/avformat.h>
#import <stdatomic.h>
#import <sys/stat.h>

// Keep 32 KiB of timestamps and reuse the demuxer's file index during
// bursts of distant lookups. Close the independent input after one idle
// second. No media packet or decoded picture is kept in the window.
enum { Capacity=4096, First=1, Last=2, ReorderMargin=32 };
typedef struct {
    int64_t pts[Capacity];
    size_t count;
    unsigned edges;
} FrameWindow;

typedef struct {
    atomic_uint *latest;
    unsigned token;
    AVFormatContext *input;
    int video;
    struct stat file;
} FrameReader;

static int superseded(void *opaque) {
    FrameReader *r=opaque;
    return atomic_load(r->latest)!=r->token;
}

static void readWindow(FrameWindow *window, NSURL *url, int64_t target, NSInteger step, FrameReader *request) {
    window->count=window->edges=0;
    struct stat st;
    if (!url.isFileURL || !url.fileSystemRepresentation ||
        stat(url.fileSystemRepresentation,&st) || !S_ISREG(st.st_mode) || superseded(request)) return;

    // Interrupt callbacks can survive in the protocol layer. The reader
    // and its current token live on the serial worker for the entire open.
    AVFormatContext *input=request->input;
    request->input=NULL;
    // The first two seconds use an unseeked demuxer. Reopen so the
    // timestamp window includes the first packet, even with B-frames.
    if (input && (target<=2*AV_TIME_BASE || st.st_dev!=request->file.st_dev ||
        st.st_ino!=request->file.st_ino || st.st_size!=request->file.st_size ||
        st.st_mtimespec.tv_sec!=request->file.st_mtimespec.tv_sec ||
        st.st_mtimespec.tv_nsec!=request->file.st_mtimespec.tv_nsec))
        avformat_close_input(&input);
    AVDictionary *options=NULL;
    AVPacket *packet=NULL;
    int video=request->video;
    if (!input) {
        input=avformat_alloc_context();
        if (!input) return;
        input->interrupt_callback=(AVIOInterruptCB){superseded,request};
        input->max_streams=256;
        input->probesize=4*1024*1024;
        input->max_analyze_duration=2*AV_TIME_BASE;
        av_dict_set(&options,"protocol_whitelist","file",0);
        av_dict_set(&options,"format_whitelist","matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,avi,mpegts,flv,asf,mpeg,ogg",0);
        if (avformat_open_input(&input,url.fileSystemRepresentation,NULL,&options)<0 ||
            superseded(request) || avformat_find_stream_info(input,NULL)<0 || superseded(request)) goto done;
        video=av_find_best_stream(input,AVMEDIA_TYPE_VIDEO,-1,-1,NULL,0);
        if (video<0) goto done;
        for (unsigned i=0;i<input->nb_streams;i++) if (i!=(unsigned)video) input->streams[i]->discard=AVDISCARD_ALL;
        request->video=video;
        request->file=st;
    }
    // TS can seek into the middle of a GOP. Read its presentation stamps
    // directly. A split payload missing a timestamp rejects the window.
    BOOL transport=!strcmp(input->iformat->name,"mpegts");
    if (transport) input->flags|=AVFMT_FLAG_NOPARSE|AVFMT_FLAG_NOFILLIN;
    AVRational tb=input->streams[video]->time_base;
    int64_t origin=input->start_time==AV_NOPTS_VALUE?0:input->start_time;
    if (tb.num<=0 || tb.den<=0 || origin>INT64_MAX/2 || origin<INT64_MIN/2) goto done;
    packet=av_packet_alloc();
    if (!packet) goto done;

    // Reach into the previous group on a keyframe boundary. If a very long
    // hold leaves no previous picture, retry earlier with the same read cap.
    size_t bytes=0;
    unsigned packets=0;
    for (int back=2;back<=32 && !superseded(request);back*=4) {
        int64_t start=target-(int64_t)back*AV_TIME_BASE;
        unsigned edges=start<=0 ? First : 0;
        if (start>0 || packets) {
            // The initial decode timestamp can precede the presentation
            // origin. Seeking to the origin itself may lose the first frame.
            int64_t ts=av_rescale_q(origin+(start>0?start:-AV_TIME_BASE),AV_TIME_BASE_Q,tb);
            if (av_seek_frame(input,video,ts,AVSEEK_FLAG_BACKWARD)<0) break;
        }
        size_t n=0, ahead=0;
        while (n<Capacity && bytes<64*1024*1024 && ++packets<=32768 && !superseded(request)) {
            int result=av_read_frame(input,packet);
            if (result==AVERROR_EOF) { edges|=Last; break; }
            if (result<0) goto done;
            bytes+=MAX(0,packet->size);
            if (packet->stream_index==video && packet->size>0 && !(packet->flags & AV_PKT_FLAG_DISCARD)) {
                // Missing timestamps can hide a boundary. Let the caller
                // fall back rather than claim an exact adjacent picture.
                if (packet->pts==AV_NOPTS_VALUE || (packet->flags & AV_PKT_FLAG_CORRUPT)) goto done;
                int64_t raw=av_rescale_q(packet->pts,tb,AV_TIME_BASE_Q);
                if (raw>INT64_MAX/2 || raw<INT64_MIN/2) goto done;
                int64_t us=MAX(0,raw-origin);
                window->pts[n++]=us;
                if (us>target) ahead++;
            }
            av_packet_unref(packet);
            if (ahead>=128) break;
        }
        if (!n || superseded(request)) break;
        n=ember_frame_order(window->pts,n);
        if (!n) break;
        if (window->pts[0]==0) edges|=First;
        if (!(edges&First)) {
            // After a non-key TS seek a leading reference picture can be
            // absent from the sorted prefix. Keep that edge out of the cache.
            if (transport) {
                if (n<=16) continue;
                n-=16;
                memmove(window->pts,window->pts+16,n*sizeof(*window->pts));
            }
            if (window->pts[0]>target || (step<0 &&
                ((size_t)-step>=n || window->pts[-step]>target))) continue;
        }
        // Unread B-frames may still precede the final reference timestamps.
        // Expose that suffix only if the demuxer reached the end.
        if (!(edges&Last)) n=n>ReorderMargin?n-ReorderMargin:0;
        window->count=n;
        window->edges=edges;
        // Only retain known seekable, indexed containers. Always reopen
        // after errors or interruptions, including a cancelled seek.
        if (n && !superseded(request) && input->pb && (input->pb->seekable & AVIO_SEEKABLE_NORMAL) &&
            (!strcmp(input->iformat->name,"mov,mp4,m4a,3gp,3g2,mj2") ||
             !strcmp(input->iformat->name,"matroska,webm"))) {
            request->input=input;
            input=NULL;
        }
        break;
    }
done:
    av_packet_free(&packet);
    avformat_close_input(&input);
    av_dict_free(&options);
}

@implementation EmberFrameTimes {
    NSURL *_url;
    dispatch_queue_t _queue;
    atomic_uint _latest;
    BOOL _cancelled,_inFlight;
    double _seconds;
    NSInteger _step;
    void (^_completion)(double);
    FrameReader _reader;
    dispatch_source_t _expiry;
    FrameWindow _window; // serial worker only
}
- (instancetype)initWithURL:(NSURL *)url {
    if (!(self=[super init])) return nil;
    _url=url;
    _queue=dispatch_queue_create("ember.frame-times",dispatch_queue_attr_make_with_qos_class(
                                DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0));
    _reader.latest=&_latest;
    _expiry=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,_queue);
    __weak EmberFrameTimes *weak=self;
    dispatch_source_set_event_handler(_expiry,^{
        EmberFrameTimes *owner=weak;
        if (owner) avformat_close_input(&owner->_reader.input);
    });
    dispatch_activate(_expiry);
    return self;
}
- (void)dealloc {
    if (_expiry) dispatch_source_cancel(_expiry);
    avformat_close_input(&_reader.input);
}
- (void)resolve:(double)seconds step:(NSInteger)step completion:(void (^)(double))done {
    if (_cancelled) return;
    ++_latest;
    _seconds=seconds;
    _step=step;
    _completion=[done copy];
    if (!_inFlight) [self resolveLatest];
}
// Keep one request in flight and one replaceable callback, even if the
// user scrubs faster than a removable disk can seek.
- (void)resolveLatest {
    _inFlight=YES;
    unsigned token=_latest;
    double seconds=_seconds;
    NSInteger step=_step;
    dispatch_async(_queue,^{
        self->_reader.token=token;
        int64_t result=-1;
        if (!superseded(&self->_reader) && isfinite(seconds) && seconds>=0 && seconds<=31536000 && step>=-64 && step<=64) {
            int64_t us=llround(seconds*AV_TIME_BASE);
            FrameWindow *w=&self->_window;
            result=ember_frame_target(w->pts,w->count,us,step,w->edges);
            if (result<0) {
                readWindow(w,self->_url,us,step,&self->_reader);
                if (self->_reader.input) dispatch_source_set_timer(self->_expiry,
                    dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),DISPATCH_TIME_FOREVER,50*NSEC_PER_MSEC);
                result=ember_frame_target(w->pts,w->count,us,step,w->edges);
            }
        }
        dispatch_async(dispatch_get_main_queue(),^{
            self->_inFlight=NO;
            if (self->_cancelled) return;
            if (token!=self->_latest) { [self resolveLatest]; return; }
            void (^done)(double)=self->_completion;
            self->_completion=nil;
            done(result<0?-1:result/(double)AV_TIME_BASE);
        });
    });
}
- (void)cancel {
    if (_cancelled) return;
    _cancelled=YES;
    _completion=nil;
    ++_latest;
    dispatch_source_cancel(_expiry);
    dispatch_async(_queue,^{ avformat_close_input(&self->_reader.input); });
}
@end
