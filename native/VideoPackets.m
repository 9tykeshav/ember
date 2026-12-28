#import <Foundation/Foundation.h>
#import "VideoPackets.h"
#import "VideoColor.h"
#import "ember.h"

bool EmberHoldPacket(EmberPacketQueue *queue, AVPacket *p) {
    if (queue->count==EmberQueueLimit) return false;
    AVPacket *copy=av_packet_alloc();
    if (!copy) return false;
    av_packet_move_ref(copy,p);
    queue->packets[(queue->head+queue->count)%EmberQueueLimit]=copy;
    queue->count++;
    queue->bytes+=copy->size;
    return true;
}

int EmberReadPacket(EmberPacketQueue *queue, AVFormatContext *f, AVPacket *p) {
    if (!queue->count) return av_read_frame(f,p);
    AVPacket **next=&queue->packets[queue->head];
    queue->bytes-=(*next)->size;
    av_packet_move_ref(p,*next);
    av_packet_free(next);
    queue->head=(queue->head+1)%EmberQueueLimit;
    queue->count--;
    return 0;
}

void EmberClearPackets(EmberPacketQueue *queue) {
    while (queue->count) {
        queue->count--;
        av_packet_free(&queue->packets[(queue->head+queue->count)%EmberQueueLimit]);
    }
    queue->head=0;
    queue->bytes=0;
}

// With no decoded picture FFmpeg can assign the audio start time to a
// Matroska video stream. Recover its actual first PTS from the demuxer,
// retaining this small prefix for normal playback. On an ambiguous header
// the caller reopens for the full probe, without trusting a partial result.
static int matroskaClock(AVFormatContext *f, EmberPacketQueue *queue, int64_t originalDuration) {
    AVPacket *p=av_packet_alloc();
    if (!p) return AVERROR(ENOMEM);
    int64_t start=AV_NOPTS_VALUE;
    while (queue->count<EmberQueueLimit && queue->bytes<1024*1024) {
        if (av_read_frame(f,p)<0) break;
        bool video=p->stream_index==0;
        if (video) {
            if (p->pts==AV_NOPTS_VALUE || !(p->flags&AV_PKT_FLAG_KEY) ||
                (p->flags&(AV_PKT_FLAG_DISCARD|AV_PKT_FLAG_CORRUPT))) break;
            start=p->pts;
        }
        if (!EmberHoldPacket(queue,p)) { start=AV_NOPTS_VALUE; break; }
        if (video) break;
    }
    av_packet_free(&p);
    if (start==AV_NOPTS_VALUE) return AVERROR_INVALIDDATA;
    AVStream *v=f->streams[0];
    v->start_time=start;
    v->duration=originalDuration;
    f->start_time=av_rescale_q(start,v->time_base,AV_TIME_BASE_Q);
    for (unsigned i=1;i<f->nb_streams;i++) {
        AVStream *track=f->streams[i];
        if (track->start_time==AV_NOPTS_VALUE) return AVERROR_INVALIDDATA;
        int64_t t=av_rescale_q(track->start_time,track->time_base,AV_TIME_BASE_Q);
        if (t<f->start_time) f->start_time=t;
    }
    return 0;
}

// For a single progressive AVC stream with an explicit SPS reorder bound,
// let FFmpeg do its normal timing, packet and audio analysis without
// reconstructing a software picture just to discover the pixel format.
int EmberInspectStreams(AVFormatContext *f, EmberPacketQueue *queue, bool *light) {
    *light=false;
    BOOL mov=!strcmp(f->iformat->name,"mov,mp4,m4a,3gp,3g2,mj2");
    if ((!mov && strcmp(f->iformat->name,"matroska,webm")) || !f->nb_streams || f->nb_streams>256)
        return avformat_find_stream_info(f,NULL);
    AVStream *v=f->streams[0];
    int64_t originalDuration=v->duration;
    AVCodecParameters *p=v->codecpar;
    if (!mov && (f->duration<=0 || v->start_time!=AV_NOPTS_VALUE))
        return avformat_find_stream_info(f,NULL);
    if (p->codec_type!=AVMEDIA_TYPE_VIDEO || p->codec_id!=AV_CODEC_ID_H264 ||
        (mov && p->codec_tag!=MKTAG('a','v','c','1')) || !p->extradata ||
        p->extradata_size<=0 || p->extradata_size>1024 || p->format!=AV_PIX_FMT_NONE ||
        (mov && (v->nb_frames<=0 || v->duration<=0)) || v->avg_frame_rate.num<=0 ||
        (p->chroma_location!=AVCHROMA_LOC_UNSPECIFIED && p->chroma_location!=AVCHROMA_LOC_LEFT) ||
        (p->bits_per_raw_sample && p->bits_per_raw_sample!=8) ||
        p->width>4096 || p->height>2304 || (v->disposition&AV_DISPOSITION_ATTACHED_PIC) ||
        (p->field_order!=AV_FIELD_UNKNOWN && p->field_order!=AV_FIELD_PROGRESSIVE) ||
        (p->color_range!=AVCOL_RANGE_UNSPECIFIED && p->color_range!=AVCOL_RANGE_MPEG) ||
        (p->color_primaries!=AVCOL_PRI_UNSPECIFIED && p->color_primaries!=AVCOL_PRI_BT709) ||
        (p->color_trc!=AVCOL_TRC_UNSPECIFIED && p->color_trc!=AVCOL_TRC_BT709) ||
        (p->color_space!=AVCOL_SPC_UNSPECIFIED && p->color_space!=AVCOL_SPC_BT709) ||
        av_packet_side_data_get(p->coded_side_data,p->nb_coded_side_data,AV_PKT_DATA_DOVI_CONF))
        return avformat_find_stream_info(f,NULL);
    for (unsigned i=1;i<f->nb_streams;i++)
        if (f->streams[i]->codecpar->codec_type==AVMEDIA_TYPE_VIDEO ||
            (!mov && f->streams[i]->codecpar->codec_type!=AVMEDIA_TYPE_AUDIO))
            return avformat_find_stream_info(f,NULL);
    int hint=(int)ember_avc_probe(p->extradata,p->extradata_size,p->width,p->height);
    int depth=(hint&7)-1;
    if (!hint || (!mov && !depth) || (p->video_delay && p->video_delay!=depth))
        return avformat_find_stream_info(f,NULL);
    AVDictionary *options[256]={0};
    if (av_dict_set(&options[0],"skip_frame","all",0)<0) {
        av_dict_free(&options[0]);
        return avformat_find_stream_info(f,NULL);
    }
    *light=true;
    p->format=AV_PIX_FMT_YUV420P;
    p->field_order=AV_FIELD_PROGRESSIVE;
    p->bits_per_raw_sample=8;
    p->chroma_location=AVCHROMA_LOC_LEFT;
    p->profile=AV_PROFILE_H264_HIGH;
    p->level=p->extradata[3];
    p->video_delay=depth;
    if (hint&24) {
        p->color_range=AVCOL_RANGE_MPEG;
        p->color_space=AVCOL_SPC_BT709;
        if (hint&16) {
            p->color_primaries=AVCOL_PRI_BT709;
            p->color_trc=AVCOL_TRC_BT709;
        }
    }
    unsigned count=f->nb_streams;
    int result=avformat_find_stream_info(f,options);
    for (unsigned i=0;i<count;i++) av_dict_free(&options[i]);
    if (result<0 || mov) return result;
    return matroskaClock(f,queue,originalDuration);
}

CMVideoFormatDescriptionRef EmberCopyPlaybackFormat(const AVCodecParameters *p) {
    BOOL hevc = p->codec_id == AV_CODEC_ID_HEVC;
    BOOL vp9 = p->codec_id == AV_CODEC_ID_VP9;
    BOOL reorderHEVC = hevc && p->width<=4096 && p->height<=2304 &&
        ((p->profile==AV_PROFILE_HEVC_MAIN && p->format==AV_PIX_FMT_YUV420P) ||
         (p->profile==AV_PROFILE_HEVC_MAIN_10 && p->format==AV_PIX_FMT_YUV420P10LE));
    if ((!hevc && !vp9 && p->codec_id != AV_CODEC_ID_H264) ||
        (vp9 && (p->profile!=AV_PROFILE_VP9_0 || p->video_delay || p->format!=AV_PIX_FMT_YUV420P ||
                 p->width>1920 || p->height>1080 || p->level>41)) ||
        (p->video_delay && (p->video_delay<0 || p->video_delay>4 ||
            (hevc ? !reorderHEVC : p->format!=AV_PIX_FMT_YUV420P))) ||
        (!vp9 && (!p->extradata || p->extradata_size < (hevc ? 23 : 7) || p->extradata[0] != 1)) ||
        p->extradata_size > 1024*1024 || p->width <= 0 || p->height <= 0 ||
        p->width > 8192 || p->height > 4320 ||
        (p->format != AV_PIX_FMT_YUV420P10LE && p->format != AV_PIX_FMT_YUV420P) ||
        p->color_range == AVCOL_RANGE_JPEG || p->color_primaries == AVCOL_PRI_BT2020 ||
        p->color_trc == AVCOL_TRC_SMPTE2084 || p->color_trc == AVCOL_TRC_ARIB_STD_B67) return NULL;
    if (p->field_order!=AV_FIELD_UNKNOWN && p->field_order!=AV_FIELD_PROGRESSIVE) return NULL;
    if (p->color_space==AVCOL_SPC_BT2020_NCL || p->color_space==AVCOL_SPC_BT2020_CL ||
        av_packet_side_data_get(p->coded_side_data,p->nb_coded_side_data,AV_PKT_DATA_DOVI_CONF)) return NULL;
    CMVideoCodecType type=vp9 ? kCMVideoCodecType_VP9 : hevc ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264;
    if (vp9) VTRegisterSupplementalVideoDecoderIfAvailable(type);
    if (!VTIsHardwareDecodeSupported(type)) return NULL;
    NSData *config;
    if (vp9) {
        // WebM lacks a vpcC atom. Profile 0, up to level 4.1 (1080p60),
        // limited-range 8-bit 4:2:0, CICP values, no private payload.
        uint8_t vpcC[]={1,0,0,0,0,p->level>0?p->level:41,
            p->chroma_location==AVCHROMA_LOC_LEFT?0x80:0x82,
            p->color_primaries,p->color_trc,p->color_space,0,0};
        config=[NSData dataWithBytes:vpcC length:sizeof(vpcC)];
    } else config=[NSData dataWithBytes:p->extradata length:p->extradata_size];
    // A codec atom alone can leave the renderer guessing the matrix from
    // the picture height, even for explicitly tagged BT.709 or P3 sources.
    NSMutableDictionary *ext=[NSMutableDictionary dictionaryWithCapacity:4];
    ext[(id)kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms]=
        @{(vp9 ? @"vpcC" : hevc ? @"hvcC" : @"avcC"):config};
    CFStringRef matrix=EmberMatrix(p->color_space);
    CFStringRef primaries=EmberPrimaries(p->color_primaries);
    CFStringRef transfer=CVTransferFunctionGetStringForIntegerCodePoint(p->color_trc);
    if (matrix) ext[(id)kCMFormatDescriptionExtension_YCbCrMatrix]=(__bridge NSString *)matrix;
    if (primaries) ext[(id)kCMFormatDescriptionExtension_ColorPrimaries]=(__bridge NSString *)primaries;
    if (transfer) ext[(id)kCMFormatDescriptionExtension_TransferFunction]=(__bridge NSString *)transfer;
    CMVideoFormatDescriptionRef format=NULL;
    if (CMVideoFormatDescriptionCreate(NULL,type,p->width,p->height,(__bridge CFDictionaryRef)ext,&format)) return NULL;
    return format;
}

CMSampleBufferRef EmberCopyVideoSample(const AVPacket *p, CMVideoFormatDescriptionRef format,
                                      CMMemoryPoolRef pool, CMSampleTimingInfo timing) {
    if (p->size<=0 || !p->data) return NULL;
    size_t size=p->size;
    CFAllocatorRef allocator=pool ? CMMemoryPoolGetAllocator(pool) : kCFAllocatorDefault;
    CMBlockBufferRef buf=NULL;
    if (CMBlockBufferCreateWithMemoryBlock(NULL,NULL,size,allocator,NULL,0,size,
                                           kCMBlockBufferAssureMemoryNowFlag,&buf)) return NULL;
    CMSampleBufferRef sample=NULL;
    if (!CMBlockBufferReplaceDataBytes(p->data,buf,0,size))
        CMSampleBufferCreateReady(NULL,buf,format,1,1,&timing,1,&size,&sample);
    CFRelease(buf);
    return sample;
}
