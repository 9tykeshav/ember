#import "EmberLibrary.h"
#import "CaptionReader.h"
#import "TrackChoice.h"

// A page stores time, track, display end and folded end per cue. Packed
// pages are immutable once published, so typing never waits on file reads.
@interface EmberDialoguePage : NSObject
@property(nonatomic) NSURL *video, *sidecar;
@property(nonatomic) NSData *rows, *display, *body;
@end
@implementation EmberDialoguePage
@end

@interface EmberDialogueHit ()
@property(nonatomic) EmberDialoguePage *page;
@property(nonatomic) NSUInteger row;
@end
@implementation EmberDialogueHit
- (NSURL *)video { return _page.video; }
- (NSURL *)sidecar { return _page.sidecar; }
- (const uint64_t *)fields { return (const uint64_t *)_page.rows.bytes + _row*4; }
- (int64_t)ms { return self.fields[0]; }
- (NSInteger)track { return _page.sidecar ? -1 : (NSInteger)self.fields[1]; }
- (NSString *)text {
    const uint64_t *fields=self.fields;
    NSUInteger at=_row ? fields[-2] : 0;
    return [[NSString alloc] initWithBytes:(const uint8_t *)_page.display.bytes+at
                                   length:fields[2]-at encoding:NSUTF8StringEncoding];
}
@end

enum { IndexBudget=32*1024*1024, PageLimit=4*1024*1024 };
@implementation EmberDialogueIndex {
    atomic_bool _closed;
    atomic_uint _revision;
    dispatch_queue_t _search;
    NSMutableArray<EmberDialoguePage *> *_pages;
    // Only the serial search queue accesses this cache. Published pages
    // are append-only, so a completed result also identifies its coverage.
    NSData *_lastQuery;
    NSArray<EmberDialogueHit *> *_lastHits;
    NSUInteger _searchedPages;
    // Only touched by the serial indexing task.
    NSMutableArray<EmberDialoguePage *> *_pending;
    NSUInteger _bytes, _lines;
    BOOL _limited;
}

- (instancetype)init {
    if (!(self=[super init])) return nil;
    _pages=[NSMutableArray array];
    _pending=[NSMutableArray array];
    _search=dispatch_queue_create("ember.dialogue.search",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0));
    return self;
}
- (void)cancel {
    _closed=true;
    ++_revision;
    [_pages removeAllObjects];
    dispatch_async(_search,^{ self->_lastQuery=nil; self->_lastHits=nil; });
}

- (void)find:(NSString *)query completion:(void (^)(NSArray<EmberDialogueHit *> *))completion {
    unsigned token=++_revision;
    if (_closed) return;
    NSData *term=[[query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                  dataUsingEncoding:NSUTF8StringEncoding];
    if (!term.length || term.length>4096) { completion(@[]); return; }
    NSArray *pages=_pages.copy;
    dispatch_async(_search,^{
        if (token!=self->_revision) return;
        uint8_t needle[4096*4]; // UTF-8 scalars can expand when folded.
        NSUInteger length=ember_library_query(term.bytes,term.length,needle,sizeof(needle));
        uint64_t hits[EmberDialogueLimit];
        NSMutableArray *results=[NSMutableArray array];
        NSUInteger first=0;
        NSData *previous=self->_lastQuery;
        if (previous.length && previous.length<=length && !memcmp(previous.bytes,needle,previous.length) &&
            (previous.length==length || self->_lastHits.count<EmberDialogueLimit)) {
            // A truncated result cannot narrow safely. A later page may
            // contain the first match for the longer query.
            first=self->_searchedPages;
            if (previous.length==length) [results addObjectsFromArray:self->_lastHits];
            else for (EmberDialogueHit *hit in self->_lastHits) {
                EmberDialoguePage *page=hit.page;
                if (ember_library_matches(page.rows.bytes,page.rows.length/8,page.body.bytes,page.body.length,
                                          hit.row,needle,length)) [results addObject:hit];
            }
        }
        for (NSUInteger index=first;index<pages.count && results.count<EmberDialogueLimit;index++) {
            EmberDialoguePage *page=pages[index];
            if (token!=self->_revision) return;
            NSUInteger n=ember_library_search(page.rows.bytes,page.rows.length/8,page.body.bytes,page.body.length,
                needle,length,hits,EmberDialogueLimit-results.count);
            for (NSUInteger i=0;i<n;i++) {
                EmberDialogueHit *hit=[EmberDialogueHit new];
                hit.page=page; hit.row=hits[i];
                [results addObject:hit];
            }
        }
        if (token!=self->_revision) return;
        // On an unsuccessful refinement retain the last complete matches.
        // A correction or backspace can reuse them and check any new pages.
        if (!first || results.count || !self->_lastHits.count) {
            self->_lastQuery=[NSData dataWithBytes:needle length:length];
            self->_lastHits=results.copy;
            self->_searchedPages=pages.count;
        }
        dispatch_async(dispatch_get_main_queue(),^{
            if (token==self->_revision && !self->_closed) completion(results);
        });
    });
}
- (BOOL)full { return _bytes>=IndexBudget || _lines>=250000 || _closed; }

- (void)append:(NSData *)data tracks:(NSUInteger)n video:(NSURL *)video sidecar:(NSURL *)sidecar {
    if (!data.length || self.full) return;
    if (data.length>PageLimit) { _limited=YES; return; }
    // A packet has a 24-byte header. An external cue needs at least two
    // timestamps, an arrow and text. Final bounds are enforced again in Blood.
    NSUInteger count=MIN(250000-_lines,1+data.length/(sidecar?12:24));
    NSUInteger budget=MIN(PageLimit,2*data.length+count);
    NSMutableData *rows=[NSMutableData dataWithLength:count*32];
    NSMutableData *display=[NSMutableData dataWithLength:budget];
    NSMutableData *body=[NSMutableData dataWithLength:budget];
    int64_t used=ember_library_pack(data.bytes,data.length,n,rows.mutableBytes,rows.length/8,
                                    display.mutableBytes,display.length,body.mutableBytes,body.length);
    if (used<0) { _limited=YES; used=-1-used; }
    if (!used || _closed) return;
    const uint64_t *end=(const uint64_t *)rows.bytes+4*used;
    NSUInteger total=32*used+end[-2]+end[-1];
    if (total>IndexBudget-_bytes) { _limited=YES; _bytes=IndexBudget; return; }
    EmberDialoguePage *page=[EmberDialoguePage new];
    page.video=video; page.sidecar=sidecar;
    page.rows=[NSData dataWithBytes:rows.bytes length:32*used];
    page.display=[NSData dataWithBytes:display.bytes length:end[-2]];
    page.body=[NSData dataWithBytes:body.bytes length:end[-1]];
    _lines+=used;
    _bytes+=total;
    [_pending addObject:page];
}

static int interrupted(void *token) { return atomic_load((atomic_bool *)token); }
- (void)embedded:(NSURL *)video {
    AVFormatContext *f=avformat_alloc_context();
    if (!f) return;
    f->interrupt_callback=(AVIOInterruptCB){interrupted,&_closed};
    f->max_streams=256;
    AVDictionary *opts=NULL;
    av_dict_set(&opts,"protocol_whitelist","file",0);
    av_dict_set(&opts,"format_whitelist","matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,avi,mpegts,flv,asf,mpeg,ogg",0);
    int result=avformat_open_input(&f,video.fileSystemRepresentation,NULL,&opts);
    av_dict_free(&opts);
    if (result>=0 && !_closed) {
        NSMutableArray *indices=[NSMutableArray array];
        for (unsigned i=0;i<f->nb_streams;i++) {
            AVCodecParameters *p=f->streams[i]->codecpar;
            if (p->codec_type==AVMEDIA_TYPE_SUBTITLE && textTrack(p->codec_id)) [indices addObject:@(i)];
        }
        // Never decode audio or pictures for search. Coalesce short batches
        // to avoid one allocation per cue and bound in-flight packet memory.
        if (indices.count) {
            double origin=f->start_time==AV_NOPTS_VALUE?0:(double)f->start_time/AV_TIME_BASE;
            NSMutableData *raw=[NSMutableData data];
            EmberReadCaptions(f,indices,origin,&_closed,^(NSData *batch) {
                @autoreleasepool {
                    [raw appendData:batch];
                    if (raw.length>=262144) {
                        [self append:raw tracks:indices.count video:video sidecar:nil];
                        raw.length=0;
                    }
                }
            });
            [self append:raw tracks:indices.count video:video sidecar:nil];
        }
    }
    avformat_close_input(&f);
}

- (void)scan:(NSURL *)folder videoTypes:(NSString *)types
    progress:(void (^)(NSUInteger,NSUInteger,NSUInteger,BOOL,BOOL))progress {
    if (!folder.isFileURL || _closed) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSSet *videoTypes=[NSSet setWithArray:[types componentsSeparatedByString:@" "]];
        NSSet *subtitleTypes=[NSSet setWithArray:@[@"srt",@"vtt",@"ass",@"ssa"]];
        NSMutableArray<NSURL *> *videos=[NSMutableArray array];
        NSMutableDictionary<NSString *,NSMutableArray *> *subtitles=[NSMutableDictionary dictionary];
        NSDirectoryEnumerator *files=[NSFileManager.defaultManager enumeratorAtURL:folder
            includingPropertiesForKeys:@[NSURLIsRegularFileKey,NSURLIsSymbolicLinkKey,NSURLFileSizeKey]
            options:NSDirectoryEnumerationSkipsHiddenFiles|NSDirectoryEnumerationSkipsSubdirectoryDescendants
            errorHandler:^BOOL(NSURL *url,NSError *error){ self->_limited=YES; return YES; }];
        NSUInteger visited=0;
        for (NSURL *url in files) @autoreleasepool {
            if (self->_closed) return;
            if (++visited>32768 || videos.count>=4096) { self->_limited=YES; break; }
            NSString *ext=url.pathExtension.lowercaseString;
            if (![videoTypes containsObject:ext] && ![subtitleTypes containsObject:ext]) continue;
            NSNumber *regular=nil,*link=nil;
            if (![url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil] || !regular.boolValue ||
                ![url getResourceValue:&link forKey:NSURLIsSymbolicLinkKey error:nil] || link.boolValue) continue;
            if ([videoTypes containsObject:ext]) {
                [videos addObject:[folder URLByAppendingPathComponent:url.lastPathComponent isDirectory:NO]];
                continue;
            }
            // Bucket by possible video stems once. Use the same language and
            // role checks as automatic subtitle discovery in the player.
            NSString *name=url.lastPathComponent;
            NSString *stem=name.stringByDeletingPathExtension;
            for (int i=0;i<5 && stem.length;i++) {
                if (SidecarInfo(name,stem)) {
                    NSString *key=stem.lowercaseString;
                    if (!subtitles[key]) subtitles[key]=[NSMutableArray array];
                    if (subtitles[key].count<12) [subtitles[key] addObject:url];
                    else self->_limited=YES;
                }
                if (!stem.pathExtension.length) break;
                stem=stem.stringByDeletingPathExtension;
            }
        }
        [videos sortUsingComparator:^NSComparisonResult(NSURL *a,NSURL *b){
            return [a.lastPathComponent localizedStandardCompare:b.lastPathComponent];
        }];
        double last=0;
        for (NSUInteger i=0;i<=videos.count;i++) @autoreleasepool {
            if (self->_closed) return;
            BOOL done=(i==videos.count || self.full);
            if (self.full) self->_limited=YES;
            double now=NSProcessInfo.processInfo.systemUptime;
            if (done || now-last>.15) {
                // Back pressure prevents accumulating snapshots when a sheet
                // is animating. The main thread never waits for this queue.
                dispatch_sync(dispatch_get_main_queue(),^{
                    if (self->_closed) return;
                    [self->_pages addObjectsFromArray:self->_pending];
                    [self->_pending removeAllObjects];
                    progress(i,videos.count,self->_lines,self->_limited,done);
                });
                last=now;
            }
            if (done) return;
            NSURL *video=videos[i];
            for (NSURL *url in subtitles[video.lastPathComponent.stringByDeletingPathExtension.lowercaseString]) {
                if (self.full) break;
                NSNumber *size=nil;
                if (![url getResourceValue:&size forKey:NSURLFileSizeKey error:nil] || size.unsignedLongLongValue>PageLimit) {
                    self->_limited=YES; continue;
                }
                [self append:[ReadSidecar(url) dataUsingEncoding:NSUTF8StringEncoding] tracks:0 video:video sidecar:url];
            }
            if (!self.full) [self embedded:video];
        }
    });
}
@end
