// Read actual renderer output, including after a seek. These checks exercise
// signal metadata, pixel layout and luma, not the panel's tone mapping.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <stdatomic.h>
#import "ReelMedia.h"
#import "VideoColor.h"

static atomic_uint buffered;
static atomic_uint_fast64_t fullSamples;
void measure(const char *event) {
    if (!strcmp(event,"buffered")) ++buffered;
}

// Full-range 4:2:2 JPEG luma must survive the 4:2:0 conversion without
// being reduced to video range and then marked full again.
void inspectPixels(const AVFrame *f,CVPixelBufferRef pixels) {
    if (f->format!=AV_PIX_FMT_YUVJ422P &&
        !(f->format==AV_PIX_FMT_YUV422P && f->color_range==AVCOL_RANGE_JPEG)) return;
    const uint8_t *y=CVPixelBufferGetBaseAddressOfPlane(pixels,0);
    size_t stride=CVPixelBufferGetBytesPerRowOfPlane(pixels,0);
    for (int row=0;row<f->height;row++) {
        if (memcmp(y+row*stride,f->data[0]+(ptrdiff_t)row*f->linesize[0],f->width)) {
            fprintf(stderr,"FAIL full-range luma mismatch on row %d\n",row);
            abort();
        }
    }
    fullSamples+=(uint64_t)f->height*f->width;
}

static CVPixelBufferRef nextBuffer(ReelMedia *m,unsigned previous,CVPixelBufferRef old) CF_RETURNS_RETAINED;
static CVPixelBufferRef nextBuffer(ReelMedia *m,unsigned previous,CVPixelBufferRef old) {
    double deadline=CACurrentMediaTime()+5;
    while (!m.error && CACurrentMediaTime()<deadline) @autoreleasepool {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
        if (!m.ready || buffered<=previous) continue;
        CVPixelBufferRef picture=[m copyPicture];
        if (!picture) continue;
        if (picture!=old) return picture;
        CVPixelBufferRelease(picture);
    }
    return NULL;
}

static bool has(CVPixelBufferRef p,CFStringRef key,CFTypeRef value) {
    CFTypeRef actual=CVBufferCopyAttachment(p,key,NULL);
    bool matched=actual && CFEqual(actual,value);
    if (!matched) NSLog(@"Unexpected %@ = %@ (expected %@)",key,actual,value);
    if (actual) CFRelease(actual);
    return matched;
}

static bool check(CVPixelBufferRef p,NSString *file) {
    if (!p || CVPixelBufferGetWidth(p)!=320 || CVPixelBufferGetHeight(p)!=180) return false;
    OSType type=CVPixelBufferGetPixelFormatType(p);
    if ([file isEqual:@"Full.mov"])
        return type==kCVPixelFormatType_420YpCbCr8BiPlanarFullRange &&
            has(p,kCVImageBufferYCbCrMatrixKey,kCVImageBufferYCbCrMatrix_ITU_R_601_4) && fullSamples>0;
    bool p3=[file hasPrefix:@"P3"], hdr=[file hasPrefix:@"HDR10"];
    if (p3 || [file isEqual:@"SDR.mp4"])
        return has(p,kCVImageBufferColorPrimariesKey,p3 ? kCVImageBufferColorPrimaries_P3_D65 : kCVImageBufferColorPrimaries_ITU_R_709_2) &&
               has(p,kCVImageBufferTransferFunctionKey,p3 ? kCVImageBufferTransferFunction_sRGB : kCVImageBufferTransferFunction_ITU_R_709_2) &&
               has(p,kCVImageBufferYCbCrMatrixKey,kCVImageBufferYCbCrMatrix_ITU_R_709_2);
    if (type!=kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange &&
        type!=kCVPixelFormatType_Lossless_420YpCbCr10PackedBiPlanarVideoRange &&
        type!=kCVPixelFormatType_Lossy_420YpCbCr10PackedBiPlanarVideoRange) return false;
    CFStringRef transfer=[file hasPrefix:@"HLG"] ? kCVImageBufferTransferFunction_ITU_R_2100_HLG :
                                                kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ;
    if (!has(p,kCVImageBufferYCbCrMatrixKey,kCVImageBufferYCbCrMatrix_ITU_R_2020) ||
        !has(p,kCVImageBufferColorPrimariesKey,kCVImageBufferColorPrimaries_ITU_R_2020) ||
        !has(p,kCVImageBufferTransferFunctionKey,transfer)) return false;
    if (!hdr) return true;
    const uint8_t mastering[]={0x33,0xc2,0x86,0xc4,0x1d,0x4c,0x0b,0xb8,0x84,0xd0,0x3e,0x80,
        0x3d,0x13,0x40,0x42,0x00,0x98,0x96,0x80,0x00,0x00,0x00,0x32};
    const uint8_t light[]={0x03,0xe8,0x01,0x90};
    return has(p,kCVImageBufferMasteringDisplayColorVolumeKey,
               (__bridge CFDataRef)[NSData dataWithBytes:mastering length:sizeof(mastering)]) &&
           has(p,kCVImageBufferContentLightLevelInfoKey,
               (__bridge CFDataRef)[NSData dataWithBytes:light length:sizeof(light)]);
}

int main(int argc,char **argv) {
    if (argc!=2) return 2;
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(-5000,-5000,320,180)
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView.wantsLayer=YES;
        [window orderBack:nil];
        NSArray *files=@[@"SDR.mp4",@"P3.mp4",@"P3.mkv",@"HDR10.mp4",@"PQ.mkv",@"HLG.mkv",@"Full.mov"];
        NSArray *labels=@[@"BT.709 · SDR",@"P3 D65 · sRGB",@"P3 D65 · sRGB",@"BT.2020 · HDR PQ",
                          @"BT.2020 · HDR PQ",@"BT.2020 · HDR HLG",@"Unspecified"];
        int failures=0;
        puts("clip,declared_color,opening,seek,full_range_luma_samples,status");
        for (NSUInteger i=0;i<files.count;i++) @autoreleasepool {
            NSString *file=files[i];
            NSURL *url=[NSURL fileURLWithPath:[@(argv[1]) stringByAppendingPathComponent:file]];
            buffered=0;
            fullSamples=0;
            ReelMedia *m=[[ReelMedia alloc] initWithURL:url];
            m.volume=0;
            m.layer.frame=window.contentView.bounds;
            [window.contentView.layer addSublayer:m.layer];
            CVPixelBufferRef first=nextBuffer(m,0,NULL);
            bool opening=check(first,file);
            unsigned previous=buffered;
            if (first) [m seek:.875];
            CVPixelBufferRef second=first ? nextBuffer(m,previous,first) : NULL;
            bool sought=check(second,file) && fabs(m.time-.875)<.01;
            bool success=opening && sought && [m.colorDescription isEqual:labels[i]];
            printf("%s,%s,%d,%d,%llu,%s\n",file.UTF8String,m.colorDescription.UTF8String,opening,sought,
                   (unsigned long long)atomic_load(&fullSamples), success ? "pass":"fail");
            if (!success) { NSLog(@"FAIL %@ %@",file,m.error); ++failures; }
            if (first) CVPixelBufferRelease(first);
            if (second) CVPixelBufferRelease(second);
            [m close];
            [m.layer removeFromSuperlayer];
        }
        return failures!=0;
    }
}
