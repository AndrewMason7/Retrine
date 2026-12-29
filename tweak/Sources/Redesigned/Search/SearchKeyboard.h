#import "Redesigned/Navbar/Navbar.h"
#import "Redesigned/Search/Search.h"
#import "Shared/SpotifyControls/SGControlActivation.h"
#import <objc/runtime.h>
#if SG_DRIVER
#import "Diagnostics/Diagnostics.h"
#define SGRSearchLog(...) do { if (SGIsDebugBuild()) SGLog(@"search keyboard: " __VA_ARGS__); } while (0)
#else
#define SGRSearchLog(...) ((void)0)
#endif

static inline BOOL SGRSearchKeyboardEnabled(void) {
    return SGHidden(SGRKeyNavbarKeyboard) || SGHidden(SGRKeySearchOpensKeyboard);
}

static inline UIViewController *SGRSearchPresented(UIViewController *controller) {
    while (controller) {
        UIViewController *sheet = controller.presentedViewController;
        if (sheet) return sheet;
        if ([controller isKindOfClass:UINavigationController.class]) {
            controller = ((UINavigationController *)controller).topViewController;
        } else if ([controller isKindOfClass:UITabBarController.class]) {
            controller = ((UITabBarController *)controller).selectedViewController;
        } else {
            UIView *root = controller.viewIfLoaded;
            UIWindow *window = root.window;
            CGRect bounds = CGRectIntersection([root convertRect:root.bounds toView:window], window.bounds);
            CGFloat largest = bounds.size.width * bounds.size.height / 2;
            UIViewController *shown = nil;
            for (UIViewController *child in controller.childViewControllers.reverseObjectEnumerator) {
                UIView *view = child.viewIfLoaded;
                if (!view.window || view.window != window || view.alpha < 0.01 || !SGShownUnder(view, window)) continue;
                CGRect frame = CGRectIntersection([view convertRect:view.bounds toView:window], bounds);
                CGFloat area = frame.size.width * frame.size.height;
                if (area <= largest) continue;
                largest = area;
                shown = child;
            }
            controller = shown;
        }
    }
    return nil;
}

static inline BOOL SGRSearchSystemWindow(UIWindow *window) {
    NSString *name = NSStringFromClass(window.class);
    return [name containsString:@"FLEX"] || [name containsString:@"Keyboard"] ||
           [name containsString:@"TextEffects"] || [name containsString:@"Autofill"] ||
           [name containsString:@"InputWindow"] || [name containsString:@"RemoteTextInput"];
}

static inline UIView *SGRSearchFieldIn(UIWindow *window, UIView *root, UIView *__strong *cover) {
    return SGFirstView(root, ^BOOL(UIView *view) {
        if (![view.accessibilityIdentifier isEqual:@"SearchHeaderFind.SearchBar"] ||
            CGRectIsEmpty(view.bounds) || !SGShownUnder(view, window) || !SGRSourceEnabled(view)) return NO;
        CGPoint center = [view convertPoint:CGPointMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds)) toView:window];
        UIView *hit = [window hitTest:center withEvent:nil];
        if (![hit isDescendantOfView:view]) {
            if (hit && ![view isDescendantOfView:hit]) *cover = hit;
            return NO;
        }
        for (UIWindow *other in window.windowScene.windows) {
            if (other.windowLevel <= window.windowLevel || other.hidden || other.alpha == 0 || SGRSearchSystemWindow(other)) continue;
            if (![other hitTest:[window convertPoint:center toWindow:other] withEvent:nil]) continue;
            *cover = other;
            return NO;
        }
        return YES;
    });
}

static inline BOOL SGRSearchCovered(UIWindow *window) {
    if (!SGRSearchKeyboardEnabled() || !window || window.windowScene.activationState != UISceneActivationStateForegroundActive) return NO;
    if (!window.isKeyWindow || SGRSearchPresented(window.rootViewController)) return YES;
    UIView *cover = nil;
    return !SGRSearchFieldIn(window, window, &cover) && cover;
}

// Browse appearance and tab confirmation can arrive in either order for one visit.
static inline NSTimer *SGRSearchPending(UIWindow *window) {
    return objc_getAssociatedObject(window, sel_registerName("sgr_searchKeyboardTimer"));
}

static inline void SGRResetSearchVisit(UIWindow *window) {
    NSTimer *pending = SGRSearchPending(window);
    if (pending.valid) SGRSearchLog(@"cancel reset");
    [pending invalidate];
    objc_setAssociatedObject(window, sel_registerName("sgr_searchKeyboardOpened"), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static inline UIView *SGRSearchTextResponder(UIWindow *window) {
    return SGFirstView(window, ^BOOL(UIView *view) {
        return view.isFirstResponder && ![view isKindOfClass:UIWindow.class] &&
            ([view isKindOfClass:UITextField.class] || [view isKindOfClass:UITextView.class] ||
             [view conformsToProtocol:@protocol(UIKeyInput)]);
    });
}

static inline BOOL SGRSearchBelowTop(UIViewController *page) {
    UINavigationController *stack = page.navigationController;
    if (!stack) return NO;
    // Spotify may wrap Browse in a hosting controller on the stack.
    for (UIViewController *owner = page; owner && owner != stack; owner = owner.parentViewController)
        if (owner == stack.topViewController) return NO;
    return YES;
}

static inline void SGRRequestSearch(UIWindow *window, UIViewController *browse, UIView *(^destination)(void)) {
    if (!window || window.windowScene.activationState != UISceneActivationStateForegroundActive ||
        !SGRSearchKeyboardEnabled() || objc_getAssociatedObject(window, sel_registerName("sgr_searchKeyboardOpened"))) return;
    if (browse && SGRSearchPending(window).valid) {
        objc_setAssociatedObject(browse, sel_registerName("sgr_searchKeyboardTimer"), SGRSearchPending(window), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (browse && (!SGHidden(SGRKeySearchOpensKeyboard) || SGRSearchBelowTop(browse))) return;
    if (SGRSearchPending(window).valid) SGRResetSearchVisit(window);
    // Spotify can confirm Search before Create's dismissal releases hit testing.
    const NSTimeInterval dismissalBudget = 1.5, probeInterval = 0.05;
    CFTimeInterval deadline = CACurrentMediaTime() + dismissalBudget;
    __weak UIWindow *target = window;
    __weak UIViewController *owner = browse;
    BOOL fromPage = browse != nil;
    SGRSearchLog(@"start %@", fromPage ? @"page" : @"tab");
#if SG_DRIVER
    __block NSString *veto = @"no probe";
#define SGRSearchWait(...) do { if (SGIsDebugBuild()) veto = [NSString stringWithFormat:__VA_ARGS__]; return; } while (0)
#else
#define SGRSearchWait(...) return
#endif
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:probeInterval repeats:YES block:^(NSTimer *tick) {
        UIWindow *host = target;
        UIViewController *page = owner;
        if (!host.windowScene || host.windowScene.activationState != UISceneActivationStateForegroundActive) {
            SGRSearchLog(@"cancel inactive");
            [tick invalidate];
            return;
        }
        if (!SGRSearchKeyboardEnabled() || (fromPage && !SGHidden(SGRKeySearchOpensKeyboard))) {
            SGRSearchLog(@"cancel prefs");
            [tick invalidate];
            return;
        }
        if (CACurrentMediaTime() >= deadline) {
            SGRSearchLog(@"timeout %@", veto);
            [tick invalidate];
            return;
        }
        if (!host.isKeyWindow) SGRSearchWait(@"not-key");
        UIViewController *sheet = SGRSearchPresented(host.rootViewController);
        if (sheet) SGRSearchWait(@"presented=%@", sheet.class);
        [host layoutIfNeeded];
        UIView *root = fromPage ? page.viewIfLoaded : destination();
        if ((root != host && root.window != host) || (fromPage && SGRSearchBelowTop(page)))
            SGRSearchWait(@"not-active");
        UIView *cover = nil;
        UIView *field = SGRSearchFieldIn(host, root, &cover);
        if (!field && [cover isKindOfClass:UIWindow.class]) SGRSearchWait(@"window=%@", cover.class);
        if (!field) SGRSearchWait(@"hit=%@", cover.class);
        UIView *responder = SGRSearchTextResponder(host);
        if (responder) SGRSearchWait(@"responder=%@", responder.class);
        for (UIResponder *r = field; r; r = r.nextResponder)
            if ([r isKindOfClass:UIViewController.class] && SGRSearchBelowTop((UIViewController *)r))
                SGRSearchWait(@"pushed");
        UIView *input = SGFirstView(field, ^BOOL(UIView *v) {
            return [v isKindOfClass:UITextField.class] || [v isKindOfClass:UITextView.class];
        });
        if (!tick.valid) return;
        BOOL activated;
        if (input.canBecomeFirstResponder) activated = [input becomeFirstResponder];
        else {
            UIControl *control = SGFirstControlIn(field);
            activated = SGRFire(control) || [(control ?: field) accessibilityActivate];
        }
        if (!activated) SGRSearchWait(@"activation failed=%@", field.class);
        SGRSearchLog(@"activated %@", field.class);
        if (!tick.valid) return;
        [tick invalidate];
        objc_setAssociatedObject(host, sel_registerName("sgr_searchKeyboardOpened"), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }];
#undef SGRSearchWait
    objc_setAssociatedObject(window, sel_registerName("sgr_searchKeyboardTimer"), timer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (browse) objc_setAssociatedObject(browse, sel_registerName("sgr_searchKeyboardTimer"), timer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    timer.fireDate = NSDate.date;
}
#undef SGRSearchLog
