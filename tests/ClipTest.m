#import "EmberClip.h"

#define CHECK(expr) do { if (!(expr)) { NSLog(@"FAIL %s at line %d",#expr,__LINE__); exit(1); } } while (0)

static NSString *exportClip(NSURL *source, NSURL *output, int64_t start, int64_t end, BOOL cancel) {
    EmberClip *clip=[EmberClip new];
    __block BOOL finished=NO;
    __block NSString *error=nil;
    [clip exportSource:source to:output startMS:start endMS:end completion:^(BOOL cancelled, NSString *message) {
        CHECK(NSThread.isMainThread && !finished && cancelled==cancel);
        error=message;
        finished=YES;
    }];
    CHECK(!finished);
    if (cancel) { [clip cancel]; [clip cancel]; }
    NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:10];
    while (!finished && limit.timeIntervalSinceNow>0) {
        @autoreleasepool {
            [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.005]];
        }
    }
    CHECK(finished);
    return error;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc!=2) return 2;
        NSURL *dir=[NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        NSURL *source=[dir URLByAppendingPathComponent:@"source.mp4"];
        NSURL *output=[dir URLByAppendingPathComponent:@"cut.mov"];
        NSURL *alias=[dir URLByAppendingPathComponent:@"alias.mov"];
        NSFileManager *fm=NSFileManager.defaultManager;
        NSData *original=[NSData dataWithContentsOfURL:source];
        CHECK(original.length>0);
        CHECK([fm linkItemAtURL:source toURL:alias error:nil]);
        CHECK(exportClip(source,alias,0,1000,NO));
        CHECK(exportClip(alias,alias,0,1000,NO));
        CHECK([fm removeItemAtURL:alias error:nil]);
        CHECK([fm createSymbolicLinkAtURL:alias withDestinationURL:source error:nil]);
        CHECK(exportClip(source,alias,0,1000,NO));
        CHECK(exportClip(source,output,-1,100,NO));
        CHECK(exportClip(source,output,1000,1000,NO));
        CHECK(exportClip(source,output,30000,33000,NO));
        CHECK(exportClip(source,[dir URLByAppendingPathComponent:@"wrong.mp4"],0,1000,NO));
        CHECK(exportClip([source URLByAppendingPathExtension:@"mkv"],output,0,1000,NO));
        CHECK(![fm fileExistsAtPath:output.path]);
        NSData *existing=[@"Previous output" dataUsingEncoding:NSUTF8StringEncoding];
        CHECK([existing writeToURL:output atomically:YES]);
        CHECK(!exportClip(source,output,0,3000,YES));
        CHECK([[NSData dataWithContentsOfURL:output] isEqual:existing]);
        NSURL *bad=[dir URLByAppendingPathComponent:@"bad.mov"];
        CHECK(exportClip(output,bad,0,1000,NO));
        CHECK(![fm fileExistsAtPath:bad.path]);
        for (NSString *name in @[@"source.mp4",@"portrait.m4v"]) {
            NSURL *input=[dir URLByAppendingPathComponent:name];
            NSURL *dest=[name isEqual:@"source.mp4"] ? output : [dir URLByAppendingPathComponent:@"portrait.mov"];
            NSDate *began=[NSDate date];
            NSString *error=exportClip(input,dest,1250,3750,NO);
            if (error) NSLog(@"%@",error);
            CHECK(!error && [fm fileExistsAtPath:dest.path]);
            NSLog(@"%@ → %@ in %.1f ms",name,dest.lastPathComponent,-began.timeIntervalSinceNow*1000);
        }
        NSURL *tail=[dir URLByAppendingPathComponent:@"tail.mov"];
        CHECK(!exportClip(output,tail,1250,5000,NO));
        CHECK([[NSData dataWithContentsOfURL:source] isEqual:original]);
        NSLog(@"PASS clip cancellation, replacement, input validation and protection of original");
    }
    return 0;
}
