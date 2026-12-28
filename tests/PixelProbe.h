// Test builds only. Compare the decoder's original samples to every visible
// component of the actual locked display surface, including odd row ends.
#import <libavutil/frame.h>
static atomic_uint_fast64_t verifiedSamples, verifiedLowBits;

void inspectPixels(const AVFrame *frame, CVPixelBufferRef pixels) {
    const BOOL ten = frame->format == AV_PIX_FMT_YUV420P10LE;
    if (!ten && frame->format != AV_PIX_FMT_YUV420P && frame->format != AV_PIX_FMT_YUVJ420P) return;
    BOOL full = frame->color_range == AVCOL_RANGE_JPEG || frame->format == AV_PIX_FMT_YUVJ420P;
    OSType expected = ten ? (full ? kCVPixelFormatType_420YpCbCr10BiPlanarFullRange :
                                    kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
                          : (full ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange :
                                    kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange);
    if (CVPixelBufferGetPixelFormatType(pixels) != expected) abort();
    uint64_t total = 0, low = 0;
    for (int plane=0; plane<3; plane++) {
        const uint8_t *packed = CVPixelBufferGetBaseAddressOfPlane(pixels,plane!=0);
        size_t pitch = CVPixelBufferGetBytesPerRowOfPlane(pixels,plane!=0);
        int w = plane ? (frame->width+1)/2 : frame->width;
        int h = plane ? (frame->height+1)/2 : frame->height;
        for (int y=0; y<h; y++) {
            const uint8_t *src = frame->data[plane] + (ptrdiff_t)y*frame->linesize[plane];
            const uint8_t *dst = packed + y*pitch;
            for (int x=0; x<w; x++) {
                int off = plane ? 2*x+plane-1 : x;
                unsigned sample = ten ? ((const uint16_t *)src)[x] : src[x];
                unsigned actual = ten ? ((const uint16_t *)dst)[off] : dst[off];
                if (actual != (ten ? sample<<6 : sample)) {
                    fprintf(stderr,"pixel mismatch plane=%d x=%d y=%d source=%u packed=%u\n",
                            plane,x,y,sample,actual);
                    abort();
                }
                low += ten && (sample&3);
                total++;
            }
        }
    }
    verifiedSamples += total;
    verifiedLowBits += low;
}
