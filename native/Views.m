#import "EmberSpeech.h"
#import "ember.h"
#import <QuartzCore/QuartzCore.h>
#import "Views.h"
NSColor *Accent(void) {
    return [NSColor colorWithSRGBRed:1 green:0.48 blue:0.32 alpha:1];
}
NSImage *Symbol(NSString *name,CGFloat size,NSFontWeight weight) {
    NSImage *image=[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    return [image imageWithSymbolConfiguration:[NSImageSymbolConfiguration configurationWithPointSize:size weight:weight]];
}
NSString *ClockString(double sec) {
    long s=(long)fmax(0,sec);
    if (s>=3600) return [NSString stringWithFormat:@"%ld:%02ld:%02ld",s/3600,s/60%60,s%60];
    return [NSString stringWithFormat:@"%02ld:%02ld",s/60,s%60];
}
NSString *TimeLabel(double sec,BOOL precise) {
    if (!precise) return ClockString(sec);
    long long ms=llround(fmax(0,sec)*1000);
    return [NSString stringWithFormat:@"%@.%03lld",ClockString(ms/1000),ms%1000];
}

@interface GlassContent : NSView
@end
@implementation GlassContent
- (BOOL)isFlipped { return YES; }
@end

@implementation EmberGlass {
    CGFloat _radius;
    NSView *_effect;
}
- (instancetype)initWithRadius:(CGFloat)radius {
    if (!(self=[super initWithFrame:NSMakeRect(0,0,36,36)])) return nil;
    _radius=radius;
    _interior=[[GlassContent alloc] initWithFrame:self.bounds];
    _interior.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    [self applyMaterial];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(accessibilityChanged:)
        name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    return self;
}
- (void)accessibilityChanged:(NSNotification *)note { [self applyMaterial]; }
- (void)applyMaterial {
    [_interior removeFromSuperview];
    [_effect removeFromSuperview];
    _effect=nil;
    _interior.frame=self.bounds;
    NSWorkspace *mac=NSWorkspace.sharedWorkspace;
    BOOL solid=mac.accessibilityDisplayShouldReduceTransparency || mac.accessibilityDisplayShouldIncreaseContrast;
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0,*)) {
        if (!solid) {
            NSGlassEffectView *glass=[[NSGlassEffectView alloc] initWithFrame:self.bounds];
            glass.style=NSGlassEffectViewStyleRegular;
            glass.cornerRadius=_radius;
            glass.tintColor=[NSColor colorWithWhite:.075 alpha:.20];
            glass.contentView=_interior;
            _effect=glass;
        }
    }
#endif
    if (!_effect) {
        NSView *back=[[NSView alloc] initWithFrame:self.bounds];
        back.wantsLayer=YES;
        back.layer.cornerRadius=_radius;
        back.layer.cornerCurve=kCACornerCurveContinuous;
        back.layer.borderWidth=solid?1:.65;
        back.layer.borderColor=[NSColor colorWithWhite:1 alpha:solid?.65:.22].CGColor;
        back.layer.backgroundColor=[NSColor colorWithWhite:.13 alpha:solid?1:.92].CGColor;
        [back addSubview:_interior];
        _effect=back;
    }
    _effect.autoresizingMask=NSViewWidthSizable|NSViewHeightSizable;
    [self addSubview:_effect];
}
- (void)dealloc {
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
}
@end

NSTextField *Label(NSString *text,CGFloat size,NSFontWeight weight,CGFloat alpha) {
    NSTextField *f=[NSTextField labelWithString:text];
    f.textColor=[NSColor colorWithWhite:1 alpha:alpha];
    f.font=[NSFont systemFontOfSize:size weight:weight];
    f.lineBreakMode=NSLineBreakByTruncatingTail;
    return f;
}

@implementation EmberButton {
    BOOL _hover;
    NSTrackingArea *_area;
}
+ (instancetype)action:(NSString *)name icon:(NSString *)symbol help:(NSString *)title {
    EmberButton *b=[[self alloc] initWithFrame:NSMakeRect(0,0,36,36)];
    b.identifier=name;
    b.toolTip=title;
    b.accessibilityLabel=title;
    b.bordered=NO;
    b.title=@"";
    b.rounding=9;
    b.font=[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    b.target=b;
    b.action=@selector(tap:);
    b.focusRingType=NSFocusRingTypeExterior;
    if (symbol) [b icon:symbol size:16];
    return b;
}
- (void)tap:(id)sender { Tap(self.identifier); }
- (void)icon:(NSString *)symbol size:(CGFloat)size {
    self.image=Symbol(symbol,size,NSFontWeightMedium);
    self.imagePosition=NSImageOnly;
    self.imageScaling=NSImageScaleNone;
    self.contentTintColor=NSColor.whiteColor;
}
- (void)setSelected:(BOOL)v { _selected=v;self.needsDisplay=YES; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_area) [self removeTrackingArea:_area];
    _area=[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingActiveInKeyWindow|NSTrackingInVisibleRect|NSTrackingMouseEnteredAndExited owner:self userInfo:nil];
    [self addTrackingArea:_area];
}
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor]; }
- (void)mouseEntered:(NSEvent *)e { _hover=YES; self.needsDisplay=YES; }
- (void)mouseExited:(NSEvent *)e { _hover=NO; self.needsDisplay=YES; }
- (void)drawRect:(NSRect)dirty {
    NSRect r=NSInsetRect(self.bounds,0.5,0.5);
    NSBezierPath *p=[NSBezierPath bezierPathWithRoundedRect:r xRadius:_rounding yRadius:_rounding];
    BOOL down=self.highlighted;
    if (_primary) {
        [[NSColor colorWithWhite:1 alpha:.97] setFill]; [p fill];
    }
    if (_soft || _selected || down || _hover) {
        NSColor *fill=_segment && _selected ? [NSColor colorWithWhite:1 alpha:.20] : _selected ? [Accent() colorWithAlphaComponent:0.23] : [NSColor colorWithWhite:down?0:1 alpha:down?.14:(_hover?.16:(_primary?0:.085))];
        [fill setFill]; [p fill];
    }
    if (_soft || _primary) {
        [[NSColor colorWithWhite:1 alpha:0.16] setStroke]; [p stroke];
    }
    NSColor *tint=_primary?[NSColor colorWithWhite:.055 alpha:1]:(_selected && !_segment ? Accent():NSColor.whiteColor);
    if (!self.enabled) tint=[tint colorWithAlphaComponent:.32];
    NSDictionary *a=@{NSFontAttributeName:self.font,NSForegroundColorAttributeName:tint};
    NSSize text=[self.title sizeWithAttributes:a],im=self.image.size;
    CGFloat gap=(self.title.length && self.image)?8:0;
    CGFloat x=round((NSWidth(r)-text.width-im.width-gap)/2)+0.5;
    if (self.image) {
        NSRect box=NSMakeRect(x,round(NSMidY(r)-im.height*.5),im.width,im.height);
        [NSGraphicsContext saveGraphicsState];
        CGContextRef ctx=NSGraphicsContext.currentContext.CGContext;
        CGContextBeginTransparencyLayer(ctx,NULL);
        [self.image drawInRect:box fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        [tint setFill]; NSRectFillUsingOperation(box,NSCompositingOperationSourceIn);
        CGContextEndTransparencyLayer(ctx);
        [NSGraphicsContext restoreGraphicsState];
    }
    if (self.title.length) [self.title drawAtPoint:NSMakePoint(x+im.width+gap,round(NSMidY(r)-text.height/2)) withAttributes:a];
}
@end

@implementation Stage {
    NSTrackingArea *_area;
    NSPoint _down;
    NSTimeInterval _downTime;
    BOOL _moved;
    NSInteger _axis;
    BOOL _seeking;
    double _dx,_dy;
    NSTimer *_scrollTimer;
}
- (BOOL)isFlipped {return YES;}
- (BOOL)acceptsFirstResponder {return YES;}
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return self.watching; }
- (void)layout { [super layout]; if (self.onLayout) self.onLayout(); }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    // InVisibleRect follows resizes. Keep the same area as controls appear
    // and disappear so layout changes don't manufacture another entry.
    if (_area) return;
    NSTrackingAreaOptions options=NSTrackingActiveAlways|NSTrackingInVisibleRect|NSTrackingEnabledDuringMouseDrag|
                                  NSTrackingMouseMoved|NSTrackingMouseEnteredAndExited;
    _area=[[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil];
    [self addTrackingArea:_area];
}
- (void)trackPointerAt:(NSPoint)windowPoint {
    if (self.pointerInside) self.pointerInside(NSPointInRect([self convertPoint:windowPoint fromView:nil],self.bounds));
}
- (void)mouseEntered:(NSEvent *)event { if (self.pointerInside) self.pointerInside(YES); }
- (void)mouseExited:(NSEvent *)event { if (self.pointerInside) self.pointerInside(NO); }
- (void)mouseMoved:(NSEvent *)event { [self trackPointerAt:event.locationInWindow]; }
- (void)mouseDown:(NSEvent *)event {
    if (event.clickCount>1) [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(click) object:nil];
    _down=event.locationInWindow; _downTime=event.timestamp; _moved=NO;
    if (self.pointerInside) self.pointerInside(YES);
    [self.window makeFirstResponder:self];
}
- (void)mouseDragged:(NSEvent *)event {
    NSPoint next=event.locationInWindow;
    if (!_moved && hypot(next.x-_down.x,next.y-_down.y)<=3) return;
    _moved=YES;
    if (!self.pan || !self.pan(next.x-_down.x,_down.y-next.y))
        [self.window performWindowDragWithEvent:event];
    _down=next;
}
- (void)mouseUp:(NSEvent *)event {
    [self trackPointerAt:event.locationInWindow];
    if (_moved) return;
    if (event.clickCount==2) {
        if (self.watching) self.clickAction(YES); else Tap(@"browse");
    }
    else if (event.clickCount==1 && self.watching) {
        // Reveal immediately on mouse-down. Wait only for the remaining
        // double-click interval before committing the playback change.
        if (self.instantClick) { [self click]; return; }
        NSTimeInterval wait=NSEvent.doubleClickInterval-(event.timestamp-_downTime);
        [self performSelector:@selector(click) withObject:nil afterDelay:MAX(0,wait)];
    }
}
- (void)click { if (self.watching && self.clickAction) self.clickAction(NO); }
- (void)rightMouseDown:(NSEvent *)e { if (self.context) self.context(e); }
- (void)resetGesture {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(click) object:nil];
    _axis=0; _dx=_dy=0; _seeking=NO;
    [_scrollTimer invalidate];
    _scrollTimer=nil;
}
- (void)finishScroll:(BOOL)cancel {
    if (_seeking && self.seekGesture) self.seekGesture((_axis==1?-_dx:_dy)*.035,YES,cancel);
    [self resetGesture];
}
- (void)scrollX:(CGFloat)x y:(CGFloat)y phase:(NSEventPhase)phase {
    if (phase&NSEventPhaseBegan) [self finishScroll:NO];
    if (!isfinite(x) || !isfinite(y)) return;
    _dx=fmax(-1e6,fmin(1e6,_dx+x));
    _dy=fmax(-1e6,fmin(1e6,_dy+y));
    if (!_axis) _axis=ember_scroll_axis(llround(fabs(_dx)),llround(fabs(_dy)));
    if (_axis) {
        NSString *mode=_axis==1?self.horizontal:self.vertical;
        double delta=_axis==1?-_dx:_dy;
        if ([mode isEqual:@"seek"] && self.seekGesture) {
            _seeking=YES;
            self.seekGesture(delta*.035,NO,NO);
        } else if ([mode isEqual:@"volume"]) {
            NSInteger amount=trunc(delta*.4);
            if (amount) {
                if (_axis==1) _dx+=amount/.4; else _dy-=amount/.4;
                Send(@"adjustVolume",amount,nil);
            }
        }
    }
    if (phase&(NSEventPhaseEnded|NSEventPhaseCancelled)) {
        [self finishScroll:(phase&NSEventPhaseCancelled)!=0]; return;
    }
    // Some mice send precise deltas without any phase information.
    NSTimeInterval idle=phase==NSEventPhaseNone?.18:.65;
    if (_scrollTimer.valid) _scrollTimer.fireDate=[NSDate dateWithTimeIntervalSinceNow:idle];
    else {
        __weak Stage *weak=self;
        _scrollTimer=[NSTimer scheduledTimerWithTimeInterval:idle repeats:NO block:^(NSTimer *t){ [weak finishScroll:NO]; }];
    }
}
- (void)scrollWheel:(NSEvent *)e {
    if (!self.watching || e.momentumPhase || e.phase==NSEventPhaseMayBegin) return;
    if (self.pointerInside) self.pointerInside(YES);
    CGFloat x=e.scrollingDeltaX,y=e.scrollingDeltaY;
    if (e.hasPreciseScrollingDeltas) [self scrollX:x y:y phase:e.phase];
    else {
        BOOL horizontal=fabs(x)>fabs(y);
        CGFloat delta=horizontal?-x:y;
        NSString *mode=horizontal?self.horizontal:self.vertical;
        if ([mode isEqual:@"seek"]) Send(@"relative",llround(delta*1500),nil);
        else if ([mode isEqual:@"volume"]) Send(@"adjustVolume",llround(delta*3),nil);
    }
}
- (void)magnifyWithEvent:(NSEvent *)event {
    if (!self.disablePinch && self.watching && self.magnify && isfinite(event.magnification)) self.magnify(event.magnification);
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    if (![sender.draggingPasteboard canReadObjectForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}]) return NSDragOperationNone;
    self.draggingFiles=YES;
    self.layer.borderColor=Accent().CGColor;
    self.layer.borderWidth=3;
    self.layer.cornerRadius=16;
    return NSDragOperationCopy;
}
- (void)draggingExited:(id<NSDraggingInfo>)sender { self.draggingFiles=NO; self.layer.borderWidth=0; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    [self draggingExited:sender];
    NSArray *urls=[sender.draggingPasteboard readObjectsForClasses:@[NSURL.class] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
    if (urls.count) self.files(urls);
    return urls.count>0;
}
@end

@implementation PlayerControls {
    BOOL _visible;
}
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)point {
    if (!_visible) return nil;
    NSView *hit=[super hitTest:point];
    return hit==self ? nil : hit; // The video handles clicks between controls.
}
- (void)setVisible:(BOOL)visible animated:(BOOL)animated {
    _visible=visible;
    if (!animated || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        self.hidden=!visible;
        self.alphaValue=visible?1:0;
        return;
    }
    self.hidden=NO;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration=visible?.13:.18;
        self.animator.alphaValue=visible?1:0;
    } completionHandler:^{
        if (!visible && !self->_visible) self.hidden=YES;
    }];
}
@end

@implementation Shade
- (NSView *)hitTest:(NSPoint)point {return nil;}
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.wantsLayer=YES;
        self.top=NO;
    }
    return self;
}
- (CALayer *)makeBackingLayer { return [CAGradientLayer layer]; }
- (void)setTop:(BOOL)top {
    _top=top;
    // Keep the full-width overlays on the compositor. Redrawing these in
    // a 16-bit backing store stalls the first frame and every live resize.
    CAGradientLayer *shade=(CAGradientLayer *)self.layer;
    shade.colors=@[(id)[NSColor colorWithWhite:0 alpha:.79].CGColor,(id)NSColor.clearColor.CGColor];
    shade.startPoint=CGPointMake(.5,top?1:0);
    shade.endPoint=CGPointMake(.5,top?0:1);
}
@end

@implementation TimelineView {
    NSTrackingArea *_area;
    BOOL _hover;
    CGFloat _lastX;
    double _fraction;
}
- (BOOL)isAccessibilityElement {return YES;}
- (NSString *)accessibilityRole {return NSAccessibilitySliderRole;}
- (NSString *)accessibilityLabel {return @"Playback position";}
- (id)accessibilityValue {return ClockString(_now);}
- (BOOL)accessibilityPerformIncrement {Tap(@"forward");return YES;}
- (BOOL)accessibilityPerformDecrement {Tap(@"back");return YES;}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_area) [self removeTrackingArea:_area];
    _area=[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingActiveInKeyWindow|NSTrackingInVisibleRect|NSTrackingMouseEnteredAndExited|NSTrackingMouseMoved owner:self userInfo:nil];
    [self addTrackingArea:_area];
}
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor]; }
- (void)drawRect:(NSRect)dirty {
    double w=self.bounds.size.width-12, y=NSMidY(self.bounds), h=_hover||_dragging?5:3;
    double r=_dragging?_fraction:MIN(1,_now/fmax(.001,_duration));
    if (_waveform.length) EmberDrawWaveform(_waveform,w,y,r);
    NSRect bar=NSMakeRect(6,y-h/2,w,h);
    [[NSColor colorWithWhite:1 alpha:.32] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:h/2 yRadius:h/2] fill];
    [Accent() setFill];
    bar.size.width=w*r;
    [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:h/2 yRadius:h/2] fill];
    for (NSDictionary *m in _marks) {
        double x=[m[@"time"] doubleValue]/fmax(.001,_duration);
        if (x>0 && x<1) {
            [[NSColor colorWithWhite:0 alpha:.7] setFill];
            NSRectFill(NSMakeRect(5+w*x,y-h/2,2,h));
        }
    }
    if (_loopIn>=0 && _loopOut>_loopIn && _duration>0) {
        CGFloat a=6+w*_loopIn/_duration, b=6+w*_loopOut/_duration;
        NSColor *gold=[NSColor colorWithSRGBRed:1 green:.82 blue:.46 alpha:_selectionOnly?.90:.65];
        [gold setFill];
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(a,y-2.5,b-a,5) xRadius:2 yRadius:2] fill];
    }
    double times[]={_anchor,_loopIn,_loopOut};
    for (int i=0;i<3;i++) {
        if (times[i]<0 || _duration<=0) continue;
        CGFloat x=6+w*times[i]/_duration;
        [[NSColor colorWithSRGBRed:1 green:.82 blue:.46 alpha:1] setFill];
        NSRectFill(NSMakeRect(x-1,y-6,2,12));
    }
    CGFloat radius=_hover||_dragging?6:4;
    [NSColor.whiteColor setFill];
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(6+w*r-radius,y-radius,2*radius,2*radius)] fill];
}
- (void)hoverAt:(NSEvent *)e {
    if (_duration<=0) return;
    NSPoint p=[self convertPoint:e.locationInWindow fromView:nil];
    double width=self.bounds.size.width-12;
    double fraction=(p.x-6)/width;
    if (_dragging && p.y>50) fraction=_fraction+(p.x-_lastX)/width/(p.y>110?25:6);
    _lastX=p.x;
    _fraction=fmin(1,fmax(0,fraction));
    double time=_fraction*_duration;
    if (_dragging) Send(@"scrub",Millis(time),nil);
    [self previewTimeAt:time];
}
- (void)previewTimeAt:(double)time {
    if (_duration<=0) return;
    _fraction=MIN(1,MAX(0,time/_duration));
    double width=MAX(1,self.bounds.size.width-12);
    NSRect box=_popover.frame;
    CGFloat height=MIN(124,MAX(1,NSMinY(self.frame)-33));
    box.size=NSMakeSize(round(218*height/124),height+25);
    _still.frame=NSMakeRect(0,25,NSWidth(box),height);
    _previewTime.frame=NSMakeRect(0,4,NSWidth(box),17);
    // In a phone-sized window the preview can be wider than the timeline.
    CGFloat x=NSMinX(self.frame)+6+width*_fraction-NSWidth(box)/2;
    box.origin.x=round(NSWidth(box)>NSWidth(self.frame) ? NSMidX(self.frame)-NSWidth(box)/2 :
                       MAX(NSMinX(self.frame),MIN(NSMaxX(self.frame)-NSWidth(box),x)));
    box.origin.y=NSMinY(self.frame)-NSHeight(box)-4;
    _popover.frame=box;
    _popover.hidden=NO;
    _previewTime.stringValue=TimeLabel(time,_precise);
    __weak TimelineView *weak=self;
    [_thumb request:time completion:^(NSImage *im){ weak.still.image=im; }];
    self.needsDisplay=YES;
}
- (void)mouseEntered:(NSEvent *)e { _hover=YES; [self hoverAt:e]; }
- (void)mouseMoved:(NSEvent *)e { [self hoverAt:e]; }
- (void)mouseExited:(NSEvent *)e { if (!_dragging) [self exit]; }
- (void)exit { _hover=NO; _popover.hidden=YES; self.needsDisplay=YES; }
- (void)mouseDown:(NSEvent *)e {
    _dragging=YES;
    Tap(@"scrubStart");
    [self hoverAt:e];
}
- (void)mouseDragged:(NSEvent *)e { [self hoverAt:e]; }
- (void)mouseUp:(NSEvent *)e {
    _dragging=NO;
    [self exit];
    // A drag can end outside the window without a matching tracking exit.
    Stage *stage=(Stage *)self.window.contentView;
    if ([stage isKindOfClass:Stage.class]) [stage trackPointerAt:e.locationInWindow];
    BOOL snap=(e.modifierFlags&NSEventModifierFlagOption)!=0;
    Send(snap?@"scrubFrame":@"scrubEnd",Millis(_fraction*_duration),nil);
}
@end

@implementation ResultList
- (void)keyDown:(NSEvent *)e {
    if (e.keyCode==36 || e.keyCode==76) Tap(@"accept");
    else if (e.keyCode==53) Tap(@"escape");
    else [super keyDown:e];
}
@end
