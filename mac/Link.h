#import <Foundation/Foundation.h>
typedef void (*ModeCallback)(int mode, bool compatible, const char *details);
void linkTick(bool needed, ModeCallback callback);
void closeLink(void);
