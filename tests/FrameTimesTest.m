#import "EmberFrameTimes.h"

#define CHECK(x) do { if (!(x)) { NSLog(@"FAIL %s @ %d",#x,__LINE__); exit(1); } } while (0)

static double resolve(EmberFrameTimes *times, double from, NSInteger step) {
    __block BOOL returned=NO;
    __block double actual=-1;
    [times resolve:from step:step completion:^(double target){
        CHECK(NSThread.isMainThread && !returned);
        actual=target;
        returned=YES;
    }];
    NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:5];
    while (!returned && limit.timeIntervalSinceNow>0)
        @autoreleasepool { [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]]; }
    CHECK(returned);
    return actual;
}

static void verify(EmberFrameTimes *times, double from, NSInteger step, double expected) {
    double actual=resolve(times,from,step);
    if (fabs(actual-expected)>.000002) {
        NSLog(@"FAIL %.6f step %ld, expected %.6f, got %.6f",from,step,expected,actual);
        exit(1);
    }
}
// A new reader for each two-hour file. Include the cold lookup in total
// time. Successive probes land in different GOPs, then step by one frame
// from the resolved position. Timings include delivery on the main thread.
static void benchmark(NSURL *url) {
    EmberFrameTimes *times=[[EmberFrameTimes alloc] initWithURL:url];
    double start=NSProcessInfo.processInfo.systemUptime;
    double elapsed=0,local=0;
    int64_t checksum=0;
    for (int i=0;i<48;i++) @autoreleasepool {
        double from=10+(i*353)%7170+.013;
        double a=NSProcessInfo.processInfo.systemUptime;
        double snapped=resolve(times,from,0);
        double b=NSProcessInfo.processInfo.systemUptime;
        double next=resolve(times,snapped,1);
        double c=NSProcessInfo.processInfo.systemUptime;
        CHECK(snapped>=0 && snapped<=from && next>from);
        checksum+=llround(snapped*1000000)+llround(next*1000000);
        elapsed+=b-a;
        local+=c-b;
    }
    [times cancel];
    printf("%s 48 random snaps %.3f ms, 48 adjacent steps %.3f ms, total %.3f ms, checksum %lld\n",
        url.lastPathComponent.UTF8String,elapsed*1000,local*1000,(NSProcessInfo.processInfo.systemUptime-start)*1000,checksum);
}

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        if (argc==4 && !strcmp(argv[1],"--bench")) {
            for (int i=2;i<argc;++i) benchmark([NSURL fileURLWithPath:@(argv[i])]);
            return 0;
        }
        CHECK(argc==3);
        NSURL *url=[NSURL fileURLWithPath:@(argv[1])];
        NSString *text=[NSString stringWithContentsOfFile:@(argv[2]) encoding:NSUTF8StringEncoding error:nil];
        NSArray *reference=[[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                             componentsSeparatedByString:@"\n"];
        NSUInteger end=reference.count-1;
        CHECK(end>500 && [reference[72] doubleValue]-[reference[71] doubleValue]>4);
        EmberFrameTimes *times=[[EmberFrameTimes alloc] initWithURL:url];
        for (NSUInteger i=0;i<64;i++)
            [times resolve:.12*i step:1 completion:^(double t){ CHECK(NO); }];
        verify(times,6.99,0,[reference[71] doubleValue]);
        verify(times,6.99,1,[reference[72] doubleValue]);
        verify(times,6.99,-1,[reference[70] doubleValue]);
        verify(times,[reference[72] doubleValue],-1,[reference[71] doubleValue]);
        verify(times,[reference[76] doubleValue],-64,[reference[12] doubleValue]);
        verify(times,[reference[180] doubleValue],64,[reference[244] doubleValue]);
        verify(times,0,-1,0);
        verify(times,28.5,1,[reference[end] doubleValue]);
        // Alternate distant lookups on one reader, including a jump
        // back to the initial packet and a return from the end of file.
        for (NSUInteger i=0;i<24;i++) {
            NSUInteger target=1+(i*257)%(end-1);
            double middle=([reference[target] doubleValue]+[reference[target+1] doubleValue])*.5;
            verify(times,middle,0,[reference[target] doubleValue]);
            verify(times,middle,-1,[reference[target-1] doubleValue]);
            verify(times,middle,1,[reference[target+1] doubleValue]);
        }
        for (NSUInteger i=0;i<end;i++)
            verify(times,[reference[i] doubleValue],1,[reference[i+1] doubleValue]);
        for (NSUInteger i=end;i>0;i--)
            verify(times,[reference[i] doubleValue],-1,[reference[i-1] doubleValue]);
        verify(times,NAN,0,-1);
        [times resolve:0 step:1 completion:^(double t){ CHECK(NO); }];
        [times cancel];
        EmberFrameTimes *missing=[[EmberFrameTimes alloc] initWithURL:[url URLByAppendingPathExtension:@"missing"]];
        verify(missing,0,0,-1);
        [missing cancel];
        NSLog(@"PASS %@, %lu decoded frame boundaries, VFR hold, backwards, stale requests and cancellation",url.lastPathComponent,end+1);
    }
    return 0;
}
