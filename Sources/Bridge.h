#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
NS_ASSUME_NONNULL_BEGIN
NSString *startTask(NSString *key, NSString *source, NSString *folder, NSString *resume, BOOL paused, int selection);
NSDictionary<NSString *, id> *pollTask(NSString *key);
void controlTask(NSString *key, BOOL pause, int down, int up, BOOL sequential);
NSString *checkpoint(NSString *key, NSString *path);
void forgetTask(NSString *key);
void bandwidth(int down,int up);
void shutdownEngine(void);
NS_ASSUME_NONNULL_END

#ifdef __cplusplus
}
#endif
