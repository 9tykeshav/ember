// Inside App. All options belong to the current file and audio timing.
// The normal playback path never starts a scanner.
- (void)resetSync {
    _undoSync=NO;
    if (_syncPending && !_waveform && !_skipSilence) { [_speech cancel]; _speech=nil; }
    _syncPending=NO;
}

- (void)resetSpeech {
    if (_skipSilence) Tap(@"speechOff");
    [_speech cancel];
    _speech=nil;
    _waveform=_skipSilence=_syncPending=_undoSync=NO;
    if (_line.waveform) { _line.waveform=nil; _line.needsDisplay=YES; }
}

- (BOOL)speechAvailable:(NSMenuItem *)sender {
    NSString *key=sender.representedObject;
    BOOL audio=_movie.ready && _movie.audioIndex>=0 && !_movie.error;
    if (IS("skipSilence")) sender.state=_skipSilence;
    if (IS("waveform")) sender.state=_waveform;
    if (IS("undoSync")) return audio && _undoSync && !_syncPending;
    if (IS("autoSync")) {
        sender.title=_syncPending?@"Cancel Auto-Sync":@"Auto-Sync Subtitles";
        return audio && _selectedTrack>=0 && _selectedTrack<(NSInteger)_subNames.count;
    }
    return audio;
}

- (void)applySpeech:(BOOL)sendGaps {
    if (_waveform && !_line.waveform) {
        _line.waveform=_speech.overview;
        _line.needsDisplay=YES;
        if (!_hidden) [self showControls];
    }
    if (_skipSilence && sendGaps) Send(@"speechMap",0,_speech.levels);
    if (_syncPending) {
        _syncPending=NO;
        Send(@"syncSpeech",_selectedTrack,_speech.levels);
    }
}

- (void)speech:(NSString *)key value:(int64_t)value {
    if (IS("syncUndo")) { _undoSync=value!=0; return; }
    if (!_movie.ready || _movie.audioIndex<0 || _movie.error) return;
    if (!isfinite(_movie.duration) || _movie.duration<=0 || _movie.duration>8*3600) {
        [self toast:@"Audio analysis needs a video up to eight hours long"];
        return;
    }
    if (IS("skipSilence")) {
        _skipSilence=!_skipSilence;
        if (!_skipSilence) {
            Tap(@"speechOff");
            [self toast:@"Skip silence off"];
        }
    } else if (IS("waveform")) {
        _waveform=!_waveform;
        if (!_waveform) {
            _line.waveform=nil;
            _line.needsDisplay=YES;
            [self toast:@"Waveform off"];
        }
    } else {
        _syncPending=!_syncPending;
        if (!_syncPending) [self toast:@"Auto-sync cancelled"];
    }
    if (!_waveform && !_skipSilence && !_syncPending) {
        [_speech cancel];
        _speech=nil;
        return;
    }
    if (_speech.levels) { [self applySpeech:IS("skipSilence")]; return; }
    if (_speech) return;
    [self toast:@"Analyzing audio…"];
    _speech=[EmberSpeech new];
    [_speech scan:_file track:_movie.audioIndex duration:_movie.duration delay:_movie.audioDelay finished:^(EmberSpeech *result){
        if (self->_speech!=result) return;
        if (!result.levels) {
            [self resetSpeech];
            [self toast:@"Couldn’t analyze this audio track"];
            return;
        }
        if (self->_waveform && !self->_skipSilence && !self->_syncPending) [self toast:@"Waveform ready"];
        [self applySpeech:YES];
    }];
}

#ifdef EMBER_TESTS
#include "../tests/SpeechTest.inc"
#endif
