#import "AppLifecycle.h"

static NSString* const testAlertVersionKey = @"nfb_test_alert_last_seen_version";
static BOOL testAlertScheduled = NO;
BOOL padlockAuthenticated = NO;
AuthViewController* padlockController = nil;

// The launch animation reveals the app through a growing X-shaped mask
// (revealMaskLayer / holePathInView); this keeps only the logo zoom

void stripLaunchRevealMask(UIView* view) {
    view.layer.mask = nil;
    for (UIView* sub in view.subviews) {
        sub.layer.mask = nil;
    }
}

UIWindow* activeKeyWindow(void) {
    if (@available(iOS 13.0, *)) {
        for (UIScene* scene in UIApplication.sharedApplication.connectedScenes) {
            if (scene.activationState == UISceneActivationStateForegroundActive &&
                [scene isKindOfClass:[UIWindowScene class]]) {
                UIWindowScene* ws = (UIWindowScene*)scene;
                for (UIWindow* w in ws.windows) {
                    if (w.isKeyWindow)
                        return w;
                }
                for (UIWindow* w in ws.windows) {
                    if (!w.hidden)
                        return w;
                }
            }
        }
    }
    for (UIWindow* w in UIApplication.sharedApplication.windows) {
        if (w.isKeyWindow)
            return w;
    }
    for (UIWindow* w in UIApplication.sharedApplication.windows) {
        if (!w.hidden)
            return w;
    }
    return nil;
}

void showPadlockOverlay(void) {
    if (padlockController.view.window)
        return;

    UIWindow* window = activeKeyWindow();
    if (!window)
        return;

    if (!padlockController) {
        padlockController = [[AuthViewController alloc] init];
        padlockController.completion = ^(BOOL authenticated) {
            if (authenticated) {
                padlockAuthenticated = YES;
                [padlockController.view removeFromSuperview];
                padlockController = nil;
            }
        };
    }

    UIView* overlay = padlockController.view;
    overlay.frame = window.bounds;
    overlay.autoresizingMask =
        UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [window addSubview:overlay];
}

void removePadlockOverlay(void) {
    [padlockController pauseAuthentication];
    [padlockController.view removeFromSuperview];
    padlockController = nil;
}

NSString* testAlertVersion(void) {
    NSDictionary* info = NSBundle.mainBundle.infoDictionary;
    return [NSString stringWithFormat:@"%@/%@/%@",
                                      info[@"CFBundleShortVersionString"] ?: @"",
                                      info[@"CFBundleVersion"] ?: @"",
                                      @NFB_VERSION_STRING];
}

void scheduleTestAlertIfNeeded(void) {
    if (testAlertScheduled ||
        [[NSUserDefaults.standardUserDefaults stringForKey:testAlertVersionKey]
            isEqualToString:testAlertVersion()]) return;

    testAlertScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
                       testAlertScheduled = NO;
                       if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
                           return;

                       UIWindow* window = activeKeyWindow();
                       UIViewController* root = window.rootViewController;
                       UIViewController* host = topMostController();
                       if (!host || !root.view.window ||
                           ([BHTSettings boolForKey:@"padlock"] && !padlockAuthenticated) ||
                           [host isKindOfClass:UIAlertController.class] ||
                           [host isKindOfClass:AuthViewController.class]) {
                           scheduleTestAlertIfNeeded();
                           return;
                       }

                       NSString* version = testAlertVersion();
                       if ([[NSUserDefaults.standardUserDefaults stringForKey:testAlertVersionKey]
                               isEqualToString:version]) return;

                       UIAlertController* alert = [UIAlertController
                           alertControllerWithTitle:[[BHTBundle sharedBundle] localizedStringForKey:@"GITHUB_DOWNLOAD_WARNING_TITLE"]
                                            message:[[BHTBundle sharedBundle] localizedStringForKey:@"GITHUB_DOWNLOAD_WARNING_MESSAGE"]
                                     preferredStyle:UIAlertControllerStyleAlert];
                       [alert addAction:[UIAlertAction actionWithTitle:@"OK"
                                                                 style:UIAlertActionStyleDefault
                                                               handler:nil]];
                       [topMostController() presentViewController:alert
                                                         animated:YES
                                                       completion:^{
                                                           [NSUserDefaults.standardUserDefaults setObject:version
                                                                                                   forKey:testAlertVersionKey];
                                                       }];
                   });
}

static NSString* BHTNormalizeAccountHandle(NSString* username) {
    if (![username isKindOfClass:[NSString class]]) {
        return @"";
    }
    NSString* trimmed = [username stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    while ([trimmed hasPrefix:@"@"]) {
        trimmed = [trimmed substringFromIndex:1];
    }
    return trimmed;
}

BOOL BHTSwitchToAccountMatchingUsername(NSString* username, BOOL* didChangeAccount) {
    if (didChangeAccount) {
        *didChangeAccount = NO;
    }
    NSString* target = BHTNormalizeAccountHandle(username);
    if (target.length == 0) {
        return NO;
    }

    Class twitterCls = objc_getClass("TFNTwitter");
    if (!twitterCls || ![twitterCls respondsToSelector:@selector(sharedTwitter)]) {
        return NO;
    }
    id shared = ((id (*)(id, SEL))objc_msgSend)(twitterCls, @selector(sharedTwitter));
    if (!shared || ![shared respondsToSelector:@selector(accounts)]) {
        return NO;
    }
    id accounts = ((id (*)(id, SEL))objc_msgSend)(shared, @selector(accounts));
    if (![accounts isKindOfClass:[NSArray class]]) {
        return NO;
    }

    id matched = nil;
    for (id acct in (NSArray*)accounts) {
        if ([acct respondsToSelector:@selector(username)]) {
            NSString* acctName = BHTNormalizeAccountHandle(((id (*)(id, SEL))objc_msgSend)(acct, @selector(username)));
            if (acctName.length > 0 && [acctName caseInsensitiveCompare:target] == NSOrderedSame) {
                matched = acct;
                break;
            }
        }
    }
    if (!matched) {
        return NO;
    }

    Class hostCls = objc_getClass("T1HostViewController");
    if (!hostCls || ![hostCls respondsToSelector:@selector(sharedHostViewController)]) {
        return NO;
    }
    id host = ((id (*)(id, SEL))objc_msgSend)(hostCls, @selector(sharedHostViewController));
    if (!host || ![host respondsToSelector:@selector(viewAccount:animated:)]) {
        return NO;
    }

    if ([host respondsToSelector:@selector(currentAccount)]) {
        id current = ((id (*)(id, SEL))objc_msgSend)(host, @selector(currentAccount));
        if (current == matched) {
            return YES;
        }
        if (current && [current respondsToSelector:@selector(username)]) {
            NSString* currName = BHTNormalizeAccountHandle(((id (*)(id, SEL))objc_msgSend)(current, @selector(username)));
            if (currName.length > 0 && [currName caseInsensitiveCompare:target] == NSOrderedSame) {
                return YES;
            }
        }
    }

    @try {
        ((void (*)(id, SEL, id, BOOL))objc_msgSend)(host, @selector(viewAccount:animated:), matched, NO);
        if (didChangeAccount) {
            *didChangeAccount = YES;
        }
        return YES;
    } @catch (__unused NSException* exception) {
        return NO;
    }
}

NSURL* BHTHandleAccountDeepLinkURL(NSURL* url, BOOL* didChangeAccount) {
    if (didChangeAccount) {
        *didChangeAccount = NO;
    }
    if (![url isKindOfClass:[NSURL class]] || url.query.length == 0) {
        return nil;
    }

    NSURLComponents* comps = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    if (!comps || comps.queryItems.count == 0) {
        return nil;
    }

    NSString* targetAccount = nil;
    NSMutableArray<NSURLQueryItem*>* remaining = [NSMutableArray arrayWithCapacity:comps.queryItems.count];
    for (NSURLQueryItem* item in comps.queryItems) {
        if ([item.name caseInsensitiveCompare:@"account"] == NSOrderedSame) {
            if (targetAccount.length == 0 && item.value.length > 0) {
                targetAccount = item.value;
            }
        } else {
            [remaining addObject:item];
        }
    }

    if (targetAccount.length == 0) {
        return nil;
    }

    BHTSwitchToAccountMatchingUsername(targetAccount, didChangeAccount);
    comps.queryItems = remaining.count > 0 ? remaining : nil;
    return comps.URL;
}

@interface NSObject (BHTAppDelegateURLOpening)
- (BOOL)openURL:(NSURL*)url options:(NSDictionary*)options;
@end

void BHTOpenCleanDeepLinkURL(NSURL* cleanURL, double delaySeconds) {
    if (!cleanURL) {
        return;
    }
    int64_t delta = (int64_t)(MAX(delaySeconds, 0.01) * NSEC_PER_SEC);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delta), dispatch_get_main_queue(), ^{
        id delegate = [UIApplication sharedApplication].delegate;
        if ([delegate respondsToSelector:@selector(openURL:options:)]) {
            [delegate openURL:cleanURL options:@{}];
            return;
        }
        [[UIApplication sharedApplication] openURL:cleanURL options:@{} completionHandler:nil];
    });
}
