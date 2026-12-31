// See verify-speech.sh. The first track carries anti-phase stereo
// bursts, the second is silent. MOV subtitles lead sound by one second.
#define SPEECH_CHECK(x) do { if (!(x)) { NSLog(@"FAIL speech: %s at %d",#x,__LINE__); exit(1); } } while (0)
- (void)testSpeech {
    NSURL *url=[NSURL fileURLWithPath:@(getenv("EMBER_SPEECH"))];
    __block NSInteger step=0;
    __block CFTimeInterval since=CACurrentMediaTime();
    [NSTimer scheduledTimerWithTimeInterval:.015 repeats:YES block:^(NSTimer *timer) {
        App *app=self;
        ReelMedia *m=app->_movie;
        double now=CACurrentMediaTime();
        if (now-since>7 || m.error || app->_fatal) {
            NSLog(@"FAIL speech step %ld at %.3f, track %ld, delay %ld, toast %@",step,m.time,
                app->_selectedTrack,app->_delay,app->_toast.stringValue);
            exit(1);
        }
        switch (step) {
            case 0: [app files:@[url]]; break;
            case 1:
                if (!m.ready || m.time<.45 || !app->_subNames.count) return;
                SPEECH_CHECK(!app->_speech && !app->_line.waveform && !m.audioIndex);
                Tap(@"pause");
                Send(@"track",0,nil);
                Send(@"delay",100,nil);
                Tap(@"waveform"); Tap(@"skipSilence"); Tap(@"autoSync");
                break;
            case 2: {
                if (!app->_line.waveform || !app->_undoSync) return;
                SPEECH_CHECK(labs(app->_delay-1000)<=40);
                NSData *data=app->_line.waveform;
                const uint8_t *levels=data.bytes;
                SPEECH_CHECK(data.length>=1100 && data.length<=1102 && levels[105]>30 && levels[160]==1);
                NSLog(@"PASS audio waveform, skip map and subtitle alignment to %ld ms",app->_delay);
                Tap(@"undoSync");
                Send(@"seek",2600,nil);
                break;
            }
            case 3:
                if (app->_delay!=100 || app->_undoSync || fabs(m.time-2.6)>.1) return;
                Tap(@"play");
                break;
            case 4:
                if (m.time<5) return;
                SPEECH_CHECK(now-since<1.8 && m.time<5.66);
                NSLog(@"PASS quiet wake, automatic jump to %.3f and undo auto-sync",m.time);
                Tap(@"pause"); Send(@"soundShift",500,nil); Tap(@"waveform"); Tap(@"autoSync"); break;
            case 5:
                if (!app->_line.waveform || !app->_undoSync) return;
                SPEECH_CHECK(labs(app->_delay-1500)<=40);
                SPEECH_CHECK(((const uint8_t *)app->_line.waveform.bytes)[110]==1);
                NSLog(@"PASS waveform and automatic alignment follow the selected audio delay");
                Tap(@"undoSync"); Send(@"soundShift",0,nil); Send(@"audio",1,nil); break;
            case 6:
                if (m.audioIndex!=1) return;
                SPEECH_CHECK(!app->_speech && !app->_line.waveform && !app->_skipSilence);
                Tap(@"waveform"); Tap(@"autoSync");
                break;
            case 7:
                if (!app->_line.waveform || app->_syncPending ||
                    ![app->_toast.stringValue containsString:@"No clear match"]) return;
                SPEECH_CHECK(app->_delay==100 && !app->_undoSync);
                Tap(@"waveform"); Tap(@"waveform"); Tap(@"home");
                break;
            case 8:
                if (m || now-since<.15) return;
                SPEECH_CHECK(!app->_speech && !app->_line.waveform && !app->_syncPending);
                NSLog(@"PASS audio change resets, ambiguous sync refused and queued scan cancelled");
                [timer invalidate];
                [app->_prefs removePersistentDomainForName:[NSString stringWithFormat:@"dev.ember.test.%d",getpid()]];
                [NSApp terminate:nil];
                return;
        }
        step++; since=now;
    }];
}
#undef SPEECH_CHECK
