#import "Views.h"
#import "ember.h"
#import "TrackChoice.h"
#import "CaptionStyle.h"
#import "EmberRoute.h"
#import "EmberClip.h"
#import "EmberStills.h"
#import "EmberCrop.h"
#import "EmberCommands.h"
#import "EmberSpeech.h"
#import "EmberLibrary.h"
#import "EmberFrameTimes.h"
#import "PlaybackTools.h"
#import <AVKit/AVKit.h>
#import "ReelMedia.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <MediaPlayer/MediaPlayer.h>
#import <CoreImage/CoreImage.h>

#ifdef EMBER_TESTS
static double start;
void measure(const char *label) {
    if (getenv("EMBER_PROFILE")) fprintf(stderr,"%7.1fms  %s\n",(CACurrentMediaTime()-start)*1000,label);
}
#else
#define measure(x) ((void)0)
#endif
#define IS(s) [key isEqual:@s]
static NSString * const VideoTypes = @"mp4 mov m4v mkv webm avi mpg mpeg mts m2ts ts wmv flv ogv 3gp";
static NSString * const SubTypes = @"srt vtt ass ssa";
static const NSSize HomeMinimum = {620,365};
static const NSSize PlayerMinimum = {280,180};
static const CGFloat PlayerInset=12, PlayerHeader=52, PlayerFooter=88;
static BOOL has(NSString *extensions,NSURL *url) {
    return [[extensions componentsSeparatedByString:@" "] containsObject:url.pathExtension.lowercaseString];
}
static NSImage *resource(NSString *name) {
    return [[NSImage alloc] initWithContentsOfFile:[NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:name]];
}
static NSTextField *clockLabel(void) {
    NSTextField *f=Label(@"00:00",12,NSFontWeightMedium,.94);
    f.font=[NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium];
    return f;
}
@interface App : NSObject <NSMenuItemValidation,NSApplicationDelegate,NSWindowDelegate,EmberHost,AVPictureInPictureControllerDelegate,AVPictureInPictureSampleBufferPlaybackDelegate,NSTableViewDataSource,NSTableViewDelegate,NSSearchFieldDelegate>
@end

@implementation App {
    NSWindow *_window;
    Stage *_stage;
    CALayer *_art,*_screen;
    EmberGlass *_folderGlass,*_recentGlass,*_privateGlass,*_tabs,*_rail;
    NSTextField *_secondCaption;
    NSInteger _secondTrack,_queueMode,_queueSize;
    BOOL _keepControls,_fill;
    CGFloat _zoom;
    CGPoint _pan;
    NSSize _crop;
    NSUInteger _cropRequest,_folderRequest,_openRequest,_savingPNGs;
    EmberClip *_clip;
    EmberStills *_stills;
    EmberCommands *_commands;
    EmberSpeech *_speech;
    BOOL _skipSilence,_waveform,_syncPending,_undoSync;
    EmberLibrary *_library;
    NSString *_queueSource;
    EmberHUD *_hud;
    EmberFrameTimes *_frameTimes;
    NSInteger _pendingSteps;
    NSUInteger _frameRequest;
    BOOL _quitAfterExport;
    unsigned short _holdKey;
    AVPictureInPictureController *_pip;
    BOOL _startingPiP;
    EmberRoute *_route;
    NSImageView *_logo;
    NSTextField *_brand,*_hint,*_filename,*_elapsed,*_duration,*_status,*_caption,*_toast,*_panelTitle,*_empty,*_footer,*_badge;
    EmberButton *_open,*_folder,*_recent,*_privacy,*_closePanel,*_backHome,*_accept;
    NSMutableDictionary<NSString *,EmberButton *> *_buttons;
    PlayerControls *_controls;
    NSMutableArray *_welcome,*_top;
    Shade *_header,*_shade;
    TimelineView *_line;
    EmberThumb *_gallery;
    NSInteger _delay,_secondDelay;
    NSSlider *_volume;
    NSView *_sidebar;
    NSSearchField *_search;
    NSScrollView *_scroll;
    ResultList *_table;
    EmberResults *_rows;
    NSMutableArray *_subNames;
    NSString *_panel;
    EmberGlass *_upNext;
    NSTextField *_nextTitle;
    EmberButton *_retryButton,*_queueFolder,*_queueSave;
    BOOL _swiping;
    double _swipeOrigin;
    ReelMedia *_movie,*_preparing;
    NSURL *_preparingURL;
    NSArray<NSURL *> *_inputs;
    NSURL *_file,*_pendingSub;
    NSTimer *_tick,*_progress,*_hideTimer,*_toastTimer,*_hold;
    BOOL _hidden,_pointerOutside,_private,_mini,_boosting,_fatal,_testing,_quiet,_hoverMenu,_captionRefresh;
    BOOL _mediaKeysReady,_nowPlayingPending;
    NSInteger _baseRate;
    NSInteger _selectedTrack,_index,_angle,_captionScale;
    NSRect _preMini;
    NSSize _homeSize, _prePanelSize, _resizeStart;
    BOOL _needsFit;
    NSUserDefaults *_prefs;
    NSMenuItem *_privateItem;
    NSMenu *_current;
    NSTimeInterval _lastSave;
    id _keyboard,_activity;
    #ifdef EMBER_TESTS
    unsigned _hiddenUpdates;
    NSPasteboard *_testBoard;
    NSURL *_testClipURL,*_testPlaylist;
    CFTimeInterval _resultsAt;
    #endif
}

#include "Playlist.inc"

// A direct file launch can overlap the first decode with AppKit startup.
// Finder supplies its own URLs later through application:openURLs:.
- (void)prepareArguments {
    NSArray *argv=NSProcessInfo.processInfo.arguments;
    NSMutableArray *paths=[NSMutableArray array];
    for (NSUInteger i=1;i<argv.count;i++) {
        NSString *arg=argv[i];
        if ([arg hasPrefix:@"-"] || ![NSFileManager.defaultManager fileExistsAtPath:arg]) continue;
        [paths addObject:[NSURL fileURLWithPath:arg]];
    }
    _inputs=paths.copy;
    NSURL *url=_inputs.firstObject;
    if (url && !url.hasDirectoryPath && !has(SubTypes,url) && !playlistURL(url)) {
        _preparingURL=url;
        _preparing=[[ReelMedia alloc] initWithURL:url];
    }
}
// Let the media worker connect while AppKit initializes its menus and window.
- (void)prepareDisplay {
    if (_preparing) (void)_preparing.layer;
}
- (void)applicationWillFinishLaunching:(NSNotification *)note {
    measure("applicationWillFinishLaunching");
    #ifdef EMBER_TESTS
    _testing=getenv("EMBER_TEST")!=NULL;
    // Player comparisons run as the active app, with Now Playing and the
    // playback activity, exactly like a movie opened from Finder.
    _quiet=_testing && !getenv("EMBER_FRONT");
    #endif
    _prefs=_testing?[[NSUserDefaults alloc] initWithSuiteName:[NSString stringWithFormat:@"dev.ember.test.%d",getpid()]]:NSUserDefaults.standardUserDefaults;
    _buttons=[NSMutableDictionary dictionary];
    _welcome=[NSMutableArray array]; _top=[NSMutableArray array];
    _subNames=[NSMutableArray array];
    _queueMode=[_prefs integerForKey:@"queueMode"];
    _keepControls=[_prefs boolForKey:@"keepControls"];
    EmberStart(self);
    Send(@"queueMode",_queueMode,nil);
    Send(@"restoreFolder",[_prefs boolForKey:@"autoFolder"],nil);
    for (NSInteger i=0;i<3;i++) {
        NSString *value=[_prefs stringForKey:[NSString stringWithFormat:@"skip%ld",i]];
        if (value) Send(@"skipSetting",i,value);
    }
    if (_inputs.count) [self files:_inputs];
    _inputs=nil;
    measure("files queued");
    [self menus];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    measure("applicationDidFinishLaunching");
    if (!_quiet) { [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular]; [NSApp activateIgnoringOtherApps:YES]; }
}
- (void)application:(NSApplication *)app openURLs:(NSArray<NSURL *> *)urls { [self files:urls]; }
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    if (!visible) [_window makeKeyAndOrderFront:nil];
    return YES;
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    if (_fatal) return NSTerminateNow;
    if (_clip || _savingPNGs) { _quitAfterExport=YES; return NSTerminateLater; }
    Tap(@"quit");
    return NSTerminateLater;
}
- (void)applicationWillTerminate:(NSNotification *)n { [self closeRoute]; [self closePiP]; [_movie close]; [_line.thumb close]; }
- (void)windowWillClose:(NSNotification *)n {
    if (_movie) Tap(@"home");
}
- (void)windowDidResignKey:(NSNotification *)n {
    [self releaseSpace:NO];
    // Switching apps can interrupt tracking before the exit reaches Stage.
    if (_stage.pointerInside) _stage.pointerInside(NO);
}
- (void)windowDidBecomeKey:(NSNotification *)n {
    [_stage trackPointerAt:_window.mouseLocationOutsideOfEventStream];
}
- (void)windowDidResize:(NSNotification *)n { [self layout]; }
- (void)windowDidExitFullScreen:(NSNotification *)n {
    [self updateWindowRefitting:NO];
    [self showControls]; [self layout];
}
- (void)windowDidEnterFullScreen:(NSNotification *)n { [self showControls]; [self layout]; }
- (void)setTraffic:(BOOL)visible {
    for (int k=0;k<3;k++) [_window standardWindowButton:k].hidden=!visible;
}
- (void)add:(NSView *)v group:(NSMutableArray *)group {
    [_stage addSubview:v]; [group addObject:v];
}
- (void)buildWelcome {
    if (_open) return;
    _logo=[NSImageView new];
    _logo.imageScaling=NSImageScaleProportionallyUpOrDown;
    _brand=Label(@"Ember",54,NSFontWeightBold,1);
    _hint=Label(@"Drop a video or folder anywhere",16,NSFontWeightRegular,.82);
    _open=[EmberButton action:@"browse" icon:@"play.fill" help:@"Open video (⌘O)"];
    _open.primary=YES; _open.title=@"Open Video"; _open.rounding=23;
    [_open icon:@"play.fill" size:14];
    _open.font=[NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
    _folder=[EmberButton action:@"folder" icon:@"folder" help:@"Open folder (⇧⌘O)"];
    _folder.title=@"Open Folder"; _folder.rounding=22;
    _folder.font=[NSFont systemFontOfSize:14 weight:NSFontWeightMedium];
    _recent=[EmberButton action:@"recent" icon:@"clock.arrow.circlepath" help:@"Recent videos"];
    _recent.title=@"Recent"; _recent.rounding=16;
    _privacy=[EmberButton action:@"private" icon:@"eye.slash" help:@"Private playback (⇧⌘P)"];
    _privacy.rounding=17;
    _folderGlass=[[EmberGlass alloc] initWithRadius:23];
    _recentGlass=[[EmberGlass alloc] initWithRadius:18];
    _privateGlass=[[EmberGlass alloc] initWithRadius:18];
    [_folderGlass.interior addSubview:_folder];
    [_recentGlass.interior addSubview:_recent];
    [_privateGlass.interior addSubview:_privacy];
    for (NSView *v in @[_logo,_brand,_hint,_open,_folderGlass,_recentGlass,_privateGlass])
        [self add:v group:_welcome];
}

- (void)buildPlayerGlass {
    _tabs=[[EmberGlass alloc] initWithRadius:17];
    _rail=[[EmberGlass alloc] initWithRadius:20];
    [_controls addSubview:_tabs];
    [_controls addSubview:_rail];
    NSArray *titles=@[@"Watch",@"Find",@"Queue"];
    int i=0;
    for (NSString *key in @[@"watch",@"find",@"list"]) {
        EmberButton *b=_buttons[key];
        b.title=titles[i++];
        b.font=[NSFont systemFontOfSize:12 weight:NSFontWeightMedium];
        b.segment=YES; b.rounding=14;
        [b icon:[key isEqual:@"find"]?@"magnifyingglass":([key isEqual:@"list"]?@"list.bullet":@"play.fill") size:11];
        [_tabs.interior addSubview:b];
    }
    i=0;
    for (NSString *key in @[@"pin",@"loop",@"framing",@"snapshot"]) {
        EmberButton *b=_buttons[key];
        b.rounding=16;
        b.frame=NSMakeRect(3,4+36*i++,34,34);
        [_rail.interior addSubview:b];
    }
    for (EmberButton *b in _buttons.allValues) if (!b.superview) [_controls addSubview:b];
    _buttons[@"watch"].selected=YES;
    _buttons[@"toggle"].rounding=23;
    for (NSString *key in @[@"back",@"forward",@"prev",@"next",@"tracks",@"pip",@"options",@"mute",@"full"])
        _buttons[key].rounding=18;
}

- (void)buildWindow {
    measure("buildWindow");
    NSRect screen=NSScreen.mainScreen.visibleFrame;
    CGFloat width=floor(MAX(HomeMinimum.width,MIN(996,MIN(screen.size.width*.82,(screen.size.height-185)*16/9+24))));
    CGFloat height=round((width-24)*9/16+140);
    _window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,width,height)
        styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable|NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    _window.releasedWhenClosed=NO;
    _window.titlebarAppearsTransparent=YES;
    _window.titleVisibility=NSWindowTitleHidden;
    _window.title=@"Ember";
    _window.titlebarSeparatorStyle=NSTitlebarSeparatorStyleNone;
    _window.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    _window.backgroundColor=NSColor.blackColor;
    _homeSize=_window.frame.size;
    _window.minSize=HomeMinimum;
    _window.acceptsMouseMovedEvents=YES;
    _window.tabbingMode=NSWindowTabbingModeDisallowed;
    _window.collectionBehavior=NSWindowCollectionBehaviorFullScreenPrimary;
    [_window center];
    _stage=[[Stage alloc] initWithFrame:_window.contentView.bounds];
    _stage.wantsLayer=YES;
    _stage.layer.masksToBounds=YES;
    _window.contentView=_stage;
    measure("window allocated");
    _window.delegate=self;
    [_stage registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    __weak App *weak=self;
    _stage.files=^(NSArray *urls){ [weak files:urls]; };
    // A user moving the pointer while a noninteractive test runs must
    // not reset its idle timer or reveal the benchmark controls.
    if (_testing) _window.ignoresMouseEvents=YES;
    else _stage.pointerInside=^(BOOL inside){ [weak pointerInside:inside]; };
    _stage.clickAction=^(BOOL twice){ App *app=weak; if (app) [app->_commands runClick:twice]; };
    _stage.magnify=^(CGFloat amount){ App *app=weak; if (app) [app setZoom:app->_zoom*(1+amount)]; };
    _stage.pan=^BOOL(CGFloat dx,CGFloat dy) {
        App *app=weak;
        if (!app || (!app->_fill && app->_zoom<=1)) return NO;
        app->_pan.x+=dx; app->_pan.y+=dy;
        [app layout];
        return YES;
    };
    _stage.context=^(NSEvent *e){ [weak contextMenu:e]; };
    _stage.seekGesture=^(double delta,BOOL end,BOOL cancel){ [weak swipe:delta end:end cancel:cancel]; };
    _art=[CALayer layer]; _art.contentsGravity=kCAGravityResizeAspectFill;
    [_stage.layer addSublayer:_art];
    _screen=[CALayer layer];
    _screen.masksToBounds=YES;
    _screen.cornerCurve=kCACornerCurveContinuous;
    [_stage.layer addSublayer:_screen];
    _screen.hidden=YES;
    _controls=[[PlayerControls alloc] initWithFrame:_stage.bounds];
    _controls.wantsLayer=YES;
    _controls.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    [_stage addSubview:_controls];
    _zoom=1;
    _secondTrack=-1;
    _header=[Shade new]; _header.top=YES;
    _shade=[Shade new];
    _filename=Label(@"",13,NSFontWeightSemibold,.97);
    _elapsed=clockLabel(); _duration=clockLabel();
    _duration.alignment=NSTextAlignmentRight;
    _elapsed.toolTip=@"Elapsed time";
    _duration.toolTip=@"Total duration";
    _backHome=[EmberButton action:@"home" icon:@"chevron.left" help:@"Back to Ember (⌘W)"];
    _badge=Label(@"PRIVATE",10,NSFontWeightBold,.82);
    _badge.alignment=NSTextAlignmentLeft;
    _line=[TimelineView new]; _line.toolTip=@"Hold Option when releasing to pause on the exact frame."; _line.wantsLayer=YES; _line.precise=[_prefs boolForKey:@"precise"];
    _volume=[NSSlider sliderWithValue:85 minValue:0 maxValue:100 target:self action:@selector(volume:)];
    _volume.controlSize=NSControlSizeSmall;
    _volume.continuous=YES;
    _volume.accessibilityLabel=@"Volume";
    _volume.trackFillColor=NSColor.whiteColor;
    for (NSView *v in @[_header,_shade,_filename,_backHome,_elapsed,_duration,_volume,_line,_badge]) [_controls addSubview:v];
    [self buildPlayerGlass];
    [_buttons[@"toggle"] icon:@"play.fill" size:26];
    [_buttons[@"back"] icon:@"gobackward.10" size:20];
    [_buttons[@"forward"] icon:@"goforward.10" size:20];
    _buttons[@"speed"].image=nil;
    _buttons[@"speed"].title=@"1×"; _buttons[@"speed"].font=[NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];

    _caption=[NSTextField wrappingLabelWithString:@""];
    _caption.alignment=NSTextAlignmentCenter;
    _caption.maximumNumberOfLines=4;
    _caption.textColor=NSColor.whiteColor;
    NSShadow *sh=[NSShadow new];sh.shadowColor=NSColor.blackColor;sh.shadowBlurRadius=3;sh.shadowOffset=NSMakeSize(0,-1);
    _caption.wantsLayer=YES;_caption.shadow=sh;
    [_stage addSubview:_caption];
    _secondCaption=[NSTextField wrappingLabelWithString:@""];
    _secondCaption.alignment=NSTextAlignmentCenter;
    _secondCaption.maximumNumberOfLines=4;
    _secondCaption.textColor=[NSColor colorWithSRGBRed:1 green:.91 blue:.65 alpha:1];
    _secondCaption.wantsLayer=YES; _secondCaption.shadow=sh;
    [_stage addSubview:_secondCaption];
    _status=[NSTextField wrappingLabelWithString:@""];
    _status.alignment=NSTextAlignmentCenter;
    _status.font=[NSFont systemFontOfSize:16 weight:NSFontWeightMedium];
    _status.textColor=NSColor.whiteColor;
    [_stage addSubview:_status];
    _toast=Label(@"",13,NSFontWeightMedium,1);
    _toast.alignment=NSTextAlignmentCenter; _toast.wantsLayer=YES;
    _toast.layer.cornerRadius=9; _toast.layer.backgroundColor=[NSColor colorWithWhite:.09 alpha:.86].CGColor;
    _toast.hidden=YES;
    [_stage addSubview:_toast];

    _line.popover=[[NSView alloc] initWithFrame:NSMakeRect(0,0,218,149)];
    _line.popover.wantsLayer=YES;
    _line.popover.layer.cornerRadius=11;
    _line.popover.layer.masksToBounds=YES;
    _line.popover.layer.borderWidth=1;
    _line.popover.layer.borderColor=[NSColor colorWithWhite:1 alpha:.24].CGColor;
    _line.popover.layer.backgroundColor=[NSColor colorWithWhite:.08 alpha:.94].CGColor;
    _line.still=[[NSImageView alloc] initWithFrame:NSMakeRect(0,25,218,124)];
    _line.still.imageScaling=NSImageScaleProportionallyUpOrDown;
    _line.previewTime=clockLabel(); _line.previewTime.alignment=NSTextAlignmentCenter;
    _line.previewTime.frame=NSMakeRect(0,4,218,17);
    [_line.popover addSubview:_line.still]; [_line.popover addSubview:_line.previewTime];
    [_stage addSubview:_line.popover]; [_line exit];
    _sidebar=[NSView new];
    _sidebar.hidden=YES;
    [_stage addSubview:_sidebar];
    _stage.onLayout=^{ [weak layout]; };
    _keyboard=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown|NSEventMaskKeyUp handler:^NSEvent *(NSEvent *e){ return [weak key:e]?nil:e; }];
    _commands.didChange=^{ [weak updateBindings]; };
    [self updateBindings];
    [self home];
    if (!_testing) {
        if (!_preparing) [_window makeKeyAndOrderFront:nil];
    } else {
        #ifdef EMBER_TESTS
        if (!getenv("EMBER_VISIBLE")) [_window setFrameOrigin:NSMakePoint(-5000,-5000)];
        #endif
        if (!_preparing) [_window orderBack:nil];
    }
    [_window makeFirstResponder:_stage];
    [self layout];
    #ifdef EMBER_TESTS
    if (_testing && getenv("EMBER_TOOLS")) { [self testTools]; return; }
    if (_testing && getenv("EMBER_LIBRARY")) { [self testLibrary]; return; }
    if (_testing && getenv("EMBER_SPEECH")) { [self testSpeech]; return; }
    if (_testing && getenv("EMBER_PIP_TEST")) { [self testPiP]; return; }
    if (_testing && getenv("EMBER_PLAYBACK_BENCH") && _preparing) [self measurePlayback];
    else if (_testing && getenv("EMBER_MEASURE") && _preparing) [self measureOpen];
    else if (_testing) [self beginTests];
    #endif
}

- (void)layout {
    if (!_stage || !_sidebar) return;
    CGFloat w=NSWidth(_stage.bounds),h=NSHeight(_stage.bounds);
    CGFloat side=_sidebar.hidden?0:MIN(340,floor(w*.39)),vw=w-side;
    BOOL visible=_movie && !_hidden;
    BOOL immersive=(_window.styleMask&NSWindowStyleMaskFullScreen) || _mini;
    // Auto-hiding controls must not change the shape of the picture.
    BOOL overlay=immersive || !_keepControls;
    BOOL compact=vw<610;
    CGFloat header=overlay?0:PlayerHeader, footer=overlay?0:PlayerFooter, inset=overlay?0:PlayerInset;
    NSRect film=NSMakeRect(inset,header,MAX(1,vw-inset*2),MAX(1,h-header-footer));
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _art.frame=_stage.bounds;
    _screen.frame=film;
    _screen.cornerRadius=inset?14:0;
    [self layoutVideo:film];
    [CATransaction commit];
    if (!_movie) {
        CGFloat x=round(w*.084),y=round(h*.485)-78;
        _logo.frame=NSMakeRect(x-8,y,68,68);
        _brand.frame=NSMakeRect(x+64,y,244,70);
        _hint.frame=NSMakeRect(x+1,y+76,305,24);
        _open.frame=NSMakeRect(x,y+124,154,47);
        _folderGlass.frame=NSMakeRect(x+165,y+124,148,46);
        _folder.frame=NSMakeRect(0,0,148,46);
        _recentGlass.frame=NSMakeRect(w-163,14,100,36);
        _recent.frame=NSMakeRect(0,0,100,36);
        _recentGlass.hidden=_private;
        _privateGlass.frame=NSMakeRect(w-54,14,36,36);
        _privacy.frame=NSMakeRect(0,0,36,36);
    }
    _header.hidden=_shade.hidden=!overlay;
    _header.frame=NSMakeRect(0,0,vw,86);
    _shade.frame=NSMakeRect(0,h-132,vw,132);
    _backHome.frame=NSMakeRect(82,8,30,34);
    BOOL narrow=vw<390;
    CGFloat segWidth=narrow?32:(compact?38:77);
    CGFloat tabWidth=segWidth*3+8;
    CGFloat tabLeft=MAX(116,round((vw-tabWidth)/2));
    _tabs.frame=NSMakeRect(tabLeft,9,tabWidth,34);
    int slot=0;
    for (NSString *key in @[@"watch",@"find",@"list"]) {
        EmberButton *button=_buttons[key];
        NSString *label=compact?@"":@[@"Watch",@"Find",@"Queue"][slot];
        if (![button.title isEqual:label]) button.title=label;
        button.frame=NSMakeRect(4+slot++*segWidth,3,segWidth,28);
    }
    _filename.frame=NSMakeRect(115,17,MAX(0,tabLeft-130),20);
    _filename.hidden=tabLeft<194 || _private;
    _badge.frame=NSMakeRect(114,18,55,18);
    _badge.hidden=!_private || tabLeft<174;
    _buttons[@"options"].frame=NSMakeRect(vw-51,8,36,36);
    _buttons[@"pip"].frame=NSMakeRect(vw-89,8,36,36);
    _buttons[@"pip"].hidden=narrow;
    _buttons[@"full"].hidden=vw<316;
    _buttons[@"full"].frame=NSMakeRect(vw-(narrow?89:127),8,36,36);
    _rail.hidden=immersive || vw<h || vw<520 || NSHeight(film)<(overlay?310:205) || !_sidebar.hidden;
    _rail.frame=NSMakeRect(vw-inset-55,round(NSMidY(film)-75),40,150);
    CGFloat ty=h-72;
    CGFloat labelWidth=_line.precise?96:63;
    if (vw<470) labelWidth=_line.precise?79:56;
    _elapsed.frame=NSMakeRect(23,ty-8,labelWidth,19);
    _duration.frame=NSMakeRect(vw-23-labelWidth,ty-8,labelWidth,19);
    _line.frame=NSMakeRect(21+labelWidth,ty-13,MAX(28,vw-42-labelWidth*2),26);
    CGFloat cy=h-37,center=round(vw/2);
    _buttons[@"mute"].frame=NSMakeRect(14,cy-18,36,36);
    _volume.frame=NSMakeRect(53,cy-8,MIN(92,vw/7),18);
    _buttons[@"toggle"].frame=NSMakeRect(center-23,cy-23,46,46);
    _buttons[@"back"].frame=NSMakeRect(center-73,cy-19,38,38);
    _buttons[@"forward"].frame=NSMakeRect(center+35,cy-19,38,38);
    _buttons[@"prev"].frame=NSMakeRect(center-118,cy-18,36,36);
    _buttons[@"next"].frame=NSMakeRect(center+82,cy-18,36,36);
    _buttons[@"prev"].hidden=_buttons[@"next"].hidden=_queueSize<2 || compact;
    _buttons[@"prev"].enabled=_index>0;
    _buttons[@"next"].enabled=_index+1<_queueSize;
    _buttons[@"tracks"].frame=NSMakeRect(vw-55,cy-18,36,36);
    _buttons[@"speed"].frame=NSMakeRect(vw-121,cy-18,62,36);
    _volume.hidden=vw<465;
    _buttons[@"speed"].hidden=vw<416;
    _status.frame=NSMakeRect(24,h/2-48,vw-48,82);
    if (_retryButton) _retryButton.frame=NSMakeRect(round(vw/2)-68,h/2+32,136,36);
    if (_upNext) {
        CGFloat width=MIN(332,vw-32);
        _upNext.frame=NSMakeRect(vw-width-16,62,width,56);
        _nextTitle.frame=NSMakeRect(14,8,width-110,19);
        _upNext.interior.subviews[2].frame=NSMakeRect(width-90,10,38,36);
        _upNext.interior.subviews[3].frame=NSMakeRect(width-46,10,36,36);
    }
    CGFloat tw=MIN(vw-30,ceil(_toast.intrinsicContentSize.width)+30);
    _toast.frame=NSMakeRect((vw-tw)/2,visible?66:22,tw,30);
    CGFloat font=fmin(42,fmax(15,vw/39+_captionScale));
    CGFloat cw=round(vw*.84);
    CGFloat lower=NSMaxY(film)-(overlay && visible?94:MAX(14,NSHeight(film)*.055));
    CGFloat upper=NSMinY(film)+(overlay && visible?48:12);
    for (NSTextField *label in @[_caption,_secondCaption]) {
        CGFloat point=label==_caption?font:MAX(13,font*.86);
        EmberSizeCaption(label, point);
        if (label.hidden) continue;
        NSSize cs=[label.cell cellSizeForBounds:NSMakeRect(0,0,cw,500)];
        CGFloat ch=MIN(ceil(cs.height)+4,ceil(point*5));
        if (!_caption.hidden && !_secondCaption.hidden) ch=MIN(ch,floor((lower-upper-5)/2));
        ch=MAX(18,MIN(ch,lower-upper));
        label.frame=NSMakeRect(round((vw-cw)/2),label==_caption?lower-ch:upper,cw,ch);
    }
    if (_hud) {
        CGFloat y=visible?58:12;
        _hud.frame=NSMakeRect(12,MIN(y,MAX(4,h-80)),MIN(242,vw-24),72);
    }
    if (side>0) {
        _sidebar.frame=NSMakeRect(vw,7,side-7,h-14);
        side-=7; h-=14;
        _panelTitle.frame=NSMakeRect(18,h-46,side-70,26);
        _closePanel.frame=NSMakeRect(side-48,h-50,33,33);
        _search.frame=NSMakeRect(18,h-92,side-36,30);
        BOOL find=[_panel isEqual:@"find"];
        CGFloat foot=find?74:(_queueFolder.hidden?(_footer.hidden?14:43):60);
        _scroll.frame=NSMakeRect(8,foot,side-16,h-foot-102);
        _queueFolder.frame=NSMakeRect(15,14,side-30,34);
        _empty.frame=NSMakeRect(20,h/2-66,side-40,98);
        _queueSave.hidden=find || _private || _queueSize<2;
        _queueSave.frame=NSMakeRect(side-48,6,33,33);
        _footer.frame=NSMakeRect(16,13,side-(_queueSave.hidden?32:66),18);
        _footer.alignment=find?NSTextAlignmentCenter:NSTextAlignmentLeft;
        _accept.frame=NSMakeRect(14,34,side-28,32);
    }
}
- (void)pointerInside:(BOOL)inside {
    _pointerOutside=!inside;
    if (!_movie) return;
    if (inside) { [self showControls]; return; }
    if (!_line.dragging) [_line exit];
    [self dismiss];
    [self hideControls];
}
- (BOOL)canHideControls {
    return _movie.ready && !_movie.error && !_keepControls && !_hoverMenu && _sidebar.hidden && !_line.dragging;
}
- (void)hideControls {
    if (![self canHideControls] || (!_pointerOutside && !_movie.playing)) return;
    if (!_pointerOutside && !_line.popover.hidden) { [self showControls]; return; }
    [_hideTimer invalidate]; _hideTimer=nil;
    if (_hidden) return;
    _hidden=YES;
    [_controls setVisible:NO animated:YES];
    [self setTraffic:NO]; [self layout];
    [_tick invalidate]; _tick=nil;
    [self refresh:nil];
    if (!_pointerOutside && _window.keyWindow) [NSCursor setHiddenUntilMouseMoves:YES];
}
- (void)showControls {
    if (!_movie) return;
    // Playback changes (including a delayed click) can arrive after exit.
    if (_pointerOutside && [self canHideControls]) { [self hideControls]; return; }
    if (_hidden) {
        _hidden=NO;
        [_tick invalidate]; _tick=nil;
        if (_window.keyWindow) [NSCursor setHiddenUntilMouseMoves:NO];
        [_controls setVisible:YES animated:_movie.ready];
        [self setTraffic:YES]; [self layout]; [self refresh:nil];
    }
    if (_movie.playing) {
        if (!_progress) [self refresh:nil];
        if (_keepControls) return;
        if (_hideTimer.valid) {
            _hideTimer.fireDate=[NSDate dateWithTimeIntervalSinceNow:2.7];
            return;
        }
        __weak App *weak=self;
        _hideTimer=[NSTimer scheduledTimerWithTimeInterval:2.7 repeats:NO block:^(NSTimer *timer){ [weak hideControls]; }];
    } else { [_hideTimer invalidate]; _hideTimer=nil; }
}
- (void)toast:(NSString *)text {
    NSMutableParagraphStyle *paragraph=[NSMutableParagraphStyle new]; paragraph.alignment=NSTextAlignmentCenter;
    _toast.attributedStringValue=[[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName:_toast.font,NSForegroundColorAttributeName:NSColor.whiteColor,
        NSParagraphStyleAttributeName:paragraph,NSBaselineOffsetAttributeName:@(-6)}];
    _toast.hidden=NO;
    [self layout];
    [_toastTimer invalidate];
    __weak App *weak=self;
    _toastTimer=[NSTimer scheduledTimerWithTimeInterval:2 repeats:NO block:^(NSTimer *t){ [weak dismiss]; }];
}
- (void)dismiss { _toast.hidden=YES; }


#pragma mark - Find and queue

- (void)makePanel {
    measure("makePanel");
    _sidebar.wantsLayer=YES;
    _sidebar.layer.backgroundColor=[NSColor colorWithWhite:.085 alpha:1].CGColor;
    _sidebar.layer.cornerCurve=kCACornerCurveContinuous;
    _sidebar.layer.cornerRadius=16;
    _panelTitle=Label(@"Find a moment",18,NSFontWeightSemibold,1);
    _closePanel=[EmberButton action:@"escape" icon:@"xmark" help:@"Close and return (Esc)"];
    _search=[NSSearchField new];
    _search.placeholderString=@"Dialogue, chapter or 01:23";
    _search.delegate=self; _search.sendsSearchStringImmediately=YES; _search.focusRingType=NSFocusRingTypeNone;
    _scroll=[NSScrollView new];
    _scroll.hasVerticalScroller=YES;_scroll.drawsBackground=NO; _scroll.autohidesScrollers=YES;
    _table=[ResultList new];
    [_table registerForDraggedTypes:@[QueueDragType]];
    [_table setDraggingSourceOperationMask:NSDragOperationMove forLocal:YES];
    NSTableColumn *col=[[NSTableColumn alloc] initWithIdentifier:@"moment"];
    col.resizingMask=NSTableColumnAutoresizingMask;
    [_table addTableColumn:col];
    _table.headerView=nil; _table.backgroundColor=NSColor.clearColor;
    _table.intercellSpacing=NSMakeSize(0,4); _table.rowHeight=59;
    _table.style=NSTableViewStyleInset; _table.rowHeight=65;
    _table.dataSource=self; _table.delegate=self; _table.target=self;
    _table.action=@selector(playRow:);
    _table.draggingDestinationFeedbackStyle=NSTableViewDraggingDestinationFeedbackStyleRegular;
    _table.doubleAction=@selector(acceptRow:);
    _table.columnAutoresizingStyle=NSTableViewLastColumnOnlyAutoresizingStyle;
    _table.autoresizingMask=NSViewWidthSizable;
    _scroll.documentView=_table;
    _empty=[NSTextField wrappingLabelWithString:@""];
    _empty.font=[NSFont systemFontOfSize:14]; _empty.alignment=NSTextAlignmentCenter;
    _empty.textColor=NSColor.secondaryLabelColor;
    _footer=Label(@"Esc   Return to your place",12,NSFontWeightRegular,.62);
    _footer.alignment=NSTextAlignmentCenter;
    _accept=[EmberButton action:@"accept" icon:nil help:@"Keep watching (Return)"];
    _accept.primary=YES;_accept.title=@"Watch from here  ↵";
    _queueFolder=[EmberButton action:@"folderQueue" icon:nil help:@"Queue the videos beside this file"];
    _queueSave=[EmberButton action:@"savePlaylist" icon:@"square.and.arrow.down" help:@"Save Playlist As…"];
    _queueSave.rounding=12;
    _queueSave.hidden=YES;
    [_sidebar addSubview:_queueSave];
    _queueFolder.title=@"Queue This Folder";
    _queueFolder.soft=YES; _queueFolder.hidden=YES;
    for (NSView *v in @[_scroll,_search,_empty,_closePanel,_panelTitle,_footer,_accept,_queueFolder]) [_sidebar addSubview:v];
}
- (void)updateFindHint {
    if (![_panel isEqual:@"find"]) return;
    BOOL dual=_secondTrack>=0 && _selectedTrack>=0 && _selectedTrack<(NSInteger)_subNames.count;
    _search.placeholderString=dual?[@"Search " stringByAppendingString:_subNames[_selectedTrack]]:@"Dialogue, chapter or 01:23";
    _search.toolTip=dual?@"Search the primary subtitles. Swap languages in Audio and Subtitles.":nil;
}
- (void)panel:(NSString *)name {
    if (name.length && !_table) [self makePanel];
    BOOL find=[name isEqual:@"find"];
    _panel=name;
    if (_mini && name.length) [self mini];
    BOOL wasHidden=_sidebar.hidden;
    _sidebar.hidden=!name.length || !_movie;
    if (wasHidden!=_sidebar.hidden) [self updateWindowRefitting:NO];
    if (!name.length && _rows) {
        [_table deselectAll:nil];
        _rows=nil;
        [_table reloadData];
    }
    if (!find) { [_gallery close]; _gallery=nil; }
    else if (!_gallery) _gallery=[[EmberThumb alloc] initWithURL:_file];
    _panelTitle.stringValue=find?@"Find a moment":[NSString stringWithFormat:@"Play queue  ·  %ld",(long)_queueSize];
    [self updateFindHint];
    _search.hidden=!name.length;
    _queueFolder.hidden=![name isEqual:@"list"] || _queueSize!=1;
    if (!find) {
        _search.placeholderString=@"Filter by filename";
        _search.toolTip=@"Type words from a filename in any order.";
    }
    _search.stringValue=@"";
    _accept.hidden=YES;
    _footer.hidden=find || _queueSize<2 || !name.length;
    _footer.stringValue=find?@"Esc   Return to your place":@"Drag to reorder";
    _buttons[@"watch"].selected=!name.length;
    _buttons[@"find"].selected=find;
    _buttons[@"list"].selected=[name isEqual:@"list"];
    [_line exit];
    [self showControls]; [self layout];
    if (name.length && _window.keyWindow) [_window makeFirstResponder:_search];
    else [_window makeFirstResponder:_stage];
    [_scroll.contentView scrollToPoint:NSZeroPoint];
}
- (void)controlTextDidChange:(NSNotification *)n {
    if (n.object==_search) {
        [_table deselectAll:nil];
        Send(@"query",0,_search.stringValue);
    }
}
- (BOOL)control:(NSControl *)c textView:(NSTextView *)v doCommandBySelector:(SEL)command {
    if (command==@selector(cancelOperation:)) { Tap(@"escape"); return YES; }
    if (command==@selector(insertNewline:)) {
        if ([_panel isEqual:@"list"] && _table.selectedRow<0) {
            // A fast Return can arrive before the newest query has painted.
            Send(@"firstMatch",0,_search.stringValue);
            return YES;
        }
        if (_table.selectedRow<0 && _rows.count) [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:0] byExtendingSelection:NO];
        [self acceptRow:nil];
        return YES;
    }
    if (command==@selector(moveDown:) || command==@selector(moveUp:)) {
        NSInteger i=MAX(0,_table.selectedRow+(command==@selector(moveDown:)?1:-1));
        if (i<(NSInteger)_rows.count) {
            [_table selectRowIndexes:[NSIndexSet indexSetWithIndex:i] byExtendingSelection:NO];
            [_table scrollRowToVisible:i];
        }
        return YES;
    }
    return NO;
}
- (void)filterQueue:(NSData *)indices cursor:(NSInteger)cursor {
    if (![_panel isEqual:@"list"] || !_rows) return;
    [self showResults:[_rows filteredBy:cursor<0?indices:nil] cursor:cursor];
}
- (void)showResults:(EmberResults *)results cursor:(NSInteger)cursor {
    [_table deselectAll:nil];
    _rows=results;
    [_table reloadData];
    _empty.hidden=_rows.count!=0;
    _empty.stringValue=_search.stringValue.length?@"No matches\nTry another word or time.":(_movie.imageSubtitles && !_subNames.count?
        @"Image subtitles can’t be searched. Add a text subtitle file to find dialogue.":
        @"Search by time, or add a subtitle file to find dialogue.");
    if ([_panel isEqual:@"list"]) {
        _panelTitle.stringValue=((NSInteger)_rows.count==_queueSize)
            ? [NSString stringWithFormat:@"Play queue  ·  %ld",_queueSize]
            : [NSString stringWithFormat:@"%lu of %ld videos",_rows.count,_queueSize];
        _empty.stringValue=@"No matching videos";
        _footer.hidden=_queueSize<2;
        _footer.stringValue=_search.stringValue.length?@"Clear the filter to reorder":@"Drag to reorder";
        if (_rows.count) [_table scrollRowToVisible:cursor>=0 && cursor<(NSInteger)_rows.count ? cursor : 0];
#ifdef EMBER_TESTS
        _resultsAt=CACurrentMediaTime();
#endif
    }
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)table { return _rows.count; }
- (NSView *)tableView:(NSTableView *)table viewForTableColumn:(NSTableColumn *)column row:(NSInteger)r {
    NSArray *row=_rows[r];
    NSTableCellView *cell=[table makeViewWithIdentifier:@"row" owner:self];
    if (!cell) {
        cell=[[NSTableCellView alloc] initWithFrame:NSMakeRect(0,0,column.width,59)];
        cell.identifier=@"row";
        NSTextField *title=Label(@"",13,NSFontWeightMedium,.97);
        title.frame=NSMakeRect(10,7,column.width-20,21);
        title.autoresizingMask=NSViewWidthSizable;
        NSTextField *detail=Label(@"",11,NSFontWeightSemibold,.66);
        detail.frame=NSMakeRect(10,31,column.width-20,16);
        detail.autoresizingMask=NSViewWidthSizable;
        title.maximumNumberOfLines=2;
        title.cell.wraps=YES;
        title.lineBreakMode=NSLineBreakByWordWrapping;
        [cell addSubview:title];[cell addSubview:detail];cell.textField=title;
        NSImageView *still=[NSImageView new]; still.imageScaling=NSImageScaleProportionallyUpOrDown;
        still.wantsLayer=YES;still.layer.cornerRadius=5;still.layer.masksToBounds=YES;
        still.layer.backgroundColor=NSColor.blackColor.CGColor;
        [cell addSubview:still];cell.imageView=still;
    }
    NSString *type=row[0],*item=row[2];
    NSInteger n=[row[1] integerValue];
    BOOL file=[type isEqual:@"fileRow"];
    cell.textField.stringValue=file?item.lastPathComponent:[item stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    cell.toolTip=cell.textField.stringValue;
    NSTextField *detail=cell.subviews[1];
    BOOL showImage=!file && column.width>=245;
    NSImageView *preview=cell.imageView;
    preview.hidden=!showImage;
    preview.image=nil;
    preview.frame=NSMakeRect(8,11,76,43);
    CGFloat left=showImage?94:10;
    detail.frame=NSMakeRect(left,42,column.width-left-14,16);
    cell.textField.frame=NSMakeRect(left,5,column.width-left-14,35);
    if (showImage) {
        preview.identifier=[NSString stringWithFormat:@"%ld",n];
        __weak NSImageView *weak=preview;
        NSString *token=preview.identifier;
        [_gallery enqueue:n/1000. visible:^BOOL{
            return [weak.identifier isEqual:token] && NSWidth(weak.visibleRect)>0;
        } completion:^(NSImage *image){ weak.image=image; }];
    }
    if (_search.stringValue.length) {
        NSMutableAttributedString *label=[cell.textField.attributedStringValue mutableCopy];
        NSRange match=[label.string rangeOfString:_search.stringValue options:NSCaseInsensitiveSearch];
        if (match.location!=NSNotFound) [label addAttribute:NSForegroundColorAttributeName value:Accent() range:match];
        cell.textField.attributedStringValue=label;
    }
    if (file) detail.stringValue=n==_index?@"NOW PLAYING":[NSString stringWithFormat:@"%02ld  ·  %@",n+1,item.pathExtension.uppercaseString];
    else {
        NSString *chapter=nil;
        if ([type isEqual:@"lineRow"]) {
            for (NSDictionary *c in _movie.chapters) {
                if (Millis([c[@"time"] doubleValue])>n+40) break;
                chapter=c[@"title"];
            }
        }
        NSString *time=ClockString(round(n/1000.));
        detail.stringValue=chapter.length?[NSString stringWithFormat:@"%@  ·  %@",time,chapter]:
            ([type isEqual:@"markRow"]?[time stringByAppendingString:@"   ◆"]:time);
    }
    detail.textColor=(file && n!=_index)?NSColor.secondaryLabelColor:Accent();
    return cell;
}
- (void)tableViewSelectionDidChange:(NSNotification *)n {
    NSInteger i=_table.selectedRow;
    if (i<0 || i>=(NSInteger)_rows.count || _sidebar.hidden) return;
    NSArray *row=_rows[i]; NSInteger t=[row[1] integerValue];
    if ([row[0] isEqual:@"fileRow"]) return;
    Send(@"preview",MAX(0,t-([row[0] isEqual:@"lineRow"]?750:0)),nil);
    _accept.hidden=NO; _footer.hidden=NO;
}
- (void)playRow:(id)sender {
    if ([_panel isEqual:@"list"] && _table.clickedRow>=0) [self acceptRow:sender];
}
- (void)acceptRow:(id)sender {
    NSInteger i=_table.selectedRow;
    if (i<0 || i>=(NSInteger)_rows.count) return;
    if ([_panel isEqual:@"list"]) {
        NSInteger index=[_rows[i][1] integerValue];
        if (index!=_index) { Send(@"choose",index,nil); return; }
    }
    Tap(@"accept");
}

#include "Review.inc"
#include "Precision.inc"
#include "Speech.inc"
#include "Library.inc"

#pragma mark - Open, resume and sidecars

- (void)browse:(NSString *)key {
    NSOpenPanel *dialog=[NSOpenPanel openPanel];
    BOOL folder=IS("folder"),sub=IS("addSub");
    dialog.canChooseDirectories=folder; dialog.canChooseFiles=!folder;
    dialog.allowsMultipleSelection=!sub && !folder;
    if (!folder) {
        NSMutableArray *types=[NSMutableArray array];
        for (NSString *ext in [(sub?SubTypes:VideoTypes) componentsSeparatedByString:@" "]) {
            UTType *type=[UTType typeWithFilenameExtension:ext];
            if (type) [types addObject:type];
        }
        if (!sub) [types addObject:UTTypeMovie];
        dialog.allowedContentTypes=types;
    }
    dialog.prompt=folder?@"Play Folder":(sub?@"Add Subtitles":@"Open");
    [dialog beginSheetModalForWindow:_window completionHandler:^(NSModalResponse result){
        if (result==NSModalResponseOK) [self files:dialog.URLs];
    }];
}
- (void)files:(NSArray<NSURL *> *)urls {
    if (urls.count==1 && playlistURL(urls.firstObject)) { [self loadPlaylist:urls.firstObject]; return; }
    for (NSURL *url in urls) {
        if (!url.isFileURL || !url.hasDirectoryPath) continue;
        NSUInteger request=++_openRequest;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            NSMutableArray *expanded=[NSMutableArray array];
            NSError *error=nil;
            for (NSURL *item in urls) {
                if (!item.isFileURL) continue;
                if (item.hasDirectoryPath) [expanded addObjectsFromArray:folderVideos(item,&error)];
                else [expanded addObject:item];
            }
            dispatch_async(dispatch_get_main_queue(),^{
                if (request!=self->_openRequest) return;
                if (error && !expanded.count) [self toast:@"Couldn’t read this folder"];
                else [self queueFiles:expanded source:urls.count==1?url.path:nil];
            });
        });
        return;
    }
    [self queueFiles:urls source:nil];
}
- (void)queueFiles:(NSArray<NSURL *> *)urls source:(NSString *)source {
    NSMutableArray *movies=[NSMutableArray array];
    NSURL *sub=nil;
    for (NSURL *url in urls) {
        if (!url.isFileURL) continue;
        if (has(SubTypes,url)) sub=url;
        else if (!playlistURL(url)) [movies addObject:url];
    }
    if (!movies.count) {
        if (!_quiet) [_window makeKeyAndOrderFront:nil];
        if (sub && _movie.ready) [self subtitle:sub explicit:YES];
        else [self toast:sub?@"Open a video first":@"No videos found"];
        return;
    }
    ++_openRequest;
    NSString *paths=movies.count>1?queuePaths(movies):nil;
    if ([paths lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>16777216) {
        [self toast:@"Too many videos for one queue"]; return;
    }
    NSInteger first=[self resumeIndex:movies source:source];
    _pendingSub=sub;
    if (!_movie && !_preparing) {
        // Start opening the first selection while the window is being created.
        _preparingURL=movies[first];
        _preparing=[[ReelMedia alloc] initWithURL:_preparingURL];
        [self prepareDisplay];
    }
    Tap(@"reset");
    if (paths) Send(@"enqueueBatch",0,paths);
    else Send(@"enqueue",0,[movies.firstObject path]);
    Send(@"start",first,source);
}
#include "TrackMenu.inc"
#include "Watch.inc"
- (void)clearMovie {
    [self closeLibrary];
    [self resetSpeech];
    [self cancelFrameRequest];
    [_frameTimes cancel]; _frameTimes=nil;
    [_hud stop]; _hud=nil;
    if ([_window.attachedSheet isKindOfClass:EmberEqualizer.class])
        [(EmberEqualizer *)_window.attachedSheet finish:nil];
    [self closeRoute];
    [self closePiP];
    _swiping=NO;
    [_stage resetGesture];
    _upNext.hidden=YES;
    _retryButton.hidden=YES;
    [_movie close]; [_movie.layer removeFromSuperlayer]; _movie=nil;
    [_gallery close]; _gallery=nil;
    [_line.thumb close]; _line.thumb=nil; _line.dragging=NO; [_line exit]; _line.still.image=nil;
    [_tick invalidate]; _tick=nil;
    [_progress invalidate]; _progress=nil;
    [_hideTimer invalidate]; _hideTimer=nil;
    [_toastTimer invalidate]; _toast.hidden=YES;
    [self endActivity];
    _file=nil;
    EmberSetCaption(_caption, @"", 0);
    EmberSetCaption(_secondCaption, @"", 0);
    _secondTrack=-1;
    _zoom=1; _fill=NO; _pan=CGPointZero;
    _crop=NSZeroSize; _cropRequest++; _folderRequest++;
    _stills=nil;
    _buttons[@"framing"].selected=NO;
    _buttons[@"loop"].selected=NO;
    _queueSize=0;
    _sidebar.hidden=YES;
    _prePanelSize=NSZeroSize;
    [_subNames removeAllObjects];_rows=nil;[_table reloadData];
    if (_mediaKeysReady) MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo=nil;
}
- (void)home {
    BOOL wasWatching=_movie!=nil;
    _queueSource=nil;
    if (wasWatching) [ReelMedia preloadURL:nil];
    if (wasWatching) ++_openRequest;
    [self clearMovie];
    _stage.watching=NO;
    // Finder opens can go straight to the first frame without loading art.
    _screen.hidden=YES;
    if (!_preparing && !_art.contents) {
        [self buildWelcome];
        _art.contents=resource(@"Dusk.jpg");
        _logo.image=resource(@"Mark.png");
    }
    _art.hidden=NO;
    _window.title=@"Ember";
    _status.stringValue=@""; _status.hidden=YES;
    _hidden=NO;
    [self setTraffic:YES];
    for (NSView *v in _welcome) v.hidden=NO;
    [_controls setVisible:NO animated:NO];
    if (_mini) [self mini];
    if (wasWatching) [self updateWindowRefitting:YES];
    _privacy.selected=_private;_recentGlass.hidden=_recent.hidden=_private;
    [_window makeFirstResponder:_stage];
    [self layout];
}
- (void)open:(NSString *)path {
    measure("open");
    if (_mini) [self mini];
    if (!_movie && !(_window.styleMask&NSWindowStyleMaskFullScreen)) _homeSize=_window.frame.size;
    [self clearMovie];
    _file=[NSURL fileURLWithPath:path];
    _filename.stringValue=path.lastPathComponent.stringByDeletingPathExtension;
    _window.title=_private?@"Ember":_filename.stringValue;
    _stage.watching=YES;
    _art.hidden=YES; _screen.hidden=NO;
    _art.contents=nil; _logo.image=nil;
    _status.stringValue=@"Opening…";
    _status.hidden=NO;
    _line.now=_line.duration=0;
    _elapsed.stringValue=_duration.stringValue=TimeLabel(0,_line.precise);
    _line.anchor=_line.loopIn=_line.loopOut=-1; _line.selectionOnly=NO;
    _line.marks=@[];
    _angle=0; _delay=0; _secondDelay=0;
    if (_preparing && [_preparingURL.path isEqual:path]) {
        _movie=_preparing;
    } else {
        [_preparing close];
        _movie=[[ReelMedia alloc] initWithURL:_file];
    }
    _preparing=nil; _preparingURL=nil;
    if ([_prefs dictionaryForKey:@"audioEnhancements"])
        [EmberEqualizer applyPreferences:_prefs toMovie:_movie];
    measure("new renderer");
    [_screen addSublayer:_movie.layer];
    _line.thumb=[[EmberThumb alloc] initWithURL:_file];
    _selectedTrack=-1;
    __weak App *weak=self;
    _movie.onReady=^{ [weak ready]; };
    _movie.onError=^(NSString *err){ [weak failed:err]; };
    _movie.onAudioNotice=^(NSString *message){ [weak toast:message]; };
    _movie.onEnd=^{ Tap(@"end"); };
    _movie.onCaptions=^(NSData *batch){
        CueBatch(batch);
        App *app=weak;
        if (!app || app->_captionRefresh) return;
        app->_captionRefresh=YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,40*NSEC_PER_MSEC), dispatch_get_main_queue(),^{
            app->_captionRefresh=NO;
            [app refresh:nil];
        });
    };
    for (NSView *v in _welcome) v.hidden=YES;
    _hidden=NO;
    [_controls setVisible:YES animated:NO];
    [self setTraffic:YES];
    [self panel:@""];
    [_window makeFirstResponder:_stage];
    [self layout];
    // On a direct launch, avoid flashing the wide welcome frame before
    // the file's dimensions arrive. Still show progress on a slow open.
    if (!_quiet && (_window.visible || _window.miniaturized)) [_window makeKeyAndOrderFront:nil];
    if (_movie.error) [self failed:_movie.error];
    else if (_movie.ready) [self ready];
    else {
        __weak ReelMedia *opening=_movie;
        // A slow audio service need not hold up the first picture. Skip
        // the intro frame on resume so the previous position wins.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,150*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if (!opening || opening!=self->_movie || opening.ready || opening.error ||
                [[self history][@"ms"] longLongValue]>0) return;
            [opening showOpeningPicture:^{
                if (opening!=self->_movie) return;
                self->_status.hidden=YES;
                self->_angle=opening.rotation;
                [self updateWindowRefitting:YES];
                [self layout];
                [self revealPlayer];
            }];
        });
        if (!_window.visible) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                if (opening && opening==self->_movie) [self revealPlayer];
            });
        }
    }
}
- (void)revealPlayer {
    if (_window.visible || _window.miniaturized) return;
    if (_quiet) [_window orderBack:nil];
    else [_window makeKeyAndOrderFront:nil];
    measure("window ordered");
}
- (void)ready {
    measure("ready");
    _status.hidden=YES;
    [self rememberQueue];
    _line.duration=_movie.duration;
    _duration.stringValue=TimeLabel(_movie.duration,_line.precise);
    _angle=_movie.rotation;
    [self updateWindowRefitting:YES];
    [self revealPlayer];
    // Fitting a portrait movie can put the pointer outside the new window.
    [_stage trackPointerAt:_window.mouseLocationOutsideOfEventStream];
    _line.marks=_movie.chapters;
    for (NSDictionary *row in _movie.chapters) Send(@"mark",Millis([row[@"time"] doubleValue]),row[@"title"]);
    [_subNames addObjectsFromArray:_movie.subtitleTracks];
    for (NSInteger i=0;i<(NSInteger)_subNames.count;i++) Send(@"embedded",i,nil);
    if (_subNames.count) _selectedTrack=0;
    NSDictionary *entry=[self history];
    NSDictionary *choice=[self folderChoices];
    NSURL *manual=_pendingSub;
    _pendingSub=nil;
    if (manual) [self subtitle:manual explicit:YES];
    [self discoverSubtitles:choice history:entry explicit:manual];
    NSInteger audio=entry[@"audio"]?[entry[@"audio"] integerValue]:
        PreferredIndex(_movie.audioDetails,choice[@"audio"],_movie.audioIndex);
    if (audio>=0 && audio<(NSInteger)_movie.audioTracks.count) _movie.audioIndex=audio;
    if ([_prefs boolForKey:@"multichannel"]) _movie.surroundEnabled=YES;
    if (entry[@"audioMS"]) _movie.audioDelay=[entry[@"audioMS"] doubleValue]/1000.;
    if (entry[@"rate"]) Send(@"restoreRate",[entry[@"rate"] integerValue],nil);
    NSInteger primary=entry[@"track"]?[entry[@"track"] integerValue]:([choice[@"hide"] boolValue]?-1:
        PreferredIndex(_movie.subtitleDetails,choice[@"sub"],_selectedTrack));
    if (!manual && primary<(NSInteger)_subNames.count && primary>=-1 &&
        (entry[@"track"] || choice[@"hide"] || (primary>=0 && (choice[@"sub"] || primary!=_selectedTrack)))) {
        Send(@"restoreTrack",primary,nil);
    }
    NSInteger secondary=[entry[@"secondTrack"] integerValue];
    if (!manual && entry[@"secondTrack"] && secondary>=0 && secondary<(NSInteger)_movie.subtitleTracks.count &&
            [entry[@"track"] integerValue]>=0 && [entry[@"track"] integerValue]<(NSInteger)_movie.subtitleTracks.count) {
        Send(@"restoreSecond",secondary,nil);
        Send(@"restoreSecondDelay",[entry[@"secondOffset"] integerValue],nil);
    }
    if (!manual && entry[@"offset"]) Send(@"restoreDelay",[entry[@"offset"] integerValue],nil);
    for (NSDictionary *m in entry[@"marks"]) Send(@"mark",[m[@"ms"] longLongValue],LibraryMarkText(m));
    Send(@"ready",[entry[@"ms"] longLongValue],nil);
    if (_movie.unavailableTracks.count) [self toast:[@"Unavailable · " stringByAppendingString:_movie.unavailableTracks.firstObject]];
    if (!_private) {
        NSMutableArray *recent=[[_prefs stringArrayForKey:@"recent"] mutableCopy] ?: [NSMutableArray array];
        [recent removeObject:_file.path]; [recent insertObject:_file.path atIndex:0];
        if (recent.count>20) [recent removeLastObject];
        [_prefs setObject:recent forKey:@"recent"];
    }
    _lastSave=CACurrentMediaTime();

    [self refresh:nil]; [self layout];
    measure("ready complete");
}
- (void)failed:(NSString *)message {
    _status.hidden=NO;
    _upNext.hidden=YES;
    _status.stringValue=[NSString stringWithFormat:@"%@\nRetry this file or choose another with ⌘O.",message];
    if (!_retryButton) {
        _retryButton=[EmberButton action:@"retry" icon:@"arrow.clockwise" help:@"Try opening this file again (⇧⌘T)"];
        _retryButton.title=@"Try Again";
        _retryButton.primary=YES;
        _retryButton.rounding=18;
        [_stage addSubview:_retryButton];
    }
    _retryButton.hidden=_fatal;
    [self layout];
    [self revealPlayer];
    [_tick invalidate]; _tick=nil;
    [_progress invalidate]; _progress=nil;
    _pendingSub=nil;
    [self showControls];
    [self endActivity];
}
- (NSDictionary *)history {
    if (!_file || _private) return @{};
    return [_prefs dictionaryForKey:@"history"][_file.path] ?: @{};
}
- (void)store:(int64_t)ms bookmark:(NSString *)title {
    if (!_file || _private || !_movie.ready) return;
    NSMutableDictionary *all=[[_prefs dictionaryForKey:@"history"] mutableCopy] ?: [NSMutableDictionary dictionary];
    NSMutableDictionary *entry=[[self history] mutableCopy];
    if (title) {
        NSMutableArray *marks=[entry[@"marks"] mutableCopy] ?: [NSMutableArray array];
        [marks addObject:@{@"title":title,@"ms":@(ms)}];
        if (marks.count>250) [marks removeObjectAtIndex:0];
        entry[@"marks"]=marks;
    } else {
        entry[@"ms"]=@(ms); entry[@"audio"]=@(_movie.audioIndex);
        if (_baseRate>0) entry[@"rate"]=@(_baseRate);
        entry[@"audioMS"]=@(llround(_movie.audioDelay*1000));
        if (_selectedTrack>=(NSInteger)_movie.subtitleTracks.count && _selectedTrack<(NSInteger)_subNames.count) {
            NSString *name=_subNames[_selectedTrack];
            if (SidecarInfo(name,_file.lastPathComponent.stringByDeletingPathExtension)) entry[@"sidecar"]=name;
            else [entry removeObjectForKey:@"sidecar"];
        } else [entry removeObjectForKey:@"sidecar"];
        if (_subNames.count) entry[@"track"]=@(_selectedTrack);
        else [entry removeObjectForKey:@"track"];
        entry[@"offset"]=@(_delay);
        if (_secondTrack>=0 && _selectedTrack>=0 && _secondTrack<(NSInteger)_movie.subtitleTracks.count) {
            entry[@"secondTrack"]=@(_secondTrack); entry[@"secondOffset"]=@(_secondDelay);
        } else { [entry removeObjectForKey:@"secondTrack"]; [entry removeObjectForKey:@"secondOffset"]; }
    }
    if (all.count>=150 && !all[_file.path]) [all removeObjectForKey:all.allKeys.firstObject];
    all[_file.path]=entry;
    [_prefs setObject:all forKey:@"history"];
}
// Painting the playhead is independent of caption, loop and save deadlines.
// Ordinary progress updates never have to enter the session's event queue.
- (void)drawProgress:(NSTimer *)timer {
    [_progress invalidate]; _progress=nil;
    if (!_movie.ready || _hidden || _movie.error) return;
    double t=_movie.time;
    if (_line.precise || (int)t!=(int)_line.now || !timer) _elapsed.stringValue=TimeLabel(t,_line.precise);
    double pixels=round(MAX(1,NSWidth(_line.bounds)-12)*_window.backingScaleFactor);
    double unit=pixels/MAX(.001,_line.duration);
    if (!timer || llround(t*unit)!=llround(_line.now*unit)) _line.needsDisplay=YES;
    _line.now=t;
    if (!_movie.playing) return;
    int64_t delay=_line.precise?41667:ember_progress_us(llround(t*1e6),llround(_line.duration*1e6),
                                                        (int64_t)pixels,llround(_movie.speed*100));
    _progress=[NSTimer scheduledTimerWithTimeInterval:MAX(.041667,delay/1e6) target:self
                                            selector:@selector(drawProgress:) userInfo:nil repeats:NO];
    _progress.tolerance=.004;
}
- (void)refresh:(NSTimer *)timer {
    if (!_movie.ready || (timer && !_movie.playing)) return;
    #ifdef EMBER_TESTS
    if (timer && _hidden) ++_hiddenUpdates;
    #endif
    if (!timer) [self drawProgress:nil];
    double t=_movie.time;
    if (_hidden) _line.now=t;
    if (_movie.playing) Send(@"quietTick",Millis(t),nil);
    else if (_subNames.count || _line.loopOut>=0 || !_sidebar.hidden) Send(@"tick",Millis(t),nil);
    if (!_private && CACurrentMediaTime()-_lastSave>=10) {
        Tap(@"persist"); _lastSave=CACurrentMediaTime();
    }
}
- (void)wakeAt:(int64_t)ms {
    if (!_movie.playing || _movie.error) return;
    // The renderer runs on its own clock. Park the UI until a real timeline
    // boundary or the next save, with a short retry if a seek is settling.
    [_tick invalidate]; _tick=nil;
    BOOL save=!_private;
    if (!save && ms<0) return;
    double delay=save ? 10-(CACurrentMediaTime()-_lastSave) : INFINITY;
    if (ms>=0) delay=MIN(delay,(ms/1000.-_movie.time)/_movie.speed);
    _tick=[NSTimer scheduledTimerWithTimeInterval:MAX(.005,delay) target:self selector:@selector(refresh:) userInfo:nil repeats:NO];
    _tick.tolerance=.003;
}
- (void)endActivity {
    if (_activity) { [NSProcessInfo.processInfo endActivity:_activity]; _activity=nil; }
}
- (void)play:(BOOL)on {
    measure(on?"play":"pause");
    if (!_movie || (on && _movie.error)) return;
    if (on) {
        [self cancelFrameRequest];
        [_movie play];
        if (!_activity && !_quiet) _activity=[NSProcessInfo.processInfo beginActivityWithOptions:NSActivityIdleDisplaySleepDisabled reason:@"Playing video"];
    } else { [_movie pause]; [_tick invalidate]; _tick=nil; [self refresh:nil]; [self endActivity]; }
    [_pip invalidatePlaybackState];
    [_buttons[@"toggle"] icon:on?@"pause.fill":@"play.fill" size:26];
    [self showControls];
    if (on && _hidden) [self refresh:nil];
    [self nowPlaying];
}
- (void)nowPlaying {
    if (_quiet) return;
    if (_private && _mediaKeysReady) {
        MPNowPlayingInfoCenter.defaultCenter.nowPlayingInfo=nil;
        return;
    }
    if (!_movie.ready || _nowPlayingPending) return;
    // Rate, seek and play events often arrive in one batch. Publish the
    // current state once and check privacy again after the queued events.
    _nowPlayingPending=YES;
    dispatch_async(dispatch_get_main_queue(),^{
        self->_nowPlayingPending=NO;
        if (!self->_movie.ready) return;
        if (!self->_mediaKeysReady) {
            [self mediaKeys];
            self->_mediaKeysReady=YES;
        }
        if (!self->_private) [self publishNowPlaying];
    });
}
- (void)publishNowPlaying {
    MPNowPlayingInfoCenter *center=MPNowPlayingInfoCenter.defaultCenter;
    center.nowPlayingInfo=@{MPMediaItemPropertyTitle:_filename.stringValue,
        MPMediaItemPropertyPlaybackDuration:@(_movie.duration),MPNowPlayingInfoPropertyElapsedPlaybackTime:@(_movie.time),
        MPNowPlayingInfoPropertyPlaybackRate:@(_movie.playing?_movie.speed:0)};
    center.playbackState=_movie.playing?MPNowPlayingPlaybackStatePlaying:MPNowPlayingPlaybackStatePaused;
}
- (void)mediaKeys {
    MPRemoteCommandCenter *cc=MPRemoteCommandCenter.sharedCommandCenter;
    NSArray *actions=@[@"toggle",@"play",@"pause",@"next",@"prev",@"forward",@"back"];
    NSArray *cmds=@[cc.togglePlayPauseCommand,cc.playCommand,cc.pauseCommand,cc.nextTrackCommand,cc.previousTrackCommand,cc.skipForwardCommand,cc.skipBackwardCommand];
    [cmds enumerateObjectsUsingBlock:^(MPRemoteCommand *cmd,NSUInteger idx,BOOL *stop){
        [cmd addTargetWithHandler:^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e){
            dispatch_async(dispatch_get_main_queue(),^{ if (self->_movie && !self->_route) Tap(actions[idx]); });
            return MPRemoteCommandHandlerStatusSuccess;
        }];
    }];
}
- (int64_t)readClock:(NSString *)key { return Millis(IS("time")?_movie.time:_movie.duration); }


#pragma mark - AppKit menus and keyboard

- (NSMenu *)addMenu:(NSString *)title {
    NSMenuItem *m=[[NSMenuItem alloc] initWithTitle:title action:nil keyEquivalent:@""];
    [NSApp.mainMenu addItem:m];
    m.submenu=[[NSMenu alloc] initWithTitle:title];
    return m.submenu;
}
- (void)menus {
    NSApp.mainMenu=[NSMenu new];
    NSMenu *app=[self addMenu:@"Ember"];
    [app addItemWithTitle:@"About Ember" action:@selector(about:) keyEquivalent:@""].target=self;
    [app addItem:NSMenuItem.separatorItem];
    [app addItemWithTitle:@"Hide Ember" action:@selector(hide:) keyEquivalent:@"h"];
    [app addItemWithTitle:@"Show All" action:@selector(unhideAllApplications:) keyEquivalent:@""];
    [app addItem:NSMenuItem.separatorItem];
    [app addItemWithTitle:@"Quit Ember" action:@selector(terminate:) keyEquivalent:@"q"];
}
- (void)about:(id)sender {
    [NSApp orderFrontStandardAboutPanelWithOptions:@{NSAboutPanelOptionCredits:[[NSAttributedString alloc] initWithString:@"A small, fast video player written in Blood.\nIncludes FFmpeg 8.1.4 (LGPL 2.1+) and dav1d 1.6.0.\nLicenses are inside the app, in Contents/Resources."]}];
}
- (void)menuItem:(NSMenu *)menu title:(NSString *)title event:(NSString *)event value:(NSInteger)v shortcut:(NSString *)shortcut checked:(BOOL)checked {
    NSString *ch=[shortcut stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"@^~"]];
    NSDictionary *arrows=@{@"←":@"\uF702",@"→":@"\uF703",@"↑":@"\uF700",@"↓":@"\uF701"};
    BOOL native=[event hasSuffix:@":"];
    NSMenuItem *item=[menu addItemWithTitle:title action:native?NSSelectorFromString(event):@selector(action:) keyEquivalent:arrows[ch]?:ch?:@""];
    item.keyEquivalentModifierMask=([shortcut containsString:@"@"]?NSEventModifierFlagCommand:0)|([shortcut containsString:@"^"]?NSEventModifierFlagShift:0)|([shortcut containsString:@"~"]?NSEventModifierFlagOption:0);
    if (!native) {
        item.target=self; item.representedObject=event; item.tag=v;
        if ([event isEqual:@"private"]) _privateItem=item;
        if ([event isEqual:@"reviewMenu"]) item.submenu=[[NSApp.mainMenu itemWithTitle:@"Review"].submenu copy];
    }
    if ([event isEqual:@"queuePolicy"]) {
        NSMenu *m=[[NSMenu alloc] initWithTitle:title];
        NSArray *labels=@[@"Play Next",@"Stop",@"Repeat Video",@"Repeat Queue"];
        for (NSInteger i=0;i<(NSInteger)labels.count;i++)
            [self menuItem:m title:labels[i] event:@"queueMode" value:i shortcut:@"" checked:i==_queueMode];
        item.submenu=m;
    }
    if (checked) item.state=NSControlStateValueOn;
    if (_commands && !native) [_commands copyShortcutTo:item];
}
- (BOOL)validateMenuItem:(NSMenuItem *)sender {
    if (sender.action!=@selector(action:)) return YES;
    NSString *key=sender.representedObject;
    if (_route) return NO;
    if (IS("hud")) { sender.state=_hud!=nil; return _movie.ready && !_movie.error; }
    if (IS("enhance")) return _movie.ready && _movie.audioIndex>=0 && !_window.attachedSheet;
    if (IS("openPlaylist")) return !_window.attachedSheet;
    if (IS("savePlaylist")) return !_private && _movie && _queueSize>0 && !_window.attachedSheet;
    if (IS("folderFind")) return !_window.attachedSheet;
    if (IS("bookmarkNotes")) return !_private && _movie.ready && !_window.attachedSheet;
    if (IS("skipSilence") || IS("waveform") || IS("autoSync") || IS("undoSync")) return [self speechAvailable:sender];
    if (IS("retry")) return _movie.error!=nil && !_fatal;
    if (IS("palette") || IS("bindings") || IS("intervals")) return YES;
    if (IS("fit")) sender.state=_fill==(sender.tag!=0) && _zoom==1 && ![self cropped];
    if (IS("swapTracks")) return _movie.ready && _secondTrack>=0;
    if (IS("autoFolder")) { sender.state=[_prefs boolForKey:@"autoFolder"]; return YES; }
    if (IS("folderQueue")) return _movie.ready && _queueSize==1;
    if (IS("clipMark")) return _movie.ready && (sender.tag || _line.loopIn>=0);
    if (IS("exportClip")) return _movie.ready && !_clip && !_window.attachedSheet &&
        has(@"mp4 mov m4v",_file) && (sender.tag || _line.loopIn>=0);
    if (IS("cancelClip")) return _clip!=nil;
    if (IS("copyLine") || IS("copyTranscript") || IS("lineLoop") || IS("lineJump"))
        return _movie.ready && _subNames.count;
    if (IS("saveFrame") || IS("numberedFrame") || IS("contactSheet") || IS("resetFrameFolder"))
        return _movie.ready && !_window.attachedSheet;
    if (IS("smartCrop")) { sender.state=[self cropped]; return _movie.ready && !_pip; }
    if (IS("surround")) sender.state=_movie.surroundEnabled;
    if (IS("surround") || IS("soundShift")) return _movie.ready && _movie.audioIndex>=0;
    if (IS("airplay")) return _movie.ready && !_pip && has(@"mp4 mov m4v",_file);
    if (IS("float")) return _movie.ready && !_pip;
    if (IS("recent")) return !_private;
    if (IS("queueMode")) sender.state=sender.tag==_queueMode;
    if (IS("precise")) sender.state=_line.precise;
    if (IS("preferSidecar")) sender.state=[_prefs boolForKey:@"preferSidecar"];
    if (IS("keepControls")) sender.state=_keepControls;
    if (IS("chapter")) return _movie.chapters.count>0;
    if (IS("prev")) return _index>0 && _movie;
    if (IS("next")) return _index+1<_queueSize && _movie;
    if ([key isKindOfClass:NSURL.class]) return YES;
    if ([@[@"browse",@"folder",@"private",@"close",@"clearHistory"] containsObject:key]) return YES;
    return _movie!=nil;
}
- (void)action:(NSMenuItem *)sender {
    id event=sender.representedObject;
    if ([event isKindOfClass:NSURL.class]) [self files:@[event]];
    else Send(event,sender.tag,nil);
}
- (void)volume:(NSSlider *)slider { Send(@"volume",slider.integerValue,nil); }
- (void)releaseSpace:(BOOL)toggle {
    if (_hold) {
        [_hold invalidate]; _hold=nil;
        if (_boosting) Tap(@"release");
        else if (toggle) Tap(@"toggle");
    }
    _boosting=NO;
}
- (BOOL)key:(NSEvent *)e {
    if ([_commands handleSheetKey:e]) return YES;
    if (e.window!=_window || _window.attachedSheet) return NO;
    if (e.type==NSEventTypeKeyUp) {
        if (e.keyCode==_holdKey && _hold) { [self releaseSpace:YES]; return YES; }
        return NO;
    }
    NSEventModifierFlags keys=NSEventModifierFlagShift|NSEventModifierFlagControl|NSEventModifierFlagOption|NSEventModifierFlagCommand;
    if ((e.keyCode==125 || e.keyCode==126) && (e.modifierFlags&keys)==NSEventModifierFlagOption && [self canMoveQueue]) {
        NSInteger from=_table.selectedRow<0?_index:_table.selectedRow;
        Send(@"moveQueue",from,@(from+(e.keyCode==126?-1:1)).stringValue);
        return YES;
    }
    if (e.keyCode==53 && _swiping) { [_stage resetGesture]; [self swipe:0 end:YES cancel:YES]; return YES; }
    if (e.keyCode==53) { Tap(@"escape"); return YES; }
    if ([_window.firstResponder isKindOfClass:NSTextView.class]) {
        if (!(e.modifierFlags&NSEventModifierFlagCommand)) {
            if (e.keyCode==125 || e.keyCode==126 || e.keyCode==36 || e.keyCode==76) {
                SEL action=e.keyCode==126?@selector(moveUp:):(e.keyCode==125?@selector(moveDown:):@selector(insertNewline:));
                return [self control:_search textView:(NSTextView *)_window.firstResponder doCommandBySelector:action];
            }
            return NO;
        }
        return NO;
    }
    if (!_sidebar.hidden && (e.keyCode==36 || e.keyCode==76)) { [self acceptRow:nil]; return YES; }
    NSMenuItem *item=[_commands itemForEvent:e];
    if (!item || ![self validateMenuItem:item]) return NO;
    if ([item.representedObject isEqual:@"toggle"]) {
        if (!e.isARepeat && !_hold) {
            _holdKey=e.keyCode;
            _hold=[NSTimer scheduledTimerWithTimeInterval:.32 repeats:NO block:^(NSTimer *t){
                if (self->_movie.playing) { self->_boosting=YES; Tap(@"boost"); }
            }];
        }
    } else [self action:item];
    return YES;
}
- (void)present:(NSMenu *)menu button:(NSView *)view {
    _hoverMenu=YES;
    [self showControls];
    NSView *v=(view && !view.hiddenOrHasHiddenAncestor)?view:_stage;
    NSPoint p=v==_stage?NSMakePoint(48,65):NSMakePoint(0,NSHeight(v.bounds));
    [menu popUpMenuPositioningItem:nil atLocation:p inView:v];
    _hoverMenu=NO;
    [self showControls];
}
- (void)recent {
    NSMenu *menu=[NSMenu new];
    for (NSString *path in [_prefs stringArrayForKey:@"recent"]) {
        NSMenuItem *item=[menu addItemWithTitle:path.lastPathComponent action:@selector(action:) keyEquivalent:@""];
        item.toolTip=path; item.target=self; item.representedObject=[NSURL fileURLWithPath:path];
    }
    if (!menu.numberOfItems) {
        [menu addItemWithTitle:@"No recent videos" action:nil keyEquivalent:@""];
    } else {
        [menu addItem:NSMenuItem.separatorItem];
        [self menuItem:menu title:@"Clear History and Bookmarks…" event:@"clearHistory" value:0 shortcut:@"" checked:NO];
    }
    [self present:menu button:_recent];
}
- (void)tracks {
    NSMenu *menu=[NSMenu new];
    [menu addItem:[NSMenuItem sectionHeaderWithTitle:@"AUDIO"]];
    NSInteger i=0;
    for (NSString *n in _movie.audioTracks) {
        [self menuItem:menu title:n event:@"audio" value:i shortcut:@"" checked:i==_movie.audioIndex]; i++;
    }
    if (!i) [menu addItemWithTitle:@"No playable audio" action:nil keyEquivalent:@""];
    else [self moreAudioOptions:menu];
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItem:[NSMenuItem sectionHeaderWithTitle:@"SUBTITLES"]];
    [self menuItem:menu title:@"Off" event:@"track" value:-1 shortcut:@"" checked:_selectedTrack<0];
    i=0;
    for (NSString *n in _subNames) {
        [self menuItem:menu title:n event:@"track" value:i shortcut:@"" checked:i==_selectedTrack]; i++;
    }
    [menu addItem:NSMenuItem.separatorItem];
    [self menuItem:menu title:@"Add Subtitle File…" event:@"addSub" value:0 shortcut:@"@^s" checked:NO];
    if (_subNames.count>1) {
        NSMenu *second=[NSMenu new];
        [self menuItem:second title:@"Off" event:@"secondTrack" value:-1 shortcut:@"" checked:_secondTrack<0];
        for (NSInteger j=0;j<(NSInteger)_subNames.count;j++) {
            if (j!=_selectedTrack) [self menuItem:second title:_subNames[j] event:@"secondTrack" value:j shortcut:@"" checked:j==_secondTrack];
        }
        if (_secondTrack>=0) {
            [second addItem:NSMenuItem.separatorItem];
            [self menuItem:second title:@"Swap with Primary" event:@"swapTracks" value:0 shortcut:@"" checked:NO];
            [self menuItem:second title:@"Earlier by 100 ms" event:@"secondDelay" value:-100 shortcut:@"" checked:NO];
            [self menuItem:second title:@"Later by 100 ms" event:@"secondDelay" value:100 shortcut:@"" checked:NO];
            if (_secondDelay) [self menuItem:second title:@"Reset Second Timing" event:@"secondDelay" value:-_secondDelay shortcut:@"" checked:NO];
        }
        [menu addItemWithTitle:@"Second Subtitles" action:nil keyEquivalent:@""].submenu=second;
    }
    [self menuItem:menu title:@"Prefer Matching Subtitle File" event:@"preferSidecar" value:0 shortcut:@"" checked:[_prefs boolForKey:@"preferSidecar"]];
    if (_delay) [self menuItem:menu title:@"Reset Subtitle Timing" event:@"delay" value:-_delay shortcut:@"" checked:NO];
    [self menuItem:menu title:@"Replay Last Line" event:@"replay" value:0 shortcut:@"r" checked:NO];
    if (!_private) {
        [menu addItem:NSMenuItem.separatorItem];
        [self menuItem:menu title:@"Use These Languages for This Folder" event:@"folderLanguages" value:1 shortcut:@"" checked:NO];
        if ([self folderChoices]) [self menuItem:menu title:@"Forget Folder Languages" event:@"folderLanguages" value:0 shortcut:@"" checked:NO];
    }
    if (_movie.unavailableTracks.count) {
        [menu addItem:NSMenuItem.separatorItem];
        [menu addItem:[NSMenuItem sectionHeaderWithTitle:@"UNAVAILABLE IN THIS BUILD"]];
        for (NSString *n in _movie.unavailableTracks) [menu addItemWithTitle:n action:nil keyEquivalent:@""];
    }
    [self present:menu button:_buttons[@"tracks"]];
}
- (void)contextMenu:(NSEvent *)event { Tap(_movie?@"options":@"recent"); }
- (void)mini {
    if (_window.styleMask&NSWindowStyleMaskFullScreen) { [self toast:@"Exit full screen first"]; return; }
    _mini=!_mini;
    if (_mini) {
        _preMini=_window.frame;
        NSRect area=(_window.screen ?: NSScreen.mainScreen).visibleFrame;
        _window.minSize=PlayerMinimum;
        NSSize size=[self fittedSizeIn:area.size proposed:NSZeroSize];
        _window.level=NSFloatingWindowLevel;
        _window.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary;
        [_window setFrame:NSMakeRect(NSMaxX(area)-size.width-22,NSMinY(area)+22,size.width,size.height) display:YES
                  animate:!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion];
        if (!_sidebar.hidden) Tap(@"escape");
    } else {
        _window.minSize=PlayerMinimum;
        _window.level=NSNormalWindowLevel;
        _window.collectionBehavior=NSWindowCollectionBehaviorFullScreenPrimary;
        [_window setFrame:_preMini display:YES animate:!NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion];
    }
    [self updateWindowRefitting:NO];
    [_buttons[@"pip"] icon:_mini?@"pip.exit":@"pip.enter" size:16];
    [self layout];
}
- (void)snapshot {
    CVPixelBufferRef buf=[_movie copyPicture];
    if (!buf) { [self toast:@"No frame available"]; return; }
    CIImage *img=[CIImage imageWithCVPixelBuffer:buf];
    if (_angle) img=[img imageByApplyingOrientation:(int[]){1,6,3,8}[_angle%4]];
    CGImageRef image=[[CIContext context] createCGImage:img fromRect:img.extent];
    CVPixelBufferRelease(buf);
    if (!image) return;
    NSImage *still=[[NSImage alloc] initWithCGImage:image size:NSZeroSize];
    CGImageRelease(image);
    [NSPasteboard.generalPasteboard clearContents];
    [NSPasteboard.generalPasteboard writeObjects:@[still]];
    [self toast:@"Frame copied"];
}
- (void)info {
    NSAlert *a=[NSAlert new]; a.messageText=_file.lastPathComponent;
    a.informativeText=[NSString stringWithFormat:@"%.0f × %.0f   ·   %.2f fps   ·   %@\n\nAudio\n%@\n\nSubtitles\n%@",
        _movie.size.width,_movie.size.height,_movie.fps,ClockString(_movie.duration),
        _movie.audioTracks.count?[_movie.audioTracks componentsJoinedByString:@"\n"]:@"None",
        _subNames.count?[_subNames componentsJoinedByString:@"\n"]:@"None"];
    a.informativeText=[a.informativeText stringByAppendingFormat:@"\n\nColor tags\n%@\n\nAudio output\n%ld channels · %+.0f ms",_movie.colorDescription,(long)_movie.audioChannels,_movie.audioDelay*1000];
    [a beginSheetModalForWindow:_window completionHandler:nil];
}

#include "Crop.inc"
#include "Presentation.inc"
#include "Stills.inc"

#pragma mark - Apply Blood commands
- (void)execute:(NSString *)key value:(int64_t)v text:(NSString *)text {
    if (IS("controls") || IS("top")) {
        NSArray *parts=[text componentsSeparatedByString:@"|"];
        EmberButton *b=[EmberButton action:parts[0] icon:parts[1] help:parts[2]];
        _buttons[parts[0]]=b;
        if (IS("top")) [_top addObject:b];
    } else if (IS("show")) {
        _commands=[[EmberCommands alloc] initWithMenu:NSApp.mainMenu defaults:_prefs];
        [self buildWindow];
    }
    else if (IS("menu")) _current=[self addMenu:text];
    else if (IS("item") || IS("choice")) {
        NSArray *parts=[text componentsSeparatedByString:@"|"];
        if (IS("item")) [self menuItem:_current title:parts[0] event:parts[1] value:v shortcut:parts[2] checked:NO];
        else {
            BOOL rate=[parts[0] isEqual:@"rate"];
            NSString *title=rate?[NSString stringWithFormat:@"%g×",v/100.]:parts[1];
            [self menuItem:_current title:title event:parts[0] value:v shortcut:@"" checked:rate && [parts[1] isEqual:@"selected"]];
        }
    } else if (IS("separator")) [_current addItem:NSMenuItem.separatorItem];
    else if (IS("beginOptions")) _current=[NSMenu new];
    else if (IS("popup")) [self present:_current button:_buttons[text]];
    else if (IS("open")) { _index=v; [self open:text]; }
    else if (IS("browse")||IS("folder")||IS("addSub")) [self browse:key];
    else if (IS("queueSource")) _queueSource=_private?nil:text;
    else if (IS("detachPlaylist")) _queueSource=nil;
    else if (IS("openPlaylist")) [self openPlaylist];
    else if (IS("writePlaylist")) [self writePlaylist:text];
    else if (IS("selectMoved")) [self selectMoved:v];
    else if (IS("preload")) [ReelMedia preloadURL:!_private && text.length?[NSURL fileURLWithPath:text isDirectory:NO]:nil];
    else if (IS("recent") && !_private) [self recent];
    else if (IS("private")) {
        [self closeLibrary];
        _private=v!=0; _privateItem.state=_private;
        _privacy.selected=_private; _recentGlass.hidden=_recent.hidden=_private||_movie!=nil;
        if (_private) {
            _queueSource=nil;
            [ReelMedia preloadURL:nil];
            _nextTitle.stringValue=@"Next video";
        }
        _window.title=(_private || !_movie)?@"Ember":_filename.stringValue;
        [self refresh:nil];
        [self nowPlaying]; [self layout];
    } else if (IS("clearHistory")) {
        NSAlert *ask=[NSAlert new];ask.messageText=@"Clear playback history and bookmarks?";
        ask.informativeText=@"Ember will forget recent videos, saved positions and bookmarks. Your video files will stay in place.";
        [ask addButtonWithTitle:@"Clear"];[ask addButtonWithTitle:@"Cancel"];
        [ask beginSheetModalForWindow:_window completionHandler:^(NSModalResponse r){
            if (r==NSAlertFirstButtonReturn) {
                for (NSString *name in @[@"history",@"recent",@"folderTracks",@"queueHistory"]) [self->_prefs removeObjectForKey:name];
                [self refreshLibraryMarks:@[]];
            }
        }];
    } else if (IS("home")) [self home];
    else if (IS("close")) { if (_movie) Tap(@"home");else [_window performClose:nil]; }
    else if (IS("play")) [self play:v];
    else if (IS("wake")) [self wakeAt:v];
    else if (IS("frame")) [self resolveFrame:_movie.time step:v];
    else if (IS("snapFrame")) [self resolveFrame:v/1000. step:0];
    else if (IS("seek")) {
        [self cancelFrameRequest];
        [_movie seek:v/1000.]; [self refresh:nil]; [self nowPlaying];
    } else if (IS("toast")) [self toast:text];
    else if (IS("volume")) {
        _volume.integerValue=v;
        _movie.volume=_testing?0:v/100.;
        [_buttons[@"mute"] icon:v==0?@"speaker.slash.fill":(v<50?@"speaker.wave.1.fill":@"speaker.wave.2.fill") size:16];
        measure("volume applied");
    } else if (IS("rate") || IS("boostRate")) {
        if (IS("rate")) _baseRate=v;
        _movie.speed=v/100.;
        [self refresh:nil];
        _buttons[@"speed"].title=[NSString stringWithFormat:@"%g×",v/100.];
        if (_movie.ready && IS("rate") && _hidden) [self toast:_buttons[@"speed"].title];
        [self nowPlaying];
    } else if (IS("caption2")) {
        EmberSetCaption(_secondCaption,text,v);
        [self layout];
    } else if (IS("secondTrack")) {
        _secondTrack=v; [self updateFindHint]; [self refresh:nil];
    } else if (IS("secondOffset")) {
        _secondDelay=v; [self refresh:nil];
    } else if (IS("caption")) {
        EmberSetCaption(_caption,text,v);
        [self layout];
    } else if (IS("font")) {
        _captionScale=MAX(-12,MIN(20,_captionScale+v)); [self layout];
    } else if (IS("anchor")) { _line.anchor=v/1000.; _line.needsDisplay=YES; }
    else if (IS("loopIn")) { _line.loopIn=v/1000.; _line.needsDisplay=YES; }
    else if (IS("loopOut")) {
        _line.selectionOnly=[text isEqual:@"selection"];
        _buttons[@"loop"].selected=_line.loopIn>=0 && !_line.selectionOnly;
        _line.loopOut=v/1000.;
        _line.needsDisplay=YES;
        [self refresh:nil];
        if (!_hidden) [self showControls];
    }
    else if (IS("save")) [self store:v bookmark:nil];
    else if (IS("storeMark")) [self store:v bookmark:text];
    else if (IS("panel")) [self panel:text];
    else if (IS("palette") || IS("bindings") || IS("intervals")) {
        [_commands showIn:_window page:IS("palette")?0:(IS("bindings")?1:2)];
    }
    else if (IS("skipSeconds")) [self skipIndex:v seconds:text.integerValue];
    else if (IS("tracks")) [self tracks];
    else if (IS("audio") && v>=0 && v<(NSInteger)_movie.audioTracks.count) { [self resetSpeech]; _movie.audioIndex=v; [self toast:_movie.audioTracks[v]]; }
    else if (IS("offset")) { _delay=v; [self refresh:nil]; }
    else if (IS("track")) { [self resetSync]; _selectedTrack=v; [self updateFindHint]; [self refresh:nil]; }
    else if (IS("sidecar")) { [_subNames addObject:text.length?text:@"External subtitles"]; if (!_hidden) [self showControls]; }
    else if (IS("folderLanguages")) [self rememberLanguages:v!=0];
    else if (IS("soundShift")) {
        [self resetSpeech];
        _movie.audioDelay=v?_movie.audioDelay+v/1000.:0;
        [self toast:[NSString stringWithFormat:@"Audio · %+.0f ms",_movie.audioDelay*1000]];
    }
    else if (IS("surround")) {
        _movie.surroundEnabled=!_movie.surroundEnabled;
        [_prefs setBool:_movie.surroundEnabled forKey:@"multichannel"];
        [self toast:_movie.surroundEnabled?@"Multichannel PCM when available":@"Stereo output"];
    }
    else if (IS("upNext")) [self upNext:v path:text];
    else if (IS("full")) { if (_mini) [self mini]; [_window toggleFullScreen:nil]; }
    else if (IS("escape")) {
        if (_window.styleMask&NSWindowStyleMaskFullScreen) [_window toggleFullScreen:nil];
        else if (_mini) [self mini];
        else if (_movie) [self showControls];
    } else if (IS("rotate")) { _angle=(_angle+1)%4; [self updateWindowRefitting:YES]; [self layout]; }
    else if (IS("snapshot")) [self snapshot];
    else if (IS("stills")) [self stills:v plan:text];
    else if (IS("copyText")) [self copyText:text transcript:v!=0];
    else if (IS("saveClip")) [self saveClipFrom:v to:text.longLongValue];
    else if (IS("cancelClip")) [_clip cancel];
    else if (IS("airplay")) [self routeVideo];
    else if (IS("pip")) [self pictureInPicture];
    else if (IS("float")) [self mini];
    else if (IS("watch")) { if (!_sidebar.hidden) Tap(@"escape"); else [self showControls]; }
    else if (IS("scanFolder")) [self scanFolder:v];
    else if (IS("autoFolder")) [_prefs setBool:v forKey:@"autoFolder"];
    else if (IS("queueIndex")) { _index=v; [self layout]; }
    else if (IS("queueSize")) {
        _queueSize=v;
        _queueFolder.hidden=![_panel isEqual:@"list"] || v!=1;
        if ([_panel isEqual:@"list"]) _panelTitle.stringValue=[NSString stringWithFormat:@"Play queue  ·  %ld",_queueSize];
        [self layout];
    }
    else if (IS("queueMode")) { _queueMode=v; [_prefs setInteger:v forKey:@"queueMode"]; [self refresh:nil]; }
    else if (IS("framing")) [self framingMenu];
    else if (IS("smartCrop")) [self smartCrop];
    else if (IS("folderFind")) [self folderFind];
    else if (IS("bookmarkNotes")) [self bookmarkNotes];
    else if (IS("librarySidecar")) [self librarySidecar:text];
    else if (IS("skipSilence") || IS("waveform") || IS("autoSync") || IS("syncUndo")) [self speech:key value:v];
    else if (IS("fit")) { [self resetCrop]; _pan=CGPointZero; _fill=v!=0; [self setZoom:1]; }
    else if (IS("zoom")) { if (!v) _fill=NO; [self setZoom:v?_zoom*pow(1.2,v):1]; }
    else if (IS("chapter")) [self moveChapter:v];
    else if (IS("preferSidecar")) [_prefs setBool:![_prefs boolForKey:@"preferSidecar"] forKey:@"preferSidecar"];
    else if (IS("precise")) {
        _line.precise=!_line.precise; [_prefs setBool:_line.precise forKey:@"precise"];
        _duration.stringValue=TimeLabel(_movie.duration,_line.precise);
        [self showControls]; [self refresh:nil]; [self layout];
    } else if (IS("keepControls")) {
        _keepControls=!_keepControls;
        [_prefs setBool:_keepControls forKey:@"keepControls"];
        [_hideTimer invalidate]; _hideTimer=nil;
        [self updateWindowRefitting:YES]; [self showControls]; [self layout];
    }
    else if (IS("reveal") && _file) [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[_file]];
    else if (IS("hud") && _movie.ready) {
        if (_hud) { [_hud stop]; _hud=nil; }
        else {
            _hud=[[EmberHUD alloc] initWithMovie:_movie];
            [_stage addSubview:_hud positioned:NSWindowBelow relativeTo:_toast];
            [self layout];
        }
    }
    else if (IS("enhance") && _movie.ready && _movie.audioIndex>=0 && !_window.attachedSheet) {
        EmberEqualizer *sheet=[[EmberEqualizer alloc] initWithDefaults:_prefs movie:_movie];
        sheet.appearance=_window.appearance;
        [_window beginSheet:sheet completionHandler:nil];
    }
    else if (IS("info")) [self info];
    else if (IS("fatal")) { _fatal=YES; [_movie pause]; [self failed:text]; }
}

#ifdef EMBER_TESTS
#include "../tests/AppTest.inc"
#endif
@end

int main(int argc,const char *argv[]) {
    @autoreleasepool {
        #ifdef EMBER_TESTS
        start=CACurrentMediaTime();
        #endif
        measure("main");
        App *controller=[App new];
        if (argc>1) [controller prepareArguments];
        NSApplication *application=[NSApplication sharedApplication];
        measure("sharedApplication");
        [controller prepareDisplay];
        application.delegate=controller;
        [application run];
        (void)controller;
    }
    return 0;
}
