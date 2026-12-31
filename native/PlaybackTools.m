#import "PlaybackTools.h"
#import "ReelMedia.h"
#import "Views.h"
#import <mach/mach.h>

@implementation EmberHUD {
    __weak ReelMedia *_movie;
    NSTextField *_source, *_delivery, *_resources;
    NSTimer *_timer;
    BOOL _reading;
}

- (instancetype)initWithMovie:(ReelMedia *)movie {
    if (!(self=[super initWithFrame:NSMakeRect(14,62,242,72)])) return nil;
    _movie=movie;
    self.wantsLayer=YES;
    self.layer.cornerRadius=12;
    self.layer.cornerCurve=kCACornerCurveContinuous;
    self.layer.backgroundColor=[NSColor colorWithWhite:.045 alpha:.84].CGColor;
    self.layer.borderColor=[NSColor colorWithWhite:1 alpha:.14].CGColor;
    self.layer.borderWidth=.5;
    _source=Label(@"",12,NSFontWeightSemibold,1);
    _delivery=Label(@"",11,NSFontWeightRegular,.95);
    _resources=Label(@"",11,NSFontWeightRegular,.76);
    _source.textColor=Accent();
    int y=47;
    for (NSTextField *field in @[_source,_delivery,_resources]) {
        field.frame=NSMakeRect(12,y,218,17);
        field.autoresizingMask=NSViewWidthSizable;
        field.lineBreakMode=NSLineBreakByTruncatingTail;
        field.font=[NSFont monospacedDigitSystemFontOfSize:field.font.pointSize weight:field==_source?NSFontWeightSemibold:NSFontWeightRegular];
        [self addSubview:field];
        y-=19;
    }
    __weak EmberHUD *weak=self;
    _timer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){ [weak sample]; }];
    _timer.tolerance=.15;
    [self sample];
    return self;
}
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)sample {
    ReelMedia *movie=_movie;
    if (!movie.ready || _reading) return;
    _reading=YES;
    __weak EmberHUD *weak=self;
    [movie.layer.sampleBufferRenderer loadVideoPerformanceMetricsWithCompletionHandler:^(AVVideoPerformanceMetrics *metrics){
        dispatch_async(dispatch_get_main_queue(),^{
            EmberHUD *hud=weak;
            if (hud) [hud report:metrics];
        });
    }];
}
- (void)report:(AVVideoPerformanceMetrics *)metrics {
    _reading=NO;
    ReelMedia *movie=_movie;
    if (!movie.ready || !_timer) return;
    task_vm_info_data_t vm={0};
    mach_msg_type_number_t count=TASK_VM_INFO_COUNT;
    BOOL ok=task_info(mach_task_self(),TASK_VM_INFO,(task_info_t)&vm,&count)==KERN_SUCCESS;
    NSString *memory=ok?[NSString stringWithFormat:@"%.1f MB",vm.phys_footprint/1e6]:@"— MB";
    _source.stringValue=[NSString stringWithFormat:@"%@  ·  %.0f × %.0f",movie.decoderLabel,movie.size.width,movie.size.height];
    _delivery.stringValue=metrics?[NSString stringWithFormat:@"%ld frames  ·  %ld dropped",
        (long)metrics.totalNumberOfFrames,(long)metrics.numberOfDroppedFrames]:@"Frame counters unavailable";
    _resources.stringValue=[NSString stringWithFormat:@"%.2f fps   ·   %g×   ·   %@",movie.fps,movie.speed,memory];
}
- (void)stop {
    [_timer invalidate]; _timer=nil;
    [self removeFromSuperview];
}
- (void)dealloc { [_timer invalidate]; }
@end

// The native sheet owns presentation and persistence. Blood runs the
// filters on the audio worker. All controls at zero keep the fast path.
@implementation EmberEqualizer {
    __weak ReelMedia *_movie;
    NSUserDefaults *_prefs;
    NSButton *_dialogue, *_normalize;
    NSSlider *_bands[3];
    NSTextField *_values[3];
    NSTimer *_apply;
}
static NSInteger gain(NSNumber *value) {
    return MIN(12,MAX(-12,value.integerValue));
}
+ (void)applyPreferences:(NSUserDefaults *)prefs toMovie:(ReelMedia *)movie {
    NSDictionary *d=[prefs dictionaryForKey:@"audioEnhancements"];
    [movie setDialogueBoost:[d[@"dialogue"] boolValue] normalize:[d[@"normalize"] boolValue]
                     bass:gain(d[@"bass"]) mid:gain(d[@"mid"]) treble:gain(d[@"treble"])];
}
- (instancetype)initWithDefaults:(NSUserDefaults *)prefs movie:(ReelMedia *)movie {
    if (!(self=[super initWithContentRect:NSMakeRect(0,0,392,334) styleMask:NSWindowStyleMaskTitled
                                   backing:NSBackingStoreBuffered defer:NO])) return nil;
    self.releasedWhenClosed=NO;
    self.title=@"Audio Enhancements";
    _movie=movie;
    _prefs=prefs;
    NSDictionary *d=[prefs dictionaryForKey:@"audioEnhancements"];
    _dialogue=[NSButton checkboxWithTitle:@"Boost dialogue" target:self action:@selector(commit:)];
    _normalize=[NSButton checkboxWithTitle:@"Normalize volume" target:self action:@selector(commit:)];
    _dialogue.state=[d[@"dialogue"] boolValue];
    _normalize.state=[d[@"normalize"] boolValue];
    _dialogue.frame=NSMakeRect(22,289,344,22);
    _normalize.frame=NSMakeRect(22,260,344,22);
    [self.contentView addSubview:_dialogue];
    [self.contentView addSubview:_normalize];
    NSBox *rule=[[NSBox alloc] initWithFrame:NSMakeRect(24,239,344,1)];
    rule.boxType=NSBoxSeparator;
    [self.contentView addSubview:rule];
    NSTextField *title=[NSTextField labelWithString:@"Equalizer"];
    title.font=[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    title.frame=NSMakeRect(24,202,344,21);
    [self.contentView addSubview:title];
    for (NSInteger i=0;i<3;i++) {
        NSArray *names=@[@"Bass",@"Midrange",@"Treble"];
        NSArray *keys=@[@"bass",@"mid",@"treble"];
        CGFloat y=168-34*i;
        NSTextField *name=[NSTextField labelWithString:names[i]];
        name.frame=NSMakeRect(24,y,78,20);
        _bands[i]=[NSSlider sliderWithValue:gain(d[keys[i]]) minValue:-12 maxValue:12 target:self action:@selector(adjust:)];
        _bands[i].frame=NSMakeRect(104,y,204,21);
        _bands[i].tag=i;
        _bands[i].trackFillColor=Accent();
        _bands[i].continuous=YES;
        _bands[i].accessibilityLabel=[names[i] stringByAppendingString:@" gain in decibels"];
        _values[i]=[NSTextField labelWithString:@""];
        _values[i].frame=NSMakeRect(308,y+1,60,18);
        _values[i].alignment=NSTextAlignmentRight;
        _values[i].font=[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium];
        for (NSView *v in @[name,_bands[i],_values[i]]) [self.contentView addSubview:v];
    }
    [self showGains];
    NSTextField *hint=[NSTextField labelWithString:@"Changes apply to playback and save automatically."];
    hint.font=[NSFont systemFontOfSize:12];
    hint.textColor=NSColor.secondaryLabelColor;
    hint.frame=NSMakeRect(24,62,348,20);
    [self.contentView addSubview:hint];
    NSButton *reset=[NSButton buttonWithTitle:@"Reset" target:self action:@selector(reset:)];
    reset.frame=NSMakeRect(16,15,88,30);
    NSButton *done=[NSButton buttonWithTitle:@"Done" target:self action:@selector(finish:)];
    done.frame=NSMakeRect(288,15,88,30);
    done.keyEquivalent=@"\r";
    [self.contentView addSubview:reset]; [self.contentView addSubview:done];
    return self;
}
- (void)showGains {
    for (int i=0;i<3;i++) {
        NSInteger db=lround(_bands[i].doubleValue);
        _values[i].stringValue=db?[NSString stringWithFormat:@"%+ld dB",db]:@"0 dB";
    }
}
- (void)adjust:(NSSlider *)sender {
    [self showGains];
    [_apply invalidate];
    _apply=[NSTimer scheduledTimerWithTimeInterval:.14 target:self selector:@selector(commit:) userInfo:nil repeats:NO];
}
- (void)commit:(id)sender {
    [_apply invalidate]; _apply=nil;
    for (int i=0;i<3;i++) _bands[i].integerValue=lround(_bands[i].doubleValue);
    [self showGains];
    NSDictionary *d=@{@"dialogue":@(_dialogue.state==NSControlStateValueOn),@"normalize":@(_normalize.state==NSControlStateValueOn),
        @"bass":@(_bands[0].integerValue),@"mid":@(_bands[1].integerValue),@"treble":@(_bands[2].integerValue)};
    if (![d isEqual:[_prefs dictionaryForKey:@"audioEnhancements"]]) {
        [_prefs setObject:d forKey:@"audioEnhancements"];
        [EmberEqualizer applyPreferences:_prefs toMovie:_movie];
    }
}
- (void)reset:(id)sender {
    _dialogue.state=_normalize.state=NSControlStateValueOff;
    for (int i=0;i<3;i++) _bands[i].integerValue=0;
    [self commit:nil];
}
- (void)cancelOperation:(id)sender { [self finish:nil]; }
- (void)finish:(id)sender {
    if (_apply) [self commit:nil];
    [self.sheetParent endSheet:self];
}
@end
