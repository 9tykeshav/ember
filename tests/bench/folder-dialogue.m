// Time the actual background search and main-queue callback. The synthetic
// pages use the app's SRT parser and folding. Indexing and UI are excluded.
#import "EmberDialogueIndex.m"
#import <assert.h>

static EmberDialogueIndex *indexer;
static NSArray<NSString *> *queries;
static NSArray<NSNumber *> *counts;
static NSMutableArray<NSNumber *> *times, *refinements;
static NSMutableArray<EmberDialoguePage *> *pages;
static double total, refined;
static NSUInteger roundNumber, step;

static NSUInteger target(NSUInteger episode) { return (episode*379+193)%2000; }

static void searchNext(void) {
    uint64_t start=clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    [indexer find:queries[step] completion:^(NSArray<EmberDialogueHit *> *hits) {
        double elapsed=(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)-start)/1e6;
        total+=elapsed;
        // Eight more letters after the first selective prefix "li".
        if (step>=2 && step<10) refined+=elapsed;
        assert(hits.count==counts[step].unsignedIntegerValue);
        if (hits.count==100) {
            for (NSUInteger i=0;i<100;i++) {
                assert(hits[i].row==target(i));
                assert(hits[i].page==pages[i]);
            }
        }
        if (++step==queries.count) {
            if (roundNumber++) {
                [times addObject:@(total)];
                [refinements addObject:@(refined)];
            }
            total=refined=0;
            if (roundNumber==18) {
                [times sortUsingSelector:@selector(compare:)];
                printf("200000 cues, %lu queries, %.3f ms median, %.3f ms worst\n",
                    queries.count,times[8].doubleValue,times.lastObject.doubleValue);
                [refinements sortUsingSelector:@selector(compare:)];
                printf("8 refinements, %.3f ms median, %.3f ms worst\n",
                    refinements[8].doubleValue,refinements.lastObject.doubleValue);
                // Close before delivery. A cancelled callback must never run.
                [indexer find:@"station" completion:^(NSArray *unused){ abort(); }];
                [indexer cancel];
                dispatch_async([indexer valueForKey:@"search"],^{
                    dispatch_async(dispatch_get_main_queue(),^{ exit(0); });
                });
                return;
            }
            step=0;
        }
        searchNext();
    }];
}

int main(void) {
    @autoreleasepool {
        indexer=[EmberDialogueIndex new];
        NSArray *lines=@[@"We will need to leave early for the station.",
                         @"Have you seen the luggage I left here?",
                         @"Let me tell you what happened last night.",
                         @"The weather should be clear by tomorrow.",
                         @"You could call and ask for directions.",
                         @"When are we supposed to meet the others?",
                         @"Take the second turning on the right."];
        for (int i=0;i<100;i++) @autoreleasepool {
            NSMutableString *script=[NSMutableString string];
            for (NSUInteger j=0;j<2000;j++) {
                NSString *line=j==target(i) ? @"The lighthouse near München was closed." : lines[(j+i)%lines.count];
                [script appendFormat:@"%lu\n00:%02lu:%02lu,000 --> 00:%02lu:%02lu,900\n%@\n\n",
                    j+1,j/60,j%60,j/60,j%60,line];
            }
            NSData *raw=[script dataUsingEncoding:NSUTF8StringEncoding];
            NSURL *url=[NSURL fileURLWithPath:[NSString stringWithFormat:@"/Episode %d.mp4",i]];
            [indexer append:raw tracks:0 video:url sidecar:url];
        }
        pages=[indexer valueForKey:@"pages"];
        NSMutableArray *pending=[indexer valueForKey:@"pending"];
        assert(pending.count==100);
        [pages addObject:pending[0]];
        queries=@[@"l",@"li",@"lig",@"ligh",@"light",@"lighth",@"lightho",@"lighthou",@"lighthous",@"lighthouse",
                  @"lighthouses",@"lighthouse",@"mü",@"MÜN",@"münch",@"münchen",@"we",@"weather",@"weather forecast"];
        counts=@[@500,@100,@100,@100,@100,@100,@100,@100,@100,@100,@0,@100,@100,@100,@100,@100,@500,@500,@0];
        times=[NSMutableArray array];
        refinements=[NSMutableArray array];
        // Publish pages during a search. Identical queries and refinements
        // must both include the new pages, without duplicating old results.
        [indexer find:@"MÜN" completion:^(NSArray *one){
            assert(one.count==1);
            [pages addObject:pending[1]];
            [indexer find:@"mün" completion:^(NSArray *two){
                assert(two.count==2);
                [pages addObjectsFromArray:[pending subarrayWithRange:NSMakeRange(2,98)]];
                [pending removeAllObjects];
                [indexer find:@"münchen" completion:^(NSArray *all){
                    assert(all.count==100);
                    searchNext();
                }];
            }];
        }];
    }
    dispatch_main();
}
