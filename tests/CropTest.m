// Exercise the actual renderer, including non-linear IOSurfaces on Apple silicon.
#import "EmberCrop.h"
#import "ReelMedia.h"
#import <AppKit/AppKit.h>

// Warm adapter and Blood kernel only, excluding decode and UI work.
static int compareTimes(const void *a,const void *b) {
    return (*(const double *)a>*(const double *)b)-(*(const double *)a<*(const double *)b);
}
static BOOL measureCrop(size_t x,size_t y) {
    size_t w=3840,h=2160;
    CVPixelBufferRef frame=NULL;
    if (CVPixelBufferCreate(NULL,w,h,kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,NULL,&frame)) return NO;
    if (CVPixelBufferLockBaseAddress(frame,0)) { CVPixelBufferRelease(frame); return NO; }
    uint8_t *pixels=CVPixelBufferGetBaseAddressOfPlane(frame,0);
    size_t stride=CVPixelBufferGetBytesPerRowOfPlane(frame,0);
    for (size_t row=0;row<h;row++) {
        memset(pixels+stride*row,16,w);
        if (row>=y && row<h-y) memset(pixels+stride*row+x,170,w-2*x);
    }
    CVPixelBufferUnlockBaseAddress(frame,0);
    CGSize expected=CGSizeMake(2.*x/w,2.*y/h);
    BOOL ok=CGSizeEqualToSize(EmberCropForPicture(frame),expected);
    double times[101];
    for (int i=0;i<101;i++) {
        double start=CACurrentMediaTime();
        CGSize crop=EmberCropForPicture(frame);
        times[i]=(CACurrentMediaTime()-start)*1e6;
        ok&=CGSizeEqualToSize(crop,expected);
    }
    CVPixelBufferRelease(frame);
    qsort(times,101,sizeof(double),compareTimes);
    printf("3840×2160 NV12, side %zu px, top %zu px, median %.2f µs, p95 %.2f µs\n",x,y,times[50],times[95]);
    return ok;
}

static BOOL check(NSView *view, NSURL *url, CGSize expected, BOOL rotated) {
    ReelMedia *movie=[[ReelMedia alloc] initWithURL:url];
    movie.volume=0;
    movie.layer.frame=view.bounds;
    [view.layer addSublayer:movie.layer];
    double deadline=CACurrentMediaTime()+5;
    CVPixelBufferRef frame=NULL;
    while (!movie.error && CACurrentMediaTime()<deadline) {
        if (movie.ready && (frame=[movie copyPicture])) break;
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
    }
    CGSize crop=EmberCropForPicture(frame);
    NSLog(@"%@ · removed %.1f%% × %.1f%% before rotation (%ld°) %@",url.lastPathComponent,
          100*crop.width,100*crop.height,(long)movie.rotation*90,movie.error ?: @"");
    BOOL ok=frame && !movie.error && ((movie.rotation%2)==rotated) &&
            fabs(expected.width-crop.width)<.005 && fabs(expected.height-crop.height)<.005;
    CVPixelBufferRelease(frame);
    [movie close];
    [movie.layer removeFromSuperlayer];
    return ok;
}

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        if (argc<2 || argc>3) return 2;
        if (argc==3 && (!measureCrop(0,0) || !measureCrop(0,240) || !measureCrop(1380,0))) return 1;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(-5000,-5000,320,180)
            styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.contentView.wantsLayer=YES;
        [window orderBack:nil];
        NSURL *folder=[NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        if (!check(window.contentView,[folder URLByAppendingPathComponent:@"letterbox.mp4"],CGSizeMake(0,.2),NO) ||
            !check(window.contentView,[folder URLByAppendingPathComponent:@"pillarbox.mp4"],CGSizeMake(.7,0),NO) ||
            !check(window.contentView,[folder URLByAppendingPathComponent:@"rotated.mp4"],CGSizeMake(.7,0),YES) ||
            !check(window.contentView,[folder URLByAppendingPathComponent:@"plain.mp4"],CGSizeZero,NO)) return 1;
        NSLog(@"PASS crop on displayed pictures, including a rotated phone video");
    }
}
