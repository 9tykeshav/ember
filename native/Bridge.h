#import <Cocoa/Cocoa.h>

// A Blood table snapshot owns an index and one UTF-8 buffer. Only views
// requested by AppKit materialize an Objective-C row and a string.
@interface EmberResults : NSObject
@property(nonatomic,readonly) NSUInteger count;
- (EmberResults *)filteredBy:(NSData *)indices;
- (NSArray *)objectAtIndexedSubscript:(NSUInteger)row;
@end

@protocol EmberHost <NSObject>
- (void)filterQueue:(NSData *)indices cursor:(NSInteger)cursor;
- (void)showResults:(EmberResults *)results cursor:(NSInteger)cursor;
- (void)execute:(NSString *)key value:(int64_t)value text:(NSString *)text;
- (int64_t)readClock:(NSString *)key;
@end

void EmberStart(id<EmberHost> host);
void Send(NSString *name, int64_t value, NSString *text);
void CueBatch(NSData *bytes);
static inline void Tap(NSString *name) { Send(name,0,nil); }
static inline int64_t Millis(double t) {
    return isfinite(t) ? llround(fmax(0, fmin(t, 31536000))*1000) : 0;
}
