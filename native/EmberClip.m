#import "EmberClip.h"
#import <AVFoundation/AVFoundation.h>
#include <sys/stat.h>

static BOOL sameFile(struct stat a, struct stat b) {
    return a.st_dev==b.st_dev && a.st_ino==b.st_ino;
}

@implementation EmberClip {
    dispatch_queue_t _worker;
    AVAssetExportSession *_session;
    BOOL _cancelled;
    NSURL *_scratch;
    struct stat _previous;
    BOOL _replacing;
}

// All file access, AVFoundation preparation and cancellation are serialized
// off main. The scratch directory is on the destination volume so we can
// publish the finished file in one rename, even on external disks.
- (NSString *)prepare:(NSURL *)source to:(NSURL *)destination start:(int64_t)start end:(int64_t)end {
    if (!source.isFileURL || ![@[@"mp4",@"mov",@"m4v"] containsObject:source.pathExtension.lowercaseString])
        return @"Choose a local MP4, MOV or M4V to save a clip.";
    if (!destination.isFileURL || ![destination.pathExtension.lowercaseString isEqual:@"mov"])
        return @"Choose a .mov file for the clip.";
    struct stat movie;
    if (stat(source.fileSystemRepresentation,&movie) || !S_ISREG(movie.st_mode))
        return @"The original video is no longer available.";
    _replacing=lstat(destination.fileSystemRepresentation,&_previous)==0;
    if (!_replacing && errno!=ENOENT) return @"Choose a writable folder for the clip.";
    if (_replacing && (!S_ISREG(_previous.st_mode) || sameFile(movie,_previous)))
        return @"Choose a different filename to keep the original video safe.";
    AVURLAsset *asset=[AVURLAsset URLAssetWithURL:source options:@{
        AVURLAssetReferenceRestrictionsKey:@(AVAssetReferenceRestrictionForbidAll),
        AVURLAssetPreferPreciseDurationAndTimingKey:@YES}];
    BOOL video=NO;
    for (AVAssetTrack *track in asset.tracks) {
        if ([track.mediaType isEqual:AVMediaTypeVideo]) { video=YES; break; }
    }
    if (!video || !CMTIME_IS_NUMERIC(asset.duration))
        return @"macOS couldn’t read this video for export.";
    CMTime a=CMTimeMake(start,1000), b=CMTimeMinimum(CMTimeMake(end,1000),asset.duration);
    if (start<0 || CMTimeCompare(b,a)<=0) return @"Choose a time range inside the video.";
    _session=[AVAssetExportSession exportSessionWithAsset:asset presetName:AVAssetExportPresetPassthrough];
    if (![_session.supportedFileTypes containsObject:AVFileTypeQuickTimeMovie])
        return @"macOS can’t save this video as a clip without re-encoding.";
    _scratch=[NSFileManager.defaultManager URLForDirectory:NSItemReplacementDirectory
        inDomain:NSUserDomainMask appropriateForURL:destination create:YES error:nil];
    if (!_scratch) return @"Couldn’t create the clip. Choose a writable folder with enough free space.";
    _session.outputURL=[_scratch URLByAppendingPathComponent:@"Clip.mov"];
    _session.outputFileType=AVFileTypeQuickTimeMovie;
    _session.metadataItemFilter=AVMetadataItemFilter.metadataItemFilterForSharing;
    _session.timeRange=CMTimeRangeFromTimeToTime(a,b);
    return nil;
}

- (NSString *)publish:(NSURL *)destination {
    if (_session.status!=AVAssetExportSessionStatusCompleted)
        return _session.error.localizedDescription ?: @"macOS couldn’t export this clip.";
    const char *path=destination.fileSystemRepresentation;
    struct stat now;
    if (_replacing && (lstat(path,&now) || !sameFile(now,_previous) ||
        now.st_mtimespec.tv_sec!=_previous.st_mtimespec.tv_sec || now.st_mtimespec.tv_nsec!=_previous.st_mtimespec.tv_nsec))
        return @"The destination changed while saving. Choose a new filename.";
    if (renamex_np(_session.outputURL.fileSystemRepresentation,path,_replacing ? 0 : RENAME_EXCL))
        return @"Couldn’t save the clip. Try a different name or folder.";
    return nil;
}

- (void)finish:(NSString *)error completion:(void (^)(BOOL,NSString *))done {
    _session=nil;
    if (_scratch) [NSFileManager.defaultManager removeItemAtURL:_scratch error:nil];
    BOOL cancelled=_cancelled;
    dispatch_async(dispatch_get_main_queue(),^{ done(cancelled,cancelled ? nil : error); });
}

- (void)exportSource:(NSURL *)source to:(NSURL *)destination startMS:(int64_t)start endMS:(int64_t)end
          completion:(void (^)(BOOL,NSString *))done {
    if (_worker) {
        dispatch_async(dispatch_get_main_queue(),^{ done(NO,@"This export has already started."); });
        return;
    }
    _worker=dispatch_queue_create("Ember.clip",DISPATCH_QUEUE_SERIAL);
    dispatch_async(_worker,^{
        NSString *error=[self prepare:source to:destination start:start end:end];
        if (error) { [self finish:error completion:done]; return; }
        [self->_session exportAsynchronouslyWithCompletionHandler:^{
            dispatch_async(self->_worker,^{
                if (self->_session.status==AVAssetExportSessionStatusCancelled) self->_cancelled=YES;
                [self finish:self->_cancelled ? nil : [self publish:destination] completion:done];
            });
        }];
    });
}

- (void)cancel {
    if (!_worker) return;
    dispatch_async(_worker,^{
        self->_cancelled=YES;
        [self->_session cancelExport];
    });
}
@end
