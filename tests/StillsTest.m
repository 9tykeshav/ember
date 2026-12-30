#import <Cocoa/Cocoa.h>
#import "EmberStills.h"

#define CHECK(x) do { if (!(x)) { NSLog(@"FAIL %s @ %d",#x,__LINE__);exit(1); } } while (0)

static void waitUntil(BOOL (^done)(void)) {
    NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:10];
    while (!done() && limit.timeIntervalSinceNow>0)
        @autoreleasepool { [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.002]]; }
    CHECK(done());
}
static NSBitmapImageRep *readPNG(NSURL *url) {
    NSData *data=[NSData dataWithContentsOfURL:url];
    CHECK(data.length>8 && !memcmp(data.bytes,"\211PNG\r\n\032\n",8));
    return [NSBitmapImageRep imageRepWithData:data];
}
static void verifyFrame(NSURL *root,EmberStills *stills) {
    CVPixelBufferRef pixels=NULL;
    CHECK(!CVPixelBufferCreate(NULL,1920,1080,kCVPixelFormatType_32BGRA,NULL,&pixels));
    CVPixelBufferLockBaseAddress(pixels,0);
    memset(CVPixelBufferGetBaseAddress(pixels),255,CVPixelBufferGetDataSize(pixels));
    CVPixelBufferUnlockBaseAddress(pixels,0);
    CIImage *portrait=[EmberStills picture:pixels angle:1];
    CVPixelBufferRelease(pixels);
    NSURL *keep=[root URLByAppendingPathComponent:@"Frame 0001.png"];
    NSData *old=[@"Keep me" dataUsingEncoding:NSUTF8StringEncoding];
    CHECK([old writeToURL:keep atomically:YES]);
    __block NSUInteger returned=0;
    for (NSString *name in @[@"Frame 0002.png",@"Frame 0003.png",@"custom.png"]) {
        BOOL numbered=[name hasPrefix:@"Frame "];
        [stills save:portrait to:numbered?root:[root URLByAppendingPathComponent:name] numbered:numbered
           completion:^(NSURL *file,NSString *error) {
            CHECK(NSThread.isMainThread && !error && [name isEqual:file.lastPathComponent]);
            NSBitmapImageRep *picture=readPNG(file);
            CHECK(picture.pixelsWide==1080 && picture.pixelsHigh==1920);
            returned++;
        }];
    }
    CHECK(!returned && stills.busy);
    waitUntil(^BOOL{ return returned==3; });
    CHECK(!stills.busy && [[NSData dataWithContentsOfURL:keep] isEqual:old]);
    NSLog(@"PASS full-resolution rotated PNG, bounded capture queue, exclusive numbered saves");
}
static void verifySheet(NSURL *root,EmberStills *stills,NSString *ext,NSInteger angle) {
    __block BOOL done=NO;
    NSDate *started=[NSDate date];
    NSURL *input=[root URLByAppendingPathComponent:[@"source." stringByAppendingString:ext]];
    NSURL *out=[root URLByAppendingPathComponent:[NSString stringWithFormat:@"sheet-%@-%ld.png",ext,angle]];
    NSArray *samples=@[@"250|00:00.250",@"750|00:00.750",@"1250|00:01.250",@"3750|00:03.750"];
    [stills sheet:samples from:input angle:angle to:out completion:^(NSURL *file,NSString *error){
        CHECK(NSThread.isMainThread && !error && [file isEqual:out]);
        NSLog(@"%@ %@ contact sheet %.1f ms",ext,angle?@"portrait":@"landscape",-started.timeIntervalSinceNow*1000);
        NSBitmapImageRep *sheet=readPNG(file);
        CHECK((sheet.pixelsWide>sheet.pixelsHigh)==!angle);
        // Source frames are red, green, blue and white. The first three
        // timestamps share a keyframe. The last timestamp requires a seek.
        for (int i=0;i<4;i++) {
            NSColor *pixel=[sheet colorAtX:sheet.pixelsWide*(1+2*(i%2))/4 y:sheet.pixelsHigh*(1+2*(i/2))/4];
            pixel=[pixel colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
            CHECK((pixel.redComponent>.65)==(i==0 || i==3));
            CHECK((pixel.greenComponent>.65)==(i==1 || i==3));
            CHECK((pixel.blueComponent>.65)==(i==2 || i==3));
        }
        done=YES;
    }];
    CHECK(!done);
    waitUntil(^BOOL{ return done; });
}

// Optional repeatable timing on the 2-hour fixtures from make-long.sh.
// Each pass reopens the input and includes PNG encoding and the write.
static void timeLongSheets(NSURL *root,NSURL *fixtures,EmberStills *stills) {
    NSMutableArray *samples=[NSMutableArray array];
    for (int i=0;i<12;i++) {
        int min=5+i*10;
        [samples addObject:[NSString stringWithFormat:@"%d|%d:%02d:00.000",min*60000,min/60,min%60]];
    }
    for (int run=1;run<=3;run++) for (NSString *name in @[@"Long.mp4",@"Long.mkv"]) {
        __block BOOL done=NO;
        NSURL *input=[fixtures URLByAppendingPathComponent:name];
        NSURL *out=[root URLByAppendingPathComponent:@"long.png"];
        NSTimeInterval start=NSProcessInfo.processInfo.systemUptime;
        [stills sheet:samples from:input angle:0 to:out completion:^(NSURL *file,NSString *error) {
            CHECK(!error && [file isEqual:out]);
            double ms=(NSProcessInfo.processInfo.systemUptime-start)*1000;
            CHECK(readPNG(file).pixelsWide==1500);
            NSLog(@"%@ 12-tile PNG run %d %.1f ms",name,run,ms);
            done=YES;
        }];
        waitUntil(^BOOL{ return done; });
    }
}

int main(int argc,char **argv) {
    @autoreleasepool {
        CHECK(argc==2 || argc==3);
        NSURL *root=[NSURL fileURLWithPath:@(argv[1]) isDirectory:YES];
        EmberStills *stills=[EmberStills new];
        verifyFrame(root,stills);
        verifySheet(root,stills,@"mp4",0);
        verifySheet(root,stills,@"mkv",1);
        verifySheet(root,stills,@"webm",0);
        NSLog(@"PASS contact sheets sample actual frames within the same GOP and across seeks");
        if (argc==3) timeLongSheets(root,[NSURL fileURLWithPath:@(argv[2]) isDirectory:YES],stills);
    }
}
