#import "EmberRoute.h"
#import <AVKit/AVKit.h>

static char statusKey;

static NSTextField *label(NSView *parent, NSRect frame, NSString *text) {
    NSTextField *view=[NSTextField wrappingLabelWithString:text];
    view.frame=frame;
    view.textColor=NSColor.secondaryLabelColor;
    view.font=[NSFont systemFontOfSize:12];
    [parent addSubview:view];
    return view;
}

@implementation EmberRoute {
    NSPanel *_sheet;
    AVPlayerView *_preview;
    AVRoutePickerView *_picker;
    NSTextField *_prompt;
    AVPlayer *_player;
    double _start;
    BOOL _playing, _ready;
    void (^_done)(double,BOOL,NSString *);
}

- (void)presentIn:(NSWindow *)window url:(NSURL *)url time:(double)seconds
           volume:(float)volume rate:(float)rate playing:(BOOL)playing
       completion:(void (^)(double,BOOL,NSString *))done {
    seconds=isfinite(seconds) ? fmax(0,seconds) : 0;
    if (_sheet || window.attachedSheet) {
        done(seconds,playing,@"Close the open sheet before using AirPlay.");
        return;
    }
    if (!url.isFileURL || ![@[@"mp4",@"mov",@"m4v"] containsObject:url.pathExtension.lowercaseString]) {
        done(seconds,playing,@"AirPlay needs a local MP4, MOV or M4V that macOS can play.");
        return;
    }
    _start=seconds;
    _playing=playing;
    _done=[done copy];
    _ready=NO;
    _sheet=[[NSPanel alloc] initWithContentRect:NSMakeRect(0,0,468,349)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    _sheet.releasedWhenClosed=NO;
    _sheet.title=@"AirPlay";
    _sheet.titleVisibility=NSWindowTitleHidden;
    _sheet.titlebarAppearsTransparent=YES;
    _sheet.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    NSView *body=_sheet.contentView;
    NSTextField *title=label(body,NSMakeRect(18,310,160,26),@"AirPlay");
    title.font=[NSFont systemFontOfSize:18 weight:NSFontWeightSemibold];
    title.textColor=NSColor.labelColor;
    _prompt=label(body,NSMakeRect(190,313,212,19),@"Preparing video…");
    _prompt.alignment=NSTextAlignmentRight;
    _picker=[[AVRoutePickerView alloc] initWithFrame:NSMakeRect(410,306,40,34)];
    _picker.hidden=YES;
    _picker.toolTip=@"Choose an AirPlay device";
    [body addSubview:_picker];
    _preview=[[AVPlayerView alloc] initWithFrame:NSMakeRect(18,58,432,243)];
    _preview.controlsStyle=AVPlayerViewControlsStyleInline;
    _preview.showsFullScreenToggleButton=NO;
    _preview.allowsVideoFrameAnalysis=NO;
    _preview.wantsLayer=YES;
    _preview.layer.cornerRadius=10;
    _preview.layer.masksToBounds=YES;
    [body addSubview:_preview];
    label(body,NSMakeRect(18,11,285,35),@"AirPlay uses tracks inside the movie.\nExternal subtitles stay in Ember.");
    NSButton *back=[NSButton buttonWithTitle:@"Return to Ember" target:self action:@selector(returnToMovie:)];
    back.frame=NSMakeRect(306,11,148,34);
    back.keyEquivalent=@"\e";
    [body addSubview:back];

    // Only the selected movie may provide media. A QuickTime reference
    // movie must never cause the sheet to open other files or remote URLs.
    AVURLAsset *asset=[AVURLAsset URLAssetWithURL:url options:@{
        AVURLAssetReferenceRestrictionsKey:@(AVAssetReferenceRestrictionForbidAll)}];
    AVPlayerItem *item=[AVPlayerItem playerItemWithAsset:asset];
    _player=[AVPlayer new];
    _player.volume=isfinite(volume) ? fmaxf(0,fminf(1,volume)) : 0;
    _player.muted=_player.volume==0;
    _player.defaultRate=isfinite(rate) && rate>=.25 && rate<=4 ? rate : 1;
    [item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:&statusKey];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(playbackFailed:)
        name:AVPlayerItemFailedToPlayToEndTimeNotification object:item];
    [_player replaceCurrentItemWithPlayerItem:item];
    __weak EmberRoute *weak=self;
    [window beginSheet:_sheet completionHandler:^(__unused NSModalResponse result) {
        EmberRoute *route=weak;
        if (route && route->_player.currentItem==item) [route close];
    }];
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object
                        change:(NSDictionary *)change context:(void *)context {
    if (context!=&statusKey) {
        [super observeValueForKeyPath:path ofObject:object change:change context:context];
        return;
    }
    dispatch_async(dispatch_get_main_queue(),^{ [self prepare:object]; });
}

- (void)prepare:(AVPlayerItem *)item {
    if (_player.currentItem!=item || item.status==AVPlayerItemStatusUnknown) return;
    if (item.status==AVPlayerItemStatusFailed || CGSizeEqualToSize(item.presentationSize,CGSizeZero)) {
        [self finish:@"macOS can’t play this video with AirPlay. Returning to Ember."];
        return;
    }
    CMTime time=CMTimeMakeWithSeconds(_start,60000);
    __weak EmberRoute *weak=self;
    [_player seekToTime:time toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero completionHandler:^(BOOL ok) {
        dispatch_async(dispatch_get_main_queue(),^{
            EmberRoute *route=weak;
            if (!route || route->_player.currentItem!=item) return;
            if (!ok) { [route finish:@"AirPlay couldn’t resume at this position."]; return; }
            route->_ready=YES;
            route->_preview.player=route->_player;
            route->_picker.player=route->_player;
            route->_picker.hidden=NO;
            route->_prompt.stringValue=@"Choose a device";
            if (route->_playing) [route->_player play];
        });
    }];
}

- (void)playbackFailed:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(),^{
        if (self->_player.currentItem==note.object) [self finish:@"AirPlay playback stopped unexpectedly."];
    });
}

- (void)returnToMovie:(id)sender { [self close]; }
- (void)close { [self finish:nil]; }

- (void)finish:(NSString *)error {
    if (!_done) return;
    void (^done)(double,BOOL,NSString *)=_done;
    _done=nil;
    double position=_ready ? CMTimeGetSeconds(_player.currentTime) : _start;
    BOOL playing=_ready ? _player.rate>0 : _playing;
    AVPlayerItem *item=_player.currentItem;
    [item removeObserver:self forKeyPath:@"status" context:&statusKey];
    [NSNotificationCenter.defaultCenter removeObserver:self name:AVPlayerItemFailedToPlayToEndTimeNotification object:item];
    [_player pause];
    [item cancelPendingSeeks];
    _picker.player=nil;
    _preview.player=nil;
    [_player replaceCurrentItemWithPlayerItem:nil];
    _player=nil;
    [_sheet.sheetParent endSheet:_sheet];
    _sheet=nil; _picker=nil; _preview=nil; _prompt=nil;
    done(isfinite(position) ? fmax(0,position) : _start,playing,error);
}
@end
