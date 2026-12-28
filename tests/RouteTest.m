// clang -Oz -fobjc-arc -mmacosx-version-min=15.0 -Inative tests/RouteTest.m native/EmberRoute.m \
//   -framework Cocoa -framework QuartzCore -framework AVKit -framework AVFoundation -framework CoreMedia -o build/route-test
// build/route-test build/fixtures/Orbit.mp4
#import "EmberRoute.h"
#import <AVKit/AVKit.h>

static BOOL waitFor(BOOL (^condition)(void)) {
    NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:6];
    while (limit.timeIntervalSinceNow>0) {
        if (condition()) return YES;
        @autoreleasepool {
            [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
        }
    }
    return NO;
}

static id control(NSWindow *window, Class cls) {
    for (NSView *view in window.attachedSheet.contentView.subviews)
        if ([view isKindOfClass:cls]) return view;
    return nil;
}

#define CHECK(expr) do { if (!(expr)) { NSLog(@"FAIL %s at line %d, error %@",#expr,__LINE__,error); return 1; } } while (0)

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc!=2) return 2;
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(-8000,-8000,800,550)
            styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        [window orderBack:nil];
        NSURL *movie=[NSURL fileURLWithPath:@(argv[1])];
        EmberRoute *route=[EmberRoute new];
        __block NSString *error=nil;
        __block double time=0;
        __block BOOL playing=NO;
        __block int calls=0;
        void (^done)(double,BOOL,NSString *)=^(double t,BOOL p,NSString *s) {
            calls++; time=t; playing=p; error=s;
        };
        // This test never opens the picker or selects a route.
        [route presentIn:window url:[movie URLByAppendingPathExtension:@"mkv"] time:3.2
                   volume:0 rate:1 playing:YES completion:done];
        CHECK(calls==1 && error && playing && time==3.2 && !window.attachedSheet);
        [route presentIn:window url:[movie URLByAppendingPathExtension:@"missing.mp4"] time:1.5
                   volume:0 rate:1 playing:NO completion:done];
        CHECK(waitFor(^BOOL{ return calls==2 && !window.attachedSheet; }));
        CHECK(error && !playing && time==1.5);
        [route presentIn:window url:movie time:2 volume:0 rate:1 playing:YES completion:done];
        [route close];
        [route close];
        CHECK(waitFor(^BOOL{ return !window.attachedSheet; }));
        CHECK(calls==3 && !error && playing && time==2);
        [route presentIn:window url:movie time:2.25 volume:0 rate:1.25 playing:NO completion:done];
        CHECK(waitFor(^BOOL{ return calls>3 || [control(window,AVPlayerView.class) player]!=nil; }));
        AVPlayerView *view=control(window,AVPlayerView.class);
        AVRoutePickerView *picker=control(window,AVRoutePickerView.class);
        AVPlayer *player=view.player;
        CHECK(calls==3 && player && player.muted && !player.externalPlaybackActive && player.rate==0);
        CHECK(picker.player==player && !picker.hidden);
        CHECK(fabs(CMTimeGetSeconds(player.currentTime)-2.25)<.05);
        [player play];
        CHECK(waitFor(^BOOL{ return CMTimeGetSeconds(player.currentTime)>2.6; }));
        CHECK(player.muted && fabs(player.rate-1.25)<.01);
        [control(window,NSButton.class) performClick:nil];
        CHECK(waitFor(^BOOL{ return calls==4 && !window.attachedSheet; }));
        CHECK(!error && playing && time>2.6 && !view.player && !picker.player && !player.currentItem);
        [route presentIn:window url:movie time:1.5 volume:0 rate:1 playing:YES completion:done];
        CHECK(waitFor(^BOOL{ AVPlayer *p=[control(window,AVPlayerView.class) player];
            return p.muted && p.rate>0 && CMTimeGetSeconds(p.currentTime)>1.8; }));
        [[control(window,AVPlayerView.class) player] pause];
        [route close];
        CHECK(calls==5 && !error && !playing && time>1.8);
        [window orderOut:nil];
        NSLog(@"PASS AirPlay sheet, unavailable media, cancellation, muted playback, seek, rate and return");
        return 0;
    }
}
