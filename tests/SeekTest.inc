// Compare a grid of actual displayed luma samples with a reference built by
// sequential software decoding, independently of the seek and display paths.
#import <libavformat/avformat.h>
#import <libavcodec/avcodec.h>
#define GRID_X 80
#define GRID_Y 45
#define POINTS (GRID_X*GRID_Y)
typedef struct {
    double time;
    uint8_t luma[POINTS];
} ReferenceFrame;
static void grid(const uint8_t *base, size_t stride, size_t width, size_t height,
                 int bits, int shift, uint8_t *out) {
    for (int y=0;y<GRID_Y;y++) {
        const uint8_t *row=base+((2*y+1)*height/(2*GRID_Y))*stride;
        for (int x=0;x<GRID_X;x++) {
            size_t column=(2*x+1)*width/(2*GRID_X);
            *out++ = bits==8 ? row[column] : ((const uint16_t *)row)[column]>>shift;
        }
    }
}
static int reference(NSString *path, ReferenceFrame *frames, int capacity, BOOL checkOrder, BOOL last) {
    AVFormatContext *f=NULL;
    AVCodecContext *d=NULL;
    AVPacket *p=av_packet_alloc();
    AVFrame *frame=av_frame_alloc();
    int count=0;
    if (!p || !frame || avformat_open_input(&f,path.fileSystemRepresentation,NULL,NULL)<0 ||
        avformat_find_stream_info(f,NULL)<0) goto cleanup;
    int v=av_find_best_stream(f,AVMEDIA_TYPE_VIDEO,-1,-1,NULL,0);
    if (v<0) goto cleanup;
    AVStream *stream=f->streams[v];
    const AVCodecParameters *params=stream->codecpar;
    BOOL main10=params->codec_id==AV_CODEC_ID_HEVC && params->profile==AV_PROFILE_HEVC_MAIN_10;
    BOOL softwareCase=params->codec_id==AV_CODEC_ID_AV1 || params->codec_id==AV_CODEC_ID_VP8;
    if (checkOrder && !softwareCase && params->codec_id!=AV_CODEC_ID_VP9 &&
        ((params->codec_id!=AV_CODEC_ID_HEVC && params->codec_id!=AV_CODEC_ID_H264) || !params->video_delay)) goto cleanup;
    int bits=(!checkOrder || main10 || (softwareCase && params->format==AV_PIX_FMT_YUV420P10LE))?10:8;
    const AVCodec *codec=params->codec_id==AV_CODEC_ID_AV1 ?
        avcodec_find_decoder_by_name("libdav1d") : avcodec_find_decoder(params->codec_id);
    if (!codec || !(d=avcodec_alloc_context3(codec)) ||
        avcodec_parameters_to_context(d,stream->codecpar)<0 || avcodec_open2(d,codec,NULL)<0) goto cleanup;
    double origin=f->start_time==AV_NOPTS_VALUE?0:f->start_time/(double)AV_TIME_BASE;
    if (last) {
        double anchor=fmax(0,f->duration/(double)AV_TIME_BASE-1.5)+origin;
        if (av_seek_frame(f,v,llround(anchor/av_q2d(stream->time_base)),AVSEEK_FLAG_BACKWARD)<0) goto cleanup;
    }
    for (;;) {
        int status=av_read_frame(f,p);
        if (status>=0 && p->stream_index!=v) { av_packet_unref(p);continue; }
        if (avcodec_send_packet(d,status>=0?p:NULL)<0) break;
        av_packet_unref(p);
        while (count<capacity && avcodec_receive_frame(d,frame)==0) {
            if (frame->format!=(bits==8?AV_PIX_FMT_YUV420P:AV_PIX_FMT_YUV420P10LE)) goto cleanup;
            frames[count].time=frame->best_effort_timestamp*av_q2d(stream->time_base)-origin;
            grid(frame->data[0],frame->linesize[0],frame->width,frame->height,bits,2,frames[count].luma);
            count++;
            av_frame_unref(frame);
        }
        if (status<0 || count==capacity) break;
    }
cleanup:
    avcodec_free_context(&d);
    av_frame_free(&frame);
    av_packet_free(&p);
    avformat_close_input(&f);
    return count;
}

static int nearestFrame(ReelMedia *m, ReferenceFrame *frames, int count) {
    CVPixelBufferRef buf=copyReadablePicture(m);
    if (!buf) return -1;
    OSType format=CVPixelBufferGetPixelFormatType(buf);
    int bits=format==kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange?10:8;
    uint8_t luma[POINTS];
    if (!CVPixelBufferIsPlanar(buf) || CVPixelBufferLockBaseAddress(buf,kCVPixelBufferLock_ReadOnly)) {
        CVPixelBufferRelease(buf);
        return -1;
    }
    grid(CVPixelBufferGetBaseAddressOfPlane(buf,0),CVPixelBufferGetBytesPerRowOfPlane(buf,0),
         CVPixelBufferGetWidthOfPlane(buf,0),CVPixelBufferGetHeightOfPlane(buf,0),bits,8,luma);
    CVPixelBufferUnlockBaseAddress(buf,kCVPixelBufferLock_ReadOnly);
    CVPixelBufferRelease(buf);
    int best=-1, smallest=POINTS*2;
    for (int i=0;i<count;i++) {
        int difference=0;
        for (int j=0;j<POINTS && difference<smallest;j++) difference+=abs(luma[j]-frames[i].luma[j]);
        if (difference<smallest) { smallest=difference; best=i; }
        if (!difference) break;
    }
    return best;
}

// Match pictures against decoder output in presentation order. Half speed
// gives the test several opportunities to read each displayed frame.
static BOOL inOrder(ReelMedia *m, ReferenceFrame *frames, int count) {
    __block int previous=-1, changes=0, backwards=0;
    __block double offset=0;
    m.speed=.5;
    [m play];
    BOOL finished=until(^BOOL{
        double t=m.time;
        int picture=nearestFrame(m,frames,count);
        if (picture>=0 && picture!=previous) {
            if (picture<previous) ++backwards;
            previous=picture;
            ++changes;
            if (picture>5) offset=fmax(offset,fabs(t-frames[picture].time));
        }
        return t>=frames[165].time+.01;
    },24)>=0;
    [m pause];
    // A busy host can miss a poll. Never accept a reversed picture.
    BOOL ok=finished && changes>=158 && !backwards && previous>=162 && previous<=168 &&
            offset<.1 && (lastAudibleStream>=0 || getenv("EMBER_SILENT_VP9"));
    NSLog(@"%@ ordered playback, %d distinct pictures, %d reversed, final index %d, maximum clock offset %.1f ms",
          ok?@"PASS":@"FAIL",changes,backwards,previous,offset*1000);
    return ok;
}

static int verifySeeks(NSString *path, NSView *container, BOOL checkOrder) {
    int targets[]={32,67,145,1,98,129,19,59,60,121,29,158,13,119,70,155,17,172,113,63,148,58,130,23,101};
    int n=sizeof(targets)/sizeof(int);
    NSMutableArray<NSNumber *> *times=[NSMutableArray array];
    NSMutableData *memory=[NSMutableData dataWithLength:181*sizeof(ReferenceFrame)];
    ReferenceFrame *frames=memory.mutableBytes;
    int count=reference(path,frames,181,checkOrder,NO);
    if (count!=(checkOrder?181:180)) { NSLog(@"FAIL reference decode, got %d frames",count); return 1; }
    ReelMedia *m=[[ReelMedia alloc] initWithURL:[NSURL fileURLWithPath:path]];
    m.volume=0;
    m.layer.frame=container.bounds;
    [container.layer addSublayer:m.layer];
    CHECK(until(^BOOL{ return m.ready && nearestFrame(m,frames,count)==0; },5)>=0);
    if (checkOrder) CHECK(inOrder(m,frames,count));
    // Probe exact presentation boundaries as well as mid-frame targets.
    int total=n+(checkOrder?90:0);
    for (int i=0;i<total;i++) {
        int wanted=i<n ? targets[i] : (47*(i-n)+11)%179;
        double target=frames[wanted].time+(i<n?.016:0);
        double start=CACurrentMediaTime();
        [m seek:target];
        __block int seen=-1;
        BOOL correct=until(^BOOL{ seen=nearestFrame(m,frames,count);return seen==wanted; },1.5)>=0;
        double ms=1000*(CACurrentMediaTime()-start);
        if (!correct) NSLog(@"FAIL %@ t=%.3f expected frame %d, nearest was %d",path,target,wanted,seen);
        CHECK(correct);
        [times addObject:@(ms)];
    }
    [times sortUsingSelector:@selector(compare:)];
    NSLog(@"PASS %@ %d/%d reference frame matches, paused seek median %.1f ms, p95 %.1f ms, max %.1f ms",
           path,total,total,times[total/2].doubleValue,times[(int)ceil(total*.95)-1].doubleValue,times.lastObject.doubleValue);
    if (checkOrder) {
        // A container can outlast the last video packet. At the right
        // edge of the scrubber the final picture must still be visible.
        NSMutableData *tail=[NSMutableData dataWithLength:181*sizeof(ReferenceFrame)];
        ReferenceFrame *last=tail.mutableBytes;
        int end=reference(path,last,181,YES,YES);
        CHECK(end>1 && end<181);
        [m seek:m.duration];
        CHECK(until(^BOOL{ return nearestFrame(m,last,end)==end-1; },2)>=0);
        CHECK(!m.playing && fabs(m.time-m.duration)<.005);
        NSLog(@"PASS %@ exact-end seek, final picture at %.3f of %.3f",path,last[end-1].time,m.duration);
    }
    if (checkOrder) {
        // The last decoded B-picture may precede the final reference picture.
        __block unsigned ends=0;
        m.onEnd=^{ ++ends; };
        m.speed=1;
        [m seek:m.duration-.4];
        [m play];
        CHECK(until(^BOOL{ return m.ended && ends==1; },3)>=0);
        [m play];
        CHECK(until(^BOOL{ return m.playing && !m.ended && nearestFrame(m,frames,count)==0; },3)>=0);
        [m pause];
    }
    [m close];
    [m.layer removeFromSuperlayer];
    return 0;
}
