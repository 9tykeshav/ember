// Exercise the actual independent timeline reader without playing a movie.
// Include reader creation, decoder startup and sync frame caching. Convert
// the resulting NSImages for comparison only after timing has stopped.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <libproc.h>
#import <sys/resource.h>
#import "EmberThumb.h"

static uint64_t footprint(void) {
    struct rusage_info_v2 r;
    if (proc_pid_rusage(getpid(),RUSAGE_INFO_V2,(rusage_info_t *)&r)) exit(2);
    return r.ri_phys_footprint;
}

static void pixels(NSImage *image,FILE *output) {
    uint8_t rgba[90*160*4];
    CGColorSpaceRef cs=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx=CGBitmapContextCreate(rgba,160,90,8,160*4,cs,(CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    if (!ctx) exit(3);
    CGImageRef still=[image CGImageForProposedRect:NULL context:nil hints:nil];
    if (!still || !CGImageGetWidth(still) || CGImageGetWidth(still)>320 || CGImageGetHeight(still)>180) exit(4);
    CGContextDrawImage(ctx,CGRectMake(0,0,160,90),still);
    CGContextRelease(ctx);
    if (fwrite(rgba,1,sizeof(rgba),output)!=sizeof(rgba)) exit(5);
}

int main(int argc,char **argv) {
    if (argc!=3) return 1;
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSURL *url=[NSURL fileURLWithPath:@(argv[1])];
        NSMutableArray *images=[NSMutableArray array];
        uint64_t start=footprint(), high=start, work=clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID);
        double t=CACurrentMediaTime(), first=0;
        EmberThumb *thumb=[[EmberThumb alloc] initWithURL:url];
        for (int i=0;i<12;i++) {
            __block BOOL done=NO;
            [thumb request:.25+.5*i completion:^(NSImage *im){
                if (im) [images addObject:im];
                done=YES;
            }];
            if (!done) CFRunLoopRunInMode(kCFRunLoopDefaultMode,3,true);
            while (!done && CACurrentMediaTime()-t<5) CFRunLoopRunInMode(kCFRunLoopDefaultMode,.01,true);
            if (!done || images.count!=(NSUInteger)i+1) return 6;
            if (!i) first=(CACurrentMediaTime()-t)*1000;
            uint64_t current=footprint();
            high=MAX(high,current);
        }
        double total=(CACurrentMediaTime()-t)*1000;
        work=clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)-work;
        [thumb close];
        FILE *out=fopen(argv[2],"wb");
        if (!out) return 7;
        for (NSImage *im in images) pixels(im,out);
        fclose(out);
        printf("%.3f,%.3f,%.3f,%.3f,%.3f,%lu\n",first,total,work/1e6,high/1e6,(high-start)/1e6,
               (unsigned long)[NSSet setWithArray:images].count);
    }
    return 0;
}
