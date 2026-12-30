// The next item appears only once per queue transition. Keep it above the
// video, away from the transport and the usual bottom subtitle line.
- (void)upNext:(NSInteger)index path:(NSString *)path {
    if (index<0) { _upNext.hidden=YES; return; }
    if (!_upNext) {
        _upNext=[[EmberGlass alloc] initWithRadius:18];
        _nextTitle=Label(@"",14,NSFontWeightSemibold,.99);
        _nextTitle.lineBreakMode=NSLineBreakByTruncatingMiddle;
        [_upNext.interior addSubview:_nextTitle];
        NSTextField *heading=Label(@"Up next",11,NSFontWeightMedium,.76);
        heading.frame=NSMakeRect(14,30,125,16);
        [_upNext.interior addSubview:heading];
        EmberButton *start=[EmberButton action:@"choose" icon:@"play.fill" help:@"Play next video now"];
        start.target=self; start.action=@selector(playNextNow:);
        start.primary=YES; start.rounding=18;
        [_upNext.interior addSubview:start];
        EmberButton *cancel=[EmberButton action:@"stopOnce" icon:@"xmark" help:@"Stop after this video"];
        cancel.rounding=18;
        [_upNext.interior addSubview:cancel];
        [_controls addSubview:_upNext];
    }
    _nextTitle.stringValue=_private?@"Next video":path.lastPathComponent.stringByDeletingPathExtension;
    ((NSButton *)_upNext.interior.subviews[2]).tag=index;
    _upNext.hidden=NO;
    [self layout];
}
- (void)playNextNow:(NSButton *)button { Send(@"choose",button.tag,nil); }

// Preview a horizontal gesture against a fixed start time. Opening the
// keyframe reader is cheaper than flushing both renderers on every delta.
- (void)swipe:(double)delta end:(BOOL)end cancel:(BOOL)cancel {
    if (!_movie.ready || _movie.error || _movie.duration<=0 || _route) return;
    if (!_swiping) {
        if (end || _line.dragging) return;
        _swiping=YES;
        _swipeOrigin=_movie.time;
        _line.dragging=YES;
        Tap(@"scrubStart");
    }
    double position=MIN(_movie.duration,MAX(0,_swipeOrigin+delta));
    if (end) {
        _swiping=NO;
        _line.dragging=NO;
        [_line exit];
        Send(@"scrubEnd",Millis(cancel?_swipeOrigin:position),nil);
    } else [_line previewTimeAt:position];
}
