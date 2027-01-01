#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
NS_ASSUME_NONNULL_BEGIN
NSString *startTask(NSString *key, NSString *source, NSString *folder, NSString *resume, BOOL paused, int selection);
NSString *startPack(NSString *key, NSString *source, NSString *folder, NSString *resume, BOOL paused, NSArray<NSNumber *> *indices, BOOL temporary);
NSDictionary<NSString *, id> *pollTask(NSString *key);
void controlTask(NSString *key, BOOL pause, int down, int up, BOOL sequential);
NSString *checkpoint(NSString *key, NSString *path);
NSString *keepVideo(NSString *key, int index, NSString *folder);
NSString *moveResult(NSString *key);
void forgetTask(NSString *key);
void bindTransfers(NSString *device);
void bandwidth(int down,int up);
NSData * _Nullable previewChunk(NSString *key, int index, int64_t offset, int count);
NSData * _Nullable videoChunk(NSString *key, int index, int64_t offset, int count);
void shutdownEngine(void);
NSDictionary<NSString *, id> *inspectMediaTorrent(NSString *path);
BOOL cacheVideo(NSString *key, int current, int next);
void readAheadMB(int mb);
NS_ASSUME_NONNULL_END

#ifdef __cplusplus
}
#endif
