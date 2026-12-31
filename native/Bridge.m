#import "Bridge.h"
#import "ember.h"

@implementation EmberResults {
    NSData *_index, *_text, *_filter;
}
- (instancetype)initWithIndex:(const int64_t *)index count:(size_t)n text:(const uint8_t *)bytes length:(size_t)length {
    if (!(self=[super init])) return nil;
    _index=[NSData dataWithBytes:index length:n*sizeof(int64_t)];
    _text=[NSData dataWithBytes:bytes length:length];
    return self;
}
// Each query references the same immutable filename snapshot. Row IDs
// always refer to the original queue, even after consecutive filters.
- (EmberResults *)filteredBy:(NSData *)indices {
    EmberResults *rows=[EmberResults new];
    rows->_index=_index;
    rows->_text=_text;
    rows->_filter=indices;
    return rows;
}
- (NSUInteger)count { return _filter ? _filter.length/sizeof(uint64_t) : _index.length/(4*sizeof(int64_t)); }
- (NSArray *)objectAtIndexedSubscript:(NSUInteger)row {
    if (row>=self.count) return nil;
    if (_filter) {
        uint64_t original;
        [_filter getBytes:&original range:NSMakeRange(row*sizeof(original),sizeof(original))];
        if (original>=_index.length/(4*sizeof(int64_t))) return nil;
        row=original;
    }
    int64_t entry[4];
    [_index getBytes:entry range:NSMakeRange(row*sizeof(entry),sizeof(entry))];
    uint64_t kind=entry[0], offset=entry[2], length=entry[3];
    if (kind>2 || offset>_text.length || length>_text.length-offset) return nil;
    NSString *text=length ? [[NSString alloc] initWithBytes:((const uint8_t *)_text.bytes)+offset
                         length:length encoding:NSUTF8StringEncoding] : @"";
    return @[kind==0?@"fileRow":(kind==1?@"markRow":@"lineRow"),@(entry[1]),text?:@""];
}
@end

// One Blood session, one event per turn. AppKit and video clocks live exclusively
// on the main thread. Coalesce drag updates and discard stale decoder callbacks.
static id<EmberHost> host;
static NSMutableArray *inbox;
static NSSet *scopedEvents,*coalescedEvents;
static dispatch_semaphore_t wake;
static unsigned generation;
static BOOL terminating;
static void enqueue(NSString *key,int64_t value,id text) {
    NSCAssert(NSThread.isMainThread,@"UI events must be delivered on main");
    if (terminating) return;
    if ([key isEqual:@"quit"]) terminating=YES;
    BOOL scoped = [scopedEvents containsObject:key];
    NSArray *e=@[key,@(value),text ?: @"",@(scoped ? generation : 0)];
    if ([coalescedEvents containsObject:key] && [inbox.lastObject[0] isEqual:key]) {
        inbox[inbox.count-1]=e;
    } else {
        [inbox addObject:e];
        dispatch_semaphore_signal(wake);
    }
}
void CueBatch(NSData *bytes) { enqueue(@"cues",0,bytes); }
void Send(NSString *name,int64_t v,NSString *text) { enqueue(name,v,text); }

// The following state belongs to the worker. Batching output is important when
// a single query produces thousands of results.
static NSMutableArray *commands;
static NSArray *event;
static NSData *payload;
static int64_t now,duration;
// Main queue only. One semaphore token belongs to one inbox entry.
static void takeEvent(void) {
    NSArray *next=inbox.firstObject;
    [inbox removeObjectAtIndex:0];
    unsigned file=[next[3] unsignedIntValue];
    if (file && file!=generation) return;
    event=next;
    if (![next[0] isEqual:@"cues"]) {
        now=[host readClock:@"time"];
        duration=[host readClock:@"duration"];
    }
}

static void deliver(BOOL readNext) {
    if (!commands.count) return;
    dispatch_sync(dispatch_get_main_queue(),^{
        for (NSArray *c in commands) {
            if ([c[0] isEqual:@"open"] || [c[0] isEqual:@"home"]) generation++;
            if ([c[0] isEqual:@"results"]) [host showResults:c[2] cursor:[c[1] integerValue]];
            else if ([c[0] isEqual:@"queueFilter"]) [host filterQueue:c[2] cursor:[c[1] integerValue]];
            else [host execute:c[0] value:[c[1] longLongValue] text:c[2]];
        }
        // An applied command may have queued the next event. Pick it up on
        // this same main-queue visit, without ever blocking the UI.
        if (readNext && !dispatch_semaphore_wait(wake,DISPATCH_TIME_NOW)) takeEvent();
    });
    [commands removeAllObjects];
}
uint64_t ember_next(void) {
    @autoreleasepool {
        event=nil;
        payload=nil;
        deliver(YES);
        while (!event) {
            dispatch_semaphore_wait(wake,DISPATCH_TIME_FOREVER);
            dispatch_sync(dispatch_get_main_queue(),^{ takeEvent(); });
        }
        id data=event[2];
        if ([data length]) payload=[data isKindOfClass:NSData.class] ? data : [data dataUsingEncoding:NSUTF8StringEncoding];
        return payload.length;
    }
}
uint64_t ember_kind(uint8_t *buf,size_t size) {
    @autoreleasepool {
        NSString *key=event[0];
        NSUInteger n=0;
        [key getBytes:buf maxLength:size usedLength:&n encoding:NSUTF8StringEncoding options:0
                range:NSMakeRange(0,key.length) remainingRange:NULL];
        return n;
    }
}
void ember_read(uint8_t *buf,size_t n) { [payload getBytes:buf length:MIN(n,payload.length)]; }
static NSString *string(const uint8_t *s,size_t n) {
    return n ? [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding] : @"";
}
int64_t ember_get(const uint8_t *key,size_t length) {
    if (length==5 && !memcmp(key,"value",5)) return [event[1] longLongValue];
    if (length==4 && !memcmp(key,"time",4)) return now;
    if (length==8 && !memcmp(key,"duration",8)) return duration;
    return 0;
}
void ember_send(const uint8_t *key,size_t length,int64_t value,const uint8_t *text,size_t n) {
    @autoreleasepool { [commands addObject:@[string(key,length),@(value),string(text,n)]]; }
}
void ember_results(const int64_t *index,size_t n,const uint8_t *text,size_t length,int64_t cursor) {
    if (n%4 || n>SIZE_MAX/sizeof(*index)) return;
    @autoreleasepool {
        EmberResults *rows=[[EmberResults alloc] initWithIndex:index count:n text:text length:length];
        [commands addObject:@[@"results",@(cursor),rows]];
    }
}

void ember_filter_queue(const uint64_t *hits,size_t n,int64_t cursor) {
    if (n>SIZE_MAX/sizeof(*hits)) return;
    @autoreleasepool {
        NSData *ids=[NSData dataWithBytes:hits length:n*sizeof(*hits)];
        [commands addObject:@[@"queueFilter",@(cursor),ids]];
    }
}

void EmberStart(id<EmberHost> controller) {
    host=controller;
    wake=dispatch_semaphore_create(0);
    inbox=[NSMutableArray array];
    scopedEvents=[NSSet setWithArray:@[@"tick",@"quietTick",@"folderResults",@"query",@"firstMatch",@"ready",@"end",@"cues",@"embedded",@"mark",@"sidecarName",@"external",@"restoreDelay",@"restoreTrack",@"restoreRate",@"restoreSecond",@"restoreSecondDelay",
        @"speechMap",@"syncSpeech",@"undoSync",@"speechOff",@"libraryMarks",@"moveQueue"]];
    coalescedEvents=[NSSet setWithArray:@[@"tick",@"quietTick",@"scrub",@"query",@"volume"]];
    commands=[NSMutableArray array];
    [NSThread detachNewThreadWithBlock:^{
        @autoreleasepool {
            NSThread.currentThread.qualityOfService=NSQualityOfServiceUserInitiated;
            NSThread.currentThread.name=@"Ember · Blood session";
            ember_run();
            int32_t err=blood_last_trap_code();
            if (err) fprintf(stderr,"Blood session error %d: %s\n",err,blood_last_trap_msg());
            deliver(NO);
            dispatch_async(dispatch_get_main_queue(),^{
                if (err) { terminating=YES; [host execute:@"fatal" value:err text:@"Player session stopped unexpectedly."]; }
                else [NSApp replyToApplicationShouldTerminate:YES];
            });
        }
    }];
}
