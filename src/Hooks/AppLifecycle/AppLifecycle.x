#import "AppLifecycle.h"

// MARK: - App Delegate hooks

%hook T1AppDelegate

- (_Bool)application:(__unsafe_unretained UIApplication*)application
    didFinishLaunchingWithOptions:(__unsafe_unretained id)arg2 {
    _Bool orig = %orig;

    [BHTManager cleanCache];
    if ([BHTSettings boolForKey:@"flex_twitter"]) {
        [[%c(FLEXManager) sharedManager] showExplorer];
    }

    dispatch_async(dispatch_get_main_queue(), ^{
        applySelectedThemeColor();
    });

    return orig;
}

- (void)applicationDidBecomeActive:(__unsafe_unretained id)arg1 {
    %orig;

    applySelectedThemeColor();
    prewarmWebCookiesIfNeeded();

    if ([BHTSettings boolForKey:@"padlock"]) {
        if (padlockAuthenticated) {
            removePadlockOverlay();
        } else {
            BOOL alreadyVisible = padlockController.view.window != nil;
            showPadlockOverlay();
            if (alreadyVisible)
                [padlockController resumeAuthenticationIfNeeded];
            else {
                AuthViewController* controller = padlockController;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (padlockController == controller)
                        [controller retryAuthentication];
                });
            }
        }
    } else {
        removePadlockOverlay();
    }

    scheduleTestAlertIfNeeded();
}

- (void)applicationWillResignActive:(__unsafe_unretained id)arg1 {
    %orig;

    if ([BHTSettings boolForKey:@"padlock"]) {
        // A visible lock view already covers the app during Face ID's own
        // temporary inactive transition. Only add one when leaving unlocked.
        if (padlockAuthenticated || !padlockController.view.window) {
            showPadlockOverlay();
            [padlockController pauseAuthentication];
        }
        padlockAuthenticated = NO;
    }

    if ([BHTSettings boolForKey:@"flex_twitter"]) {
        [[%c(FLEXManager) sharedManager] showExplorer];
    }
}

- (void)applicationDidEnterBackground:(__unsafe_unretained id)arg1 {
    %orig;

    if ([BHTSettings boolForKey:@"padlock"])
        [padlockController pauseAuthentication];
}

- (_Bool)openURL:(__unsafe_unretained NSURL*)url
        options:(__unsafe_unretained id)options {
    BOOL didSwitch = NO;
    NSURL* cleanURL = BHTHandleAccountDeepLinkURL(url, &didSwitch);
    if (cleanURL) {
        BHTOpenCleanDeepLinkURL(cleanURL, didSwitch ? 0.35 : 0.05);
        return YES;
    }
    return %orig;
}

- (_Bool)application:(__unsafe_unretained UIApplication*)application
            openURL:(__unsafe_unretained NSURL*)url
            options:(__unsafe_unretained id)options {
    BOOL didSwitch = NO;
    NSURL* cleanURL = BHTHandleAccountDeepLinkURL(url, &didSwitch);
    if (cleanURL) {
        BHTOpenCleanDeepLinkURL(cleanURL, didSwitch ? 0.35 : 0.05);
        return YES;
    }
    return %orig;
}

%end

static void BHDScheduleColdLaunchAccountDeepLink(NSURL* rawURL, NSInteger attemptsLeft) {
    if (!rawURL || attemptsLeft <= 0) {
        return;
    }
    Class hostCls = objc_getClass("T1HostViewController");
    Class twitterCls = objc_getClass("TFNTwitter");
    id host = (hostCls && [hostCls respondsToSelector:@selector(sharedHostViewController)])
                  ? ((id (*)(id, SEL))objc_msgSend)(hostCls, @selector(sharedHostViewController))
                  : nil;
    id shared = (twitterCls && [twitterCls respondsToSelector:@selector(sharedTwitter)])
                    ? ((id (*)(id, SEL))objc_msgSend)(twitterCls, @selector(sharedTwitter))
                    : nil;
    id accounts = (shared && [shared respondsToSelector:@selector(accounts)])
                      ? ((id (*)(id, SEL))objc_msgSend)(shared, @selector(accounts))
                      : nil;
    id currentAcct = (host && [host respondsToSelector:@selector(currentAccount)])
                         ? ((id (*)(id, SEL))objc_msgSend)(host, @selector(currentAccount))
                         : nil;
    id currentVC = (host && [host respondsToSelector:@selector(currentViewController)])
                       ? ((id (*)(id, SEL))objc_msgSend)(host, @selector(currentViewController))
                       : nil;
    Class launchCls = objc_getClass("T1LaunchViewController");
    BOOL splashStillUp = (launchCls && currentVC && [currentVC isKindOfClass:launchCls]);
    if (host && [accounts isKindOfClass:[NSArray class]] && [(NSArray*)accounts count] > 0 && currentAcct && !splashStillUp) {
        if ([host respondsToSelector:@selector(setPendingBootImmediateURLEvent:)]) {
            ((void (*)(id, SEL, id))objc_msgSend)(host, @selector(setPendingBootImmediateURLEvent:), nil);
        }
        BOOL didSwitch = NO;
        NSURL* cleanURL = BHTHandleAccountDeepLinkURL(rawURL, &didSwitch);
        if (cleanURL) {
            BHTOpenCleanDeepLinkURL(cleanURL, didSwitch ? 0.50 : 0.15);
        }
        return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
                       BHDScheduleColdLaunchAccountDeepLink(rawURL, attemptsLeft - 1);
                   });
}

%hook T1AppSceneDelegate

- (void)scene:(__unsafe_unretained id)scene
    willConnectToSession:(__unsafe_unretained id)session
                 options:(__unsafe_unretained id)connectionOptions {
    NSMutableArray<NSURL*>* pendingAccountURLs = [NSMutableArray array];
    if (@available(iOS 13.0, *)) {
        if ([connectionOptions respondsToSelector:@selector(URLContexts)]) {
            NSSet* contexts = ((id (*)(id, SEL))objc_msgSend)(connectionOptions, @selector(URLContexts));
            for (UIOpenURLContext* ctx in contexts) {
                NSURL* url = ctx.URL;
                if ([url isKindOfClass:[NSURL class]] && url.query.length > 0) {
                    NSURLComponents* comps = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
                    for (NSURLQueryItem* item in comps.queryItems) {
                        if ([item.name caseInsensitiveCompare:@"account"] == NSOrderedSame && item.value.length > 0) {
                            [pendingAccountURLs addObject:url];
                            break;
                        }
                    }
                }
            }
        }
    }

    %orig;

    if (pendingAccountURLs.count > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
                           for (NSURL* rawURL in pendingAccountURLs) {
                               BHDScheduleColdLaunchAccountDeepLink(rawURL, 24);
                           }
                       });
    }
}

- (void)scene:(__unsafe_unretained id)scene
    openURLContexts:(__unsafe_unretained NSSet*)URLContexts {
    if (@available(iOS 13.0, *)) {
        NSMutableSet* passthrough = [NSMutableSet set];
        NSMutableArray<NSURL*>* cleanURLs = [NSMutableArray array];
        BOOL anySwitched = NO;

        for (UIOpenURLContext* ctx in URLContexts) {
            BOOL switched = NO;
            NSURL* cleanURL = BHTHandleAccountDeepLinkURL(ctx.URL, &switched);
            if (cleanURL) {
                [cleanURLs addObject:cleanURL];
                if (switched) {
                    anySwitched = YES;
                }
            } else {
                [passthrough addObject:ctx];
            }
        }

        if (cleanURLs.count > 0) {
            if (passthrough.count > 0) {
                %orig(scene, passthrough);
            }
            for (NSURL* cleanURL in cleanURLs) {
                BHTOpenCleanDeepLinkURL(cleanURL, anySwitched ? 0.35 : 0.05);
            }
            return;
        }
    }
    %orig;
}

%end

%hook TFNTwitterAccount
- (_Bool)shouldJumpBackToHomeWithActiveTimeStamp:(double)active
                               inactiveTimeStamp:(double)inactive {
    if ([BHTSettings boolForKey:@"no_focus_lost"])
        return NO;
    return %orig(active, inactive);
}
%end

// MARK: - Restore Launch Animation

%hook T1AnimatedLaunchScreenView

- (void)layoutSubviews {
    %orig;
    stripLaunchRevealMask((UIView*)self);
}

- (void)animateRevealWithCompletion:(id)completion {
    stripLaunchRevealMask((UIView*)self);

    [UIView animateWithDuration:0.5
                     animations:^{
                         for (UIView* sub in ((UIView*)self).subviews) {
                             sub.backgroundColor = [UIColor clearColor];
                         }
                     }];

    %orig;
}

%end

%hook T1ViewControllerScribeEventObserver
- (void)viewControllerApplicationDidBecomeActive:(id)active {
    if ([BHTSettings boolForKey:@"no_focus_lost"]) {
        return;
    }
    %orig(active);
}
%end
