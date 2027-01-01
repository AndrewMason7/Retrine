// Logos hooks wiring Native Queue History into Spotify's _TtC14Queue_ViewImpl19QueueViewController.
// Strictly inactive unless SGNativeUI() is YES.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Native/Player/SGNativeQueueHistoryPrivate.h"
#import "Shared/WireGuard/SGWGABI.h"

#pragma mark - Dynamic scroll & reorder delegate installation

typedef void (*SGWillEndDraggingIMP)(id, SEL, UIScrollView *, CGPoint, CGPoint *);
typedef void (*SGDidEndScrollAnimIMP)(id, SEL, UIScrollView *);
typedef void (*SGReorderRowIMP)(id, SEL, UITableView *, NSIndexPath *);

static SGWillEndDraggingIMP sOrigWillEndDragging = NULL;
static SGDidEndScrollAnimIMP sOrigDidEndScrollAnim = NULL;
static SGReorderRowIMP sOrigWillBeginReorder = NULL;
static SGReorderRowIMP sOrigDidEndReorder = NULL;
static SGReorderRowIMP sOrigDidCancelReorder = NULL;

static BOOL sg_mismatch(Class cls, SEL sel) {
    SGLog(@"native queue history: disabled, missing or incompatible -[%s %s]", class_getName(cls), sel_getName(sel));
    return NO;
}

static BOOL sg_required(Class cls, SEL sel, const char *result, NSArray<NSString *> *args) {
    return SGWGMethodMatches(class_getInstanceMethod(cls, sel), result, args) || sg_mismatch(cls, sel);
}

static BOOL sg_delegate(Class cls, SEL sel, Protocol *proto, NSArray<NSString *> *args, const char **types) {
    Method method = class_getInstanceMethod(cls, sel);
    BOOL drag = sel == @selector(scrollViewWillEndDragging:withVelocity:targetContentOffset:);
    if (method) {
        *types = method_getTypeEncoding(method);
        if (SGWGMethodMatches(method, "v", args)) return YES;
        // Objective-C's inout qualifier is not emitted by Swift.
        if (drag && SGWGMethodMatches(method, "v", @[@"@", @(@encode(CGPoint)), @"N^{CGPoint=dd}"])) return YES;
        return sg_mismatch(cls, sel);
    }
    *types = protocol_getMethodDescription(proto, sel, NO, YES).types;
    if (!*types && !drag && proto == @protocol(UITableViewDelegate)) *types = "v@:@@";
    if (!*types) return sg_mismatch(cls, sel);
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:*types];
    if (signature.numberOfArguments != args.count + 2 || strcmp(signature.methodReturnType, "v")) return sg_mismatch(cls, sel);
    for (NSUInteger i = 0; i < signature.numberOfArguments; ++i) {
        const char *type = [signature getArgumentTypeAtIndex:i];
        if (drag && i == 4 && *type == 'N') ++type;
        if (strcmp(type, i == 0 ? "@" : i == 1 ? ":" : args[i - 2].UTF8String)) return sg_mismatch(cls, sel);
    }
    return YES;
}

static IMP sg_installDelegateHook(Class cls, SEL sel, IMP replacement, const char *types) {
    Method existing = class_getInstanceMethod(cls, sel);
    IMP original = existing ? method_getImplementation(existing) : NULL;
    class_replaceMethod(cls, sel, replacement, types);
    return original;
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
    [session prepareUpcomingSelectionInTable:tableView atIndexPath:indexPath];
    %orig;
}

%end

%end

#pragma mark - Scoped UITableView & UIStackView hooks

static char sg_subclassKey, sg_baseKey;

static Class sg_baseClass(Class cls) {
    for (; cls; cls = class_getSuperclass(cls)) {
        Class base = objc_getAssociatedObject(cls, &sg_baseKey);
        if (base) return base;
    }
    return Nil;
}

static IMP sg_super(id view, SEL sel) {
    return class_getMethodImplementation(sg_baseClass(object_getClass(view)), sel);
}

static void sg_offset(UITableView *self, SEL cmd, CGPoint contentOffset) {
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForTable(self);
    if (session) {
        contentOffset = [session remappedContentOffsetForTable:self requestedOffset:contentOffset animated:NO];
    }
    ((void (*)(id, SEL, CGPoint))sg_super(self, cmd))(self, cmd, contentOffset);
}

static void sg_animatedOffset(UITableView *self, SEL cmd, CGPoint contentOffset, BOOL animated) {
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForTable(self);
    if (session) {
        contentOffset = [session remappedContentOffsetForTable:self requestedOffset:contentOffset animated:animated];
    }
    ((void (*)(id, SEL, CGPoint, BOOL))sg_super(self, cmd))(self, cmd, contentOffset, animated);
}

static void sg_hidden(UITableView *self, SEL cmd, BOOL hidden) {
    ((void (*)(id, SEL, BOOL))sg_super(self, cmd))(self, cmd, hidden);
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForTable(self);
    if (session) {
        [session tableDidChangeHidden:hidden];
    }
}

static void sg_layout(UITableView *self, SEL cmd) {
    ((void (*)(id, SEL))sg_super(self, cmd))(self, cmd);
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForTable(self);
    if (session) {
        [session tableDidLayoutSubviews];
    }
}

static UIView *sg_hit(UIStackView *self, SEL cmd, CGPoint point, UIEvent *event) {
    UIView *hit = ((UIView *(*)(id, SEL, CGPoint, UIEvent *))sg_super(self, cmd))(self, cmd, point, event);
    SGNativeQueueHistorySession *session = SGNativeQueueHistorySessionForStack(self);
    if (session) {
        return [session hitTestStackView:self point:point withEvent:event defaultHit:hit];
    }
    return hit;
}

static BOOL sg_validateViews(Class table, Class stack) {
    return sg_required(table, @selector(setContentOffset:), "v", @[@(@encode(CGPoint))]) &&
           sg_required(table, @selector(setContentOffset:animated:), "v", @[@(@encode(CGPoint)), @(@encode(BOOL))]) &&
           sg_required(table, @selector(setHidden:), "v", @[@(@encode(BOOL))]) &&
           sg_required(table, @selector(layoutSubviews), "v", @[]) &&
           sg_required(stack, @selector(hitTest:withEvent:), "@", @[@(@encode(CGPoint)), @"@"]);
}

static BOOL sg_override(Class cls, SEL sel, IMP impl) {
    return class_addMethod(cls, sel, impl, method_getTypeEncoding(class_getInstanceMethod(class_getSuperclass(cls), sel)));
}

static Class sg_viewClass(Class original, BOOL table) {
    if (sg_baseClass(original)) return original;
    Class cached = objc_getAssociatedObject(original, &sg_subclassKey);
    if (cached) return cached;
    const char *base = class_getName(original);
    // KVO must be able to restore its own isa when observation ends.
    if (!strncmp(base, "NSKVONotifying_", 15)) return Nil;
    NSString *name = [NSString stringWithFormat:@"SGNQ_%s", base];
    Class cls = objc_allocateClassPair(original, name.UTF8String, 0);
    if (!cls) return Nil;
    BOOL ok = table ?
        sg_override(cls, @selector(setContentOffset:), (IMP)sg_offset) &&
        sg_override(cls, @selector(setContentOffset:animated:), (IMP)sg_animatedOffset) &&
        sg_override(cls, @selector(setHidden:), (IMP)sg_hidden) &&
        sg_override(cls, @selector(layoutSubviews), (IMP)sg_layout) :
        sg_override(cls, @selector(hitTest:withEvent:), (IMP)sg_hit);
    if (!ok) {
        objc_disposeClassPair(cls);
        return Nil;
    }
    objc_registerClassPair(cls);
    objc_setAssociatedObject(cls, &sg_baseKey, original, OBJC_ASSOCIATION_ASSIGN);
    objc_setAssociatedObject(original, &sg_subclassKey, cls, OBJC_ASSOCIATION_ASSIGN);
    return cls;
}

BOOL SGNativeQueueHistoryAttachViews(UITableView *table, UIStackView *stack) {
    Class tableClass = object_getClass(table), stackClass = object_getClass(stack);
    if (!sg_validateViews(tableClass, stackClass)) return NO;
    Class nextTable = sg_viewClass(tableClass, YES), nextStack = sg_viewClass(stackClass, NO);
    if (!nextTable || !nextStack) {
        SGLog(@"native queue history: cannot subclass %s", class_getName(!nextTable ? tableClass : stackClass));
        return NO;
    }
    if (nextTable != tableClass) object_setClass(table, nextTable);
    if (nextStack != stackClass) object_setClass(stack, nextStack);
    return YES;
}

void SGNativeQueueHistoryDetachView(UIView *view) {
    Class current = object_getClass(view);
    Class original = objc_getAssociatedObject(current, &sg_baseKey);
    if (original) object_setClass(view, original);
}

BOOL SGNativeQueueHistoryInstall(Class queueClass) {
    if (!queueClass || ![queueClass isSubclassOfClass:UIViewController.class]) {
        SGLog(@"native queue history: missing or incompatible QueueViewController");
        return NO;
    }
    SEL drag = @selector(scrollViewWillEndDragging:withVelocity:targetContentOffset:);
    SEL animation = @selector(scrollViewDidEndScrollingAnimation:);
    SEL begin = NSSelectorFromString(@"tableView:willBeginReorderingRowAtIndexPath:");
    SEL end = NSSelectorFromString(@"tableView:didEndReorderingRowAtIndexPath:");
    SEL cancel = NSSelectorFromString(@"tableView:didCancelReorderingRowAtIndexPath:");
    const char *dragTypes, *animationTypes, *beginTypes, *endTypes, *cancelTypes;
    NSArray *animated = @[@(@encode(BOOL))], *row = @[@"@", @"@"];
    if (!sg_required(queueClass, @selector(viewDidLoad), "v", @[]) ||
        !sg_required(queueClass, @selector(viewWillAppear:), "v", animated) ||
        !sg_required(queueClass, @selector(viewDidAppear:), "v", animated) ||
        !sg_required(queueClass, @selector(viewDidLayoutSubviews), "v", @[]) ||
        !sg_required(queueClass, @selector(viewWillDisappear:), "v", animated) ||
        !sg_required(queueClass, @selector(viewDidDisappear:), "v", animated) ||
        !sg_required(queueClass, @selector(scrollViewWillBeginDragging:), "v", @[@"@"]) ||
        !sg_required(queueClass, @selector(scrollViewDidScroll:), "v", @[@"@"]) ||
        !sg_required(queueClass, @selector(tableView:didSelectRowAtIndexPath:), "v", row) ||
        !sg_delegate(queueClass, drag, @protocol(UIScrollViewDelegate), @[@"@", @(@encode(CGPoint)), @(@encode(CGPoint *))], &dragTypes) ||
        !sg_delegate(queueClass, animation, @protocol(UIScrollViewDelegate), @[@"@"], &animationTypes) ||
        !sg_delegate(queueClass, begin, @protocol(UITableViewDelegate), row, &beginTypes) ||
        !sg_delegate(queueClass, end, @protocol(UITableViewDelegate), row, &endTypes) ||
        !sg_delegate(queueClass, cancel, @protocol(UITableViewDelegate), row, &cancelTypes) ||
        !sg_validateViews(UITableView.class, UIStackView.class)) return NO;
    sOrigWillEndDragging = (SGWillEndDraggingIMP)sg_installDelegateHook(queueClass, drag, (IMP)sg_queueWillEndDragging, dragTypes);
    sOrigDidEndScrollAnim = (SGDidEndScrollAnimIMP)sg_installDelegateHook(queueClass, animation, (IMP)sg_queueDidEndScrollingAnimation, animationTypes);
    sOrigWillBeginReorder = (SGReorderRowIMP)sg_installDelegateHook(queueClass, begin, (IMP)sg_queueWillBeginReordering, beginTypes);
    sOrigDidEndReorder = (SGReorderRowIMP)sg_installDelegateHook(queueClass, end, (IMP)sg_queueDidEndReordering, endTypes);
    sOrigDidCancelReorder = (SGReorderRowIMP)sg_installDelegateHook(queueClass, cancel, (IMP)sg_queueDidCancelReordering, cancelTypes);
    %init(SGNativeQueueHistoryHooks, SGNQQueueViewController = queueClass);
    SGNativeQueueHistoryStart();
    SGLog(@"native queue history: hooks installed on %@", NSStringFromClass(queueClass));
    return YES;
}

%ctor {
    if (!SGNativeUI()) return;
    SGNativeQueueHistoryInstall(objc_getClass("_TtC14Queue_ViewImpl19QueueViewController"));
}
