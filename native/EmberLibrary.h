#import <AppKit/AppKit.h>
#import "EmberThumb.h"

// A hit keeps its immutable chunk alive. Only visible cells unpack text.
@interface EmberDialogueHit : NSObject
@property(nonatomic,readonly) NSURL *video, *sidecar;
@property(nonatomic,readonly) NSString *text;
@property(nonatomic,readonly) NSInteger track;
@property(nonatomic,readonly) int64_t ms;
@end

enum { EmberDialogueLimit=500 };
@interface EmberDialogueIndex : NSObject
// All public calls and callbacks run on the main thread. The index lives
// only for this sheet and no file content or search term is persisted.
- (void)scan:(NSURL *)folder videoTypes:(NSString *)types
    progress:(void (^)(NSUInteger visited, NSUInteger total, NSUInteger lines, BOOL limited, BOOL done))progress;
- (void)find:(NSString *)query completion:(void (^)(NSArray<EmberDialogueHit *> *hits))completion;
- (void)cancel;
@end

@interface EmberLibrary : NSObject
@property(nonatomic,copy) void (^open)(NSURL *video, int64_t ms, NSInteger track, NSURL *sidecar);
@property(nonatomic,copy) void (^saveMarks)(NSArray<NSDictionary *> *marks);
@property(nonatomic,copy) void (^finish)(void);
- (void)searchFolder:(NSURL *)folder videoTypes:(NSString *)types in:(NSWindow *)window;
- (void)editMarks:(NSArray<NSDictionary *> *)marks video:(NSURL *)video time:(int64_t)ms
            thumb:(EmberThumb *)thumb in:(NSWindow *)window;
- (void)close;
@end

NSString *EmberMarkdown(NSString *video, NSArray<NSDictionary *> *marks);
