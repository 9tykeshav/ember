// Reference cost of AppKit setup on the test Mac. No media or player controls.
// clang -Oz -fobjc-arc -framework Cocoa tests/bench/window.m -o build/window
#import <Cocoa/Cocoa.h>
#import <libproc.h>
#import <sys/resource.h>

static uint64_t footprint(void) {
    struct rusage_info_v2 usage;
    if (proc_pid_rusage(getpid(),RUSAGE_INFO_V2,(rusage_info_t *)&usage)) {
        perror("proc_pid_rusage"); exit(1);
    }
    return usage.ri_phys_footprint;
}

int main(void) {
    @autoreleasepool {
        uint64_t start=footprint();
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
        uint64_t app=footprint();
        NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(-5000,-5000,980,588)
            styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|
                      NSWindowStyleMaskResizable|NSWindowStyleMaskFullSizeContentView
            backing:NSBackingStoreBuffered defer:NO];
        window.contentView.wantsLayer=YES;
        [window orderBack:nil];
        printf("%llu,%llu,%llu\n",start,app,footprint());
        [window orderOut:nil];
    }
    return 0;
}
