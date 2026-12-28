#pragma once
#import <Foundation/Foundation.h>
#import <CoreVideo/CoreVideo.h>
#import <libavcodec/avcodec.h>
#import <libavutil/mastering_display_metadata.h>

// CICP 5 and 6 use the same 601 matrix, and 7 and 6 share primaries.
// Core Video may return an opaque "YCbCrMatrix#5" instead of its 601 key.
static inline CFStringRef EmberMatrix(int code) {
    return CVYCbCrMatrixGetStringForIntegerCodePoint(code==AVCOL_SPC_BT470BG ? AVCOL_SPC_SMPTE170M : code);
}

static inline CFStringRef EmberPrimaries(int code) {
    return CVColorPrimariesGetStringForIntegerCodePoint(code==AVCOL_PRI_SMPTE240M ? AVCOL_PRI_SMPTE170M : code);
}

// These labels describe the file. Output depends on the display and the
// renderer, and a PQ transfer curve alone does not prove HDR10 conformance.
static inline NSString *EmberSourceColor(int primary, int transfer) {
    NSString *name=nil, *curve=nil;
    switch (primary) {
        case AVCOL_PRI_BT709: name=@"BT.709"; break;
        case AVCOL_PRI_BT2020: name=@"BT.2020"; break;
        case AVCOL_PRI_SMPTE431: name=@"DCI-P3"; break;
        case AVCOL_PRI_SMPTE432: name=@"P3 D65"; break;
        case AVCOL_PRI_SMPTE170M: case AVCOL_PRI_SMPTE240M: name=@"SMPTE C"; break;
        case AVCOL_PRI_BT470BG: name=@"BT.470 BG"; break;
    }
    switch (transfer) {
        case AVCOL_TRC_SMPTE2084: curve=@"HDR PQ"; break;
        case AVCOL_TRC_ARIB_STD_B67: curve=@"HDR HLG"; break;
        case AVCOL_TRC_IEC61966_2_1: curve=@"sRGB"; break;
        case AVCOL_TRC_LINEAR: curve=@"Linear"; break;
        case AVCOL_TRC_BT709: case AVCOL_TRC_BT2020_10: case AVCOL_TRC_BT2020_12:
        case AVCOL_TRC_SMPTE170M: curve=@"SDR"; break;
    }
    if (name && curve) return [NSString stringWithFormat:@"%@ · %@",name,curve];
    return name ?: curve ?: @"Unspecified";
}

static inline const void *EmberHDRPayload(const AVFrame *f, const AVCodecParameters *p,
        enum AVFrameSideDataType frameType, enum AVPacketSideDataType packetType, size_t size) {
    for (int i=0; i<f->nb_side_data; i++) {
        AVFrameSideData *entry=f->side_data[i];
        if (entry->type==frameType && entry->size>=size) return entry->data;
    }
    const AVPacketSideData *entry=av_packet_side_data_get(p->coded_side_data,p->nb_coded_side_data,packetType);
    return entry && entry->size>=size ? entry->data : NULL;
}

// Core Video takes the big-endian HEVC SEI payload. The FFmpeg representation
// uses arbitrary rational units and RGB order, while the wire order is GBR.
static inline bool EmberMasteringBytes(const AVMasteringDisplayMetadata *m, uint8_t bytes[24]) {
    if (!m || !m->has_primaries || !m->has_luminance) return false;
    for (int i=0; i<8; i++) {
        AVRational r=i<6 ? m->display_primaries[(i/2+1)%3][i%2] : m->white_point[i%2];
        if (r.num<0 || r.den<=0 || r.num>r.den) return false;
        uint16_t be=CFSwapInt16HostToBig((uint16_t)llround(av_q2d(r)*50000));
        memcpy(bytes+2*i,&be,sizeof(be));
    }
    if (m->max_luminance.den<=0 || m->min_luminance.den<=0) return false;
    double high=av_q2d(m->max_luminance), low=av_q2d(m->min_luminance);
    if (high<=low || low<0 || high>10000) return false;
    uint32_t luminance[]={CFSwapInt32HostToBig((uint32_t)llround(high*10000)),
                          CFSwapInt32HostToBig((uint32_t)llround(low*10000))};
    memcpy(bytes+16,luminance,sizeof(luminance));
    return true;
}

// HDR10 static metadata normally repeats on every picture. Share the immutable
// payload until its bytes change. Never attach a previous picture's metadata
// when this picture has none.
static inline void EmberAttachHDR(CVPixelBufferRef pixels, const AVFrame *f,
        const AVCodecParameters *p, NSData *__strong *mastering, NSData *__strong *light) {
    const AVMasteringDisplayMetadata *m=EmberHDRPayload(f,p,AV_FRAME_DATA_MASTERING_DISPLAY_METADATA,
        AV_PKT_DATA_MASTERING_DISPLAY_METADATA,sizeof(*m));
    uint8_t bytes[24];
    if (EmberMasteringBytes(m,bytes)) {
        if (!*mastering || memcmp((*mastering).bytes,bytes,sizeof(bytes)))
            *mastering=[NSData dataWithBytes:bytes length:sizeof(bytes)];
        CVBufferSetAttachment(pixels,kCVImageBufferMasteringDisplayColorVolumeKey,
            (__bridge CFDataRef)*mastering,kCVAttachmentMode_ShouldPropagate);
    }
    const AVContentLightMetadata *l=EmberHDRPayload(f,p,AV_FRAME_DATA_CONTENT_LIGHT_LEVEL,
        AV_PKT_DATA_CONTENT_LIGHT_LEVEL,sizeof(*l));
    if (l && l->MaxCLL<=UINT16_MAX && l->MaxFALL<=UINT16_MAX) {
        uint16_t be[]={CFSwapInt16HostToBig(l->MaxCLL),CFSwapInt16HostToBig(l->MaxFALL)};
        if (!*light || memcmp((*light).bytes,be,sizeof(be)))
            *light=[NSData dataWithBytes:be length:sizeof(be)];
        CVBufferSetAttachment(pixels,kCVImageBufferContentLightLevelInfoKey,
            (__bridge CFDataRef)*light,kCVAttachmentMode_ShouldPropagate);
    }
}

static inline void EmberTagPicture(CVPixelBufferRef pixels, const AVFrame *f,
        const AVCodecParameters *p, NSData *__strong *mastering, NSData *__strong *light) {
    int matrix=f->colorspace==AVCOL_SPC_UNSPECIFIED ? p->color_space : f->colorspace;
    int primaries=f->color_primaries==AVCOL_PRI_UNSPECIFIED ? p->color_primaries : f->color_primaries;
    int transfer=f->color_trc==AVCOL_TRC_UNSPECIFIED ? p->color_trc : f->color_trc;
    BOOL hardware=f->format==AV_PIX_FMT_VIDEOTOOLBOX;
    if (!hardware) {
        // Our pool can be reused across a signal change. Clear the metadata
        // from the last frame without touching VideoToolbox-owned attachments.
        CVBufferRemoveAllAttachments(pixels);
        if (matrix==AVCOL_SPC_UNSPECIFIED)
            matrix=f->height<720 ? AVCOL_SPC_SMPTE170M : AVCOL_SPC_BT709;
    }
    CFStringRef values[]={EmberMatrix(matrix),EmberPrimaries(primaries),
        CVTransferFunctionGetStringForIntegerCodePoint(transfer)};
    CFStringRef keys[]={kCVImageBufferYCbCrMatrixKey,kCVImageBufferColorPrimariesKey,
                        kCVImageBufferTransferFunctionKey};
    BOOL changed=NO;
    for (int i=0; i<3; ++i) if (values[i]) {
        if (hardware) {
            CFTypeRef old=CVBufferCopyAttachment(pixels,keys[i],NULL);
            BOOL same=old && CFEqual(old,values[i]);
            if (old) CFRelease(old);
            if (same) continue;
            changed=YES;
        }
        CVBufferSetAttachment(pixels,keys[i],values[i],kCVAttachmentMode_ShouldPropagate);
    }
    // A derived color space for a different set of primaries/transfer can
    // override the corrected attachments when Core Image reads this buffer.
    if (changed) CVBufferRemoveAttachment(pixels,kCVImageBufferCGColorSpaceKey);
    if (transfer==AVCOL_TRC_SMPTE2084 || transfer==AVCOL_TRC_ARIB_STD_B67)
        EmberAttachHDR(pixels,f,p,mastering,light);
}
