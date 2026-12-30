// Logos hooks wiring Native Queue History into Spotify's _TtC14Queue_ViewImpl19QueueViewController.
// Strictly inactive unless SGNativeUI() is YES.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Native/Player/SGNativeQueueHistory.h"

#pragma mark - Dynamic scroll & reorder delegate installation

typedef void (*SGWillEndDraggingIMP)(id, SEL, UIScrollView *, CGPoint, CGPoint *);
typedef void (*SGDidEndScrollAnimIMP)(id, SEL, UIScrollView *);
typedef void (*SGReorderRowIMP)(id, SEL, UITableView *, NSIndexPath *);

static SGWillEndDraggingIMP sOrigWillEndDragging = NULL;
static SGDidEndScrollAnimIMP sOrigDidEndScrollAnim = NULL;
static SGReorderRowIMP sOrigWillBeginReorder = NULL;
static SGReorderRowIMP sOrigDidEndReorder = NULL;
static SGReorderRowIMP sOrigDidCancelReorder = NULL;

static IMP sg_installDelegateHook(Class cls,
                                  SEL sel,
                                  IMP replacement,
                                  Protocol *proto,
                                  const char *fallbackTypes) {
    if (!cls || !sel || !replacement) return NULL;
    Method existing = class_getInstanceMethod(cls, sel);
    IMP current = existing ? method_getImplementation(existing) : NULL;
    if (current == replacement) return NULL;
    const char *types = existing ? method_getTypeEncoding(existing) : NULL;
    if (!types && proto) {
        types = protocol_getMethodDescription(proto, sel, NO, YES).types;
    }
    if (!types) types = fallbackTypes;
    if (!types) return NULL;
    if (class_addMethod(cls, sel, replacement, types)) {
        Class superCls = class_getSuperclass(cls);
        return (existing && superCls) ? class_getMethodImplementation(superCls, sel) : NULL;
    }
    return method_setImplementation(existing, replacement);
}

static void sg_queueWillEndDragging(id self,
                                    SEL _cmd,
                                    UIScrollView *scrollView,
                                    CGPoint velocity,
                                    CGPoint *targetContentOffset) {
    if (sOrigWillEndDragging) {
        sOrigWillEndDragging(self, _cmd, scrollView, velocity, targetContentOffset);
    }
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    if (session) {
        [session scrollViewWillEndDragging:scrollView withVelocity:velocity targetContentOffset:targetContentOffset];
    }
}

static void sg_queueDidEndScrollingAnimation(id self, SEL _cmd, UIScrollView *scrollView) {
    if (sOrigDidEndScrollAnim) {
        sOrigDidEndScrollAnim(self, _cmd, scrollView);
    }
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    if (session) {
        [session scrollViewDidEndScrollingAnimation:scrollView];
    }
}

static void sg_queueWillBeginReordering(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    if (session) {
        [session tableWillBeginReorderingRowAtIndexPath:indexPath];
    }
    if (sOrigWillBeginReorder) {
        sOrigWillBeginReorder(self, _cmd, tableView, indexPath);
    }
}

static void sg_queueDidEndReordering(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if (sOrigDidEndReorder) {
        sOrigDidEndReorder(self, _cmd, tableView, indexPath);
    }
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    if (session) {
        [session tableDidEndReorderingRowAtIndexPath:indexPath];
    }
}

static void sg_queueDidCancelReordering(id self, SEL _cmd, UITableView *tableView, NSIndexPath *indexPath) {
    if (sOrigDidCancelReorder) {
        sOrigDidCancelReorder(self, _cmd, tableView, indexPath);
    }
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    if (session) {
        [session tableDidCancelReorderingRowAtIndexPath:indexPath];
    }
}

static void sg_installOptionalDelegates(Class queueClass) {
    if (!queueClass) return;
    Protocol *scrollProto = @protocol(UIScrollViewDelegate);
    sOrigWillEndDragging = (SGWillEndDraggingIMP)sg_installDelegateHook(
        queueClass,
        @selector(scrollViewWillEndDragging:withVelocity:targetContentOffset:),
        (IMP)sg_queueWillEndDragging,
        scrollProto,
        "v@:@{CGPoint=dd}^{CGPoint=dd}");
    sOrigDidEndScrollAnim = (SGDidEndScrollAnimIMP)sg_installDelegateHook(
        queueClass,
        @selector(scrollViewDidEndScrollingAnimation:),
        (IMP)sg_queueDidEndScrollingAnimation,
        scrollProto,
        "v@:@");
    sOrigWillBeginReorder = (SGReorderRowIMP)sg_installDelegateHook(
        queueClass,
        NSSelectorFromString(@"tableView:willBeginReorderingRowAtIndexPath:"),
        (IMP)sg_queueWillBeginReordering,
        nil,
        "v@:@@");
    sOrigDidEndReorder = (SGReorderRowIMP)sg_installDelegateHook(
        queueClass,
        NSSelectorFromString(@"tableView:didEndReorderingRowAtIndexPath:"),
        (IMP)sg_queueDidEndReordering,
        nil,
        "v@:@@");
    sOrigDidCancelReorder = (SGReorderRowIMP)sg_installDelegateHook(
        queueClass,
        NSSelectorFromString(@"tableView:didCancelReorderingRowAtIndexPath:"),
        (IMP)sg_queueDidCancelReordering,
        nil,
        "v@:@@");
}

#pragma mark - QueueViewController hooks

%group SGNativeQueueHistoryHooks

%hook SGNQQueueViewController

- (void)viewDidLoad {
    %orig;
    [SGNativeQueueHistorySessionForController(self, YES) controllerDidLoad];
}

- (void)viewWillAppear:(BOOL)animated {
    [SGNativeQueueHistorySessionForController(self, YES) controllerWillAppear:animated];
    %orig;
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [SGNativeQueueHistorySessionForController(self, YES) controllerDidAppear:animated];
}

- (void)viewDidLayoutSubviews {
    %orig;
    [SGNativeQueueHistorySessionForController(self, YES) controllerDidLayoutSubviews];
}

- (void)viewWillDisappear:(BOOL)animated {
    [SGNativeQueueHistorySessionForController(self, NO) controllerWillDisappear:animated];
    %orig;
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    [SGNativeQueueHistorySessionForController(self, NO) controllerDidDisappear:animated];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    [SGNativeQueueHistorySessionForController(self, NO) scrollViewWillBeginDragging:scrollView];
    %orig;
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    %orig;
    [SGNativeQueueHistorySessionForController(self, NO) scrollViewDidScroll:scrollView];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForController(self, NO);
    dispatch_block_t commit = [session prepareUpcomingSelectionInTable:tableView atIndexPath:indexPath];
    %orig;
    if (commit) commit();
}

%end

#pragma mark - Scoped UITableView & UIStackView hooks

%hook UITableView

- (void)setContentOffset:(CGPoint)contentOffset {
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForTable(self);
    if (session) {
        contentOffset = [session remappedContentOffsetForTable:self requestedOffset:contentOffset animated:NO];
    }
    %orig(contentOffset);
}

- (void)setContentOffset:(CGPoint)contentOffset animated:(BOOL)animated {
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForTable(self);
    if (session) {
        contentOffset = [session remappedContentOffsetForTable:self requestedOffset:contentOffset animated:animated];
    }
    %orig(contentOffset, animated);
}

- (void)setHidden:(BOOL)hidden {
    %orig;
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForTable(self);
    if (session) {
        [session tableDidChangeHidden:hidden];
    }
}

- (void)layoutSubviews {
    %orig;
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForTable(self);
    if (session) {
        [session tableDidLayoutSubviews];
    }
}

%end

%hook UIStackView

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = %orig;
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForStack(self);
    if (session) {
        return [session hitTestStackView:self point:point withEvent:event defaultHit:hit];
    }
    return hit;
}

%end

%end

%ctor {
    if (!SGNativeUI()) return;
    SGNativeQueueHistoryStart();
    Class queueClass = objc_getClass("_TtC14Queue_ViewImpl19QueueViewController");
    if (!queueClass) {
        SGLog(@"native queue history: QueueViewController class not found");
        return;
    }
    sg_installOptionalDelegates(queueClass);
    %init(SGNativeQueueHistoryHooks, SGNQQueueViewController = queueClass);
    SGLog(@"native queue history: hooks installed on %@", NSStringFromClass(queueClass));
}
