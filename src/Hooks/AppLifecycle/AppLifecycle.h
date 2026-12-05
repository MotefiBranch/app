#import "../HookHelpers.h"

// Shared by the lifecycle hooks and the overlay's authentication callback.
extern BOOL padlockAuthenticated;
extern AuthViewController* padlockController;
UIWindow* activeKeyWindow(void);
void showPadlockOverlay(void);
void removePadlockOverlay(void);
NSString* testAlertVersion(void);
void scheduleTestAlertIfNeeded(void);
void stripLaunchRevealMask(UIView* view);
BOOL BHTSwitchToAccountMatchingUsername(NSString* username, BOOL* didChangeAccount);
NSURL* BHTHandleAccountDeepLinkURL(NSURL* url, BOOL* didChangeAccount);
void BHTOpenCleanDeepLinkURL(NSURL* cleanURL, double delaySeconds);
