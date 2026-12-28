#import "SavedInSheet.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import "Core/SGCore.h"
#import "Core/SGPowerMode.h"
#import "Redesigned/Kit/SGRChips.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRPass.h"
#import "Redesigned/Kit/SGRAccent.h"
#import "Redesigned/Kit/SGRRestyle.h"
#import "Redesigned/Kit/SGRSurface.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Theme/SGRTheme.h"

extern void SGRPlainCheckRefreshButton(UIButton *button);

static NSString *const kHeaderIdentifier = @"Components.UI.SavedInHeaderAddToPlaylist";
static NSString *const kNewPlaylistRowIdentifier = @"NewPlaylist.Row.AddToPlaylist";
static NSString *const kArtworkIdentifier = @"Encore.ImageView";
static NSString *const kTableIdentifier = @"AddToPlaylistTableView";
static NSString *const kTopNewPlaylistIdentifier = @"AddToPlaylist.TopBar.NewPlaylistButton";
static NSString *const kHeaderNewPlaylistIdentifier = @"SavedInHeaderAddToPlaylist.NewPlaylistButton";
static NSString *const kManageDefaultsIdentifier = @"SavedInHeaderAddToPlaylist.ManageDefaultsButton";
static NSString *const kDoneButtonIdentifier = @"done-button";
static NSString *const kSearchFieldIdentifier = @"Components.Header.UI.Toolbar.SearchField";

static NSString *const kSheetSurfaceIdentifier = @"SGR.SavedIn.GlassSurface";
static NSString *const kTopCloseIdentifier = @"SGR.SavedIn.CloseButton";
static NSString *const kTopDoneIdentifier = @"SGR.SavedIn.DoneButton";
static NSString *const kTopTitleIdentifier = @"SGR.SavedIn.TopTitle";
static NSString *const kSearchGlassIdentifier = @"SGR.SavedIn.SearchGlass";

// Spotify's icon box for a folder and New playlist is 48 pt; SGRRadiusCover (8pt) rounds thumbnails and tiles.
static const CGFloat kBoxSmallestSide = 40, kThumbLargestSide = 64;
static const CGFloat kDefaultSheetRadius = 28;
static const CGFloat kTopBarDefaultY = 14, kTopBarTitleGap = 12;
static const CGFloat kSearchMaxRadius = 18;
static const CGFloat kAccentGlassTintAlpha = 0.62, kAccentBlurTintAlpha = 0.78;
// The "Default" line is set smaller than the title under it; Spotify's title and subtitle differ by less.
static const CGFloat kEyebrowShare = 0.85;
static const CGFloat kShownAlpha = 0.01;
// Spotify's divider is a line at most this many points thick, across at least this share of the list.
static const CGFloat kDividerThickest = 2, kDividerShare = 0.5;
// Spotify wraps the container in opaque/translucent gray washes (#121212..#404040) spanning the sheet width.
static const CGFloat kWashWidthShare = 0.85, kWashMaxWhite = 68.0 / 255.0;

static char kRowKey, kArtKey, kHeaderKey, kNewRowKey, kRowLineKey, kDividerKey, kDividerLineKey;
static char kAddButtonKey, kCurationButtonKey, kCurationIconKey, kAddBoxKey, kMainViewKey, kListKey;
static char kDoneHostKey, kDoneButtonKey, kLabelStyleKey, kLabelObservedKey;
static char kSheetSurfaceKey, kTopBarKey, kTopCloseGlassKey, kTopDoneGlassKey, kCircleStateKey;
static char kHeaderTitleSourceKey, kHeaderTitleSyncedKey, kSearchGlassKey, kToggleObservedKey;
static char kHeaderNewPlaylistKey, kManageKey, kDoneObservedKey;

@interface SGRSavedInLabelStyle : NSObject
@property (nonatomic, strong) UIFont *font;
@property (nonatomic, strong) UIColor *ink;
@end
@implementation SGRSavedInLabelStyle @end

@interface SGRSavedInGlassState : NSObject
@property (nonatomic) BOOL solid;
@property (nonatomic) BOOL accent;
@property (nonatomic) BOOL legacy;
@property (nonatomic) UIUserInterfaceStyle style;
@property (nonatomic, strong) UIColor *accentColor;
@property (nonatomic, strong) SGRThemePalette *palette;
@end
@implementation SGRSavedInGlassState @end

@interface SGRSavedInRowState : NSObject
@property (nonatomic, copy) NSString *identity;
@property (nonatomic) BOOL initialSaved;
@property (nonatomic) BOOL currentSaved;
@end
@implementation SGRSavedInRowState @end

@interface SGRSavedInGlassSurface : UIVisualEffectView
@property (nonatomic) BOOL configured;
@property (nonatomic) BOOL solid;
@property (nonatomic) UIUserInterfaceStyle appearanceStyle;
@property (nonatomic, strong) SGRThemePalette *palette;
@end

@implementation SGRSavedInGlassSurface
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.accessibilityIdentifier = kSheetSurfaceIdentifier;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.layer.zPosition = -1;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    return self;
}
@end

static BOOL activateControl(UIView *source) {
    if (!source || !SGRSourceEnabled(source)) return NO;
    UIControl *control = SGFirstControlIn(source);
    if (control && SGRFire(control)) return YES;
    id target = control ?: source;
    return [target accessibilityActivate];
}

static void dismissSheetFrom(UIView *view) {
    for (UIResponder *r = view; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        UIViewController *vc = (UIViewController *)r;
        if (vc.presentingViewController) {
            [vc dismissViewControllerAnimated:YES completion:nil];
            return;
        }
    }
}

@interface SGRSavedInTopBar : NSObject
@property (nonatomic, weak) UIView *container;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UIButton *doneButton;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, weak) UIControl *cancelSource;
@property (nonatomic, weak) UIControl *doneTopSource;
@property (nonatomic, weak) UIControl *doneBottomSource;
@property (nonatomic, weak) UIControl *topNewPlaylistSource;
@property (nonatomic, weak) UILabel *titleSource;
@property (nonatomic, strong) NSMutableDictionary<NSIndexPath *, SGRSavedInRowState *> *rowStates;
@end

@implementation SGRSavedInTopBar
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _rowStates = [NSMutableDictionary dictionary];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(environmentChanged:)
                                               name:UIAccessibilityReduceTransparencyStatusDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(environmentChanged:)
                                               name:SGOptimizedModeDidChange object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(environmentChanged:)
                                               name:SGPageThemeDidChange object:nil];
    return self;
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
- (void)environmentChanged:(NSNotification *)note {
    dispatch_block_t refresh = ^{
        UIView *container = self.container;
        if (!container.window) return;
        UIView *surfaceRoot = SGRSheetAround(container) ?: container;
        SGRSavedInGlassSurface *surface = objc_getAssociatedObject(surfaceRoot, &kSheetSurfaceKey);
        if (surface) surface.configured = NO;
        SGRSavedInStyleContainer(container);
    };
    if (NSThread.isMainThread) refresh();
    else dispatch_async(dispatch_get_main_queue(), refresh);
}
- (void)closeTapped:(UIButton *)sender {
    if (activateControl(self.cancelSource)) return;
    dismissSheetFrom(self.container);
}
- (void)doneTapped:(UIButton *)sender {
    if (activateControl(self.doneBottomSource)) return;
    if (activateControl(self.doneTopSource)) return;
    dismissSheetFrom(self.container);
}
@end

typedef struct {
    UIColor *primary, *secondary, *tertiary, *accent, *hairline;
} SGRSavedInInk;

static Class atpContainerViewClass(void) {
    static Class cls;
    if (!cls) cls = SGFileprivateViewClass("_TtC34PlaylistCuration_AddToPlaylistImplP33_9751DD8B2AF413590376B80A8605FDF316ATPContainerView",
                                           UIView.class);
    return cls;
}

static Class atpMainViewClass(void) {
    static Class cls;
    if (!cls) cls = objc_getClass("_TtC34PlaylistCuration_AddToPlaylistImpl11ATPMainView")
                 ?: NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPMainView");
    return cls;
}

static Class atpTableViewClass(void) {
    static Class cls;
    if (!cls) cls = objc_getClass("_TtC34PlaylistCuration_AddToPlaylistImpl12ATPTableView")
                 ?: NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPTableView");
    return cls;
}

static Class atpDoneViewClass(void) {
    static Class cls;
    if (!cls) cls = objc_getClass("_TtC34PlaylistCuration_AddToPlaylistImpl17ATPDoneButtonView")
                 ?: NSClassFromString(@"PlaylistCuration_AddToPlaylistImpl.ATPDoneButtonView");
    return cls;
}

static UIView *containerFor(UIView *view) {
    Class containerCls = atpContainerViewClass();
    for (UIView *v = view; v; v = v.superview) {
        if (objc_getAssociatedObject(v, &kTopBarKey)) return v;
        if ((containerCls && [v isKindOfClass:containerCls]) || SGClassEndsWith(v.class, @"ATPContainerView")) return v;
    }
    return nil;
}

static SGRThemePalette *paletteFor(UIView *view) {
    SGRThemePalette *viewPalette = SGRThemeForView ? SGRThemeForView(view) : nil;
    // Below iOS 26, SGRSheetPaneSurface/SGRSurfacePlate resolves its backing via SGRThemeForView;
    // match it so ink never diverges from the rendered legacy backing polarity.
    if (SGBelowiOS26()) return viewPalette;
    // On iOS 26+, Saved in paints its own Liquid Glass surface instead of SGRSurfacePlate,
    // so a Light app theme wins over SGRTheme.x's darkPanel fallback for unstyled sheets.
    SGRThemePalette *pagePalette = SGRThemeForPage(nil);
    if (pagePalette && [pagePalette respondsToSelector:@selector(style)] && pagePalette.style == UIUserInterfaceStyleLight) {
        return pagePalette;
    }
    return viewPalette ?: pagePalette;
}

static UIUserInterfaceStyle effectiveStyleFor(UIView *view, SGRThemePalette *palette) {
    if (palette && [palette respondsToSelector:@selector(style)] && palette.style != UIUserInterfaceStyleUnspecified) {
        return palette.style;
    }
    // Unthemed legacy SGRSurfacePlate renders a dark backing regardless of system appearance.
    if (SGBelowiOS26()) return UIUserInterfaceStyleDark;
    UIUserInterfaceStyle style = view.window ? view.window.traitCollection.userInterfaceStyle : view.traitCollection.userInterfaceStyle;
    return style == UIUserInterfaceStyleLight ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
}

static SGRSavedInInk inkFor(UIView *view, SGRThemePalette *palette, UIUserInterfaceStyle style) {
    if (palette) {
        return (SGRSavedInInk){
            palette.primary ?: (style == UIUserInterfaceStyleLight ? UIColor.blackColor : SGRPrimary()),
            palette.secondary ?: SGRSecondary(),
            palette.tertiary ?: SGRTertiary(),
            palette.accent ?: SGRAccent(),
            palette.hairline ?: SGRHairline(),
        };
    }
    if (style == UIUserInterfaceStyleLight) {
        CGFloat secAlpha = CGColorGetAlpha(SGRSecondary().CGColor);
        CGFloat tertAlpha = CGColorGetAlpha(SGRTertiary().CGColor);
        CGFloat lineAlpha = CGColorGetAlpha(SGRHairline().CGColor);
        return (SGRSavedInInk){
            UIColor.blackColor,
            [UIColor colorWithWhite:0 alpha:secAlpha],
            [UIColor colorWithWhite:0 alpha:tertAlpha],
            SGRAccent(),
            [UIColor colorWithWhite:0 alpha:lineAlpha],
        };
    }
    return (SGRSavedInInk){SGRPrimary(), SGRSecondary(), SGRTertiary(), SGRAccent(), SGRHairline()};
}

static NSSet<NSString *> *rowIdentifiers(void) {
    static NSSet<NSString *> *rows;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        rows = [NSSet setWithObjects:@"Playlist.Row.AddToPlaylist", @"Folder.Row.AddToPlaylist", kNewPlaylistRowIdentifier,
                                     @"YourLibrary.Row.AddToPlaylist", nil];
    });
    return rows;
}

// Capped at the default text size: Spotify gives every row and the header a fixed height.
static UIFont *cappedFont(UIFontTextStyle style, UIFontWeight weight) {
    return SGCategoryCappedFont(style, weight, UIContentSizeCategoryLarge);
}

static CGFloat hairlineThickness(UIView *view) {
    return 1 / MAX(view.traitCollection.displayScale, 1);
}

static CGFloat effectivePointSize(UILabel *label) {
    if (label.attributedText.length) {
        UIFont *font = [label.attributedText attribute:NSFontAttributeName atIndex:0 effectiveRange:NULL];
        if (font) return font.pointSize;
    }
    return label.font.pointSize;
}

static BOOL isRowContainerControl(UIView *view) {
    return SGClassNamed(view.class, @"ListRow");
}

// A label in sight under `root`, not one of an embedded button's (header buttons, saved marks).
// Encore.ListRow wraps row content as a UIControl subclass and must be traversed.
static BOOL shownLabel(UIView *view, UIView *root) {
    if (![view isKindOfClass:UILabel.class] || view.hidden || view.alpha < kShownAlpha) return NO;
    UILabel *label = (UILabel *)view;
    if (!label.text.length && !label.attributedText.length) return NO;
    for (UIView *v = view.superview; v && v != root; v = v.superview) {
        if (v.hidden) return NO;
        if ([v isKindOfClass:UIControl.class] && !isRowContainerControl(v)) return NO;
    }
    return YES;
}

static BOOL sg_dressingLabel = NO;

static BOOL isSheetWash(UIView *view) {
    UIColor *bg = view.backgroundColor;
    if (!bg && view.layer.backgroundColor) bg = [UIColor colorWithCGColor:view.layer.backgroundColor];
    if (!bg) return NO;
    UIColor *resolved = [bg resolvedColorWithTraitCollection:view.traitCollection];
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if ([resolved getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat hi = MAX(r, MAX(g, b)), lo = MIN(r, MIN(g, b));
        if (a <= 0 || (hi - lo) > 0.04) return NO;
        return hi <= kWashMaxWhite || a >= 0.99;
    }
    CGFloat w = 1;
    if ([resolved getWhite:&w alpha:&a]) {
        if (a <= 0) return NO;
        return w <= kWashMaxWhite || a >= 0.99;
    }
    return NO;
}

static void applyLabelStyle(UILabel *label, UIFont *font, UIColor *ink) {
    if (!label || !font || !ink || sg_dressingLabel) return;
    sg_dressingLabel = YES;
    BOOL fontChanged = ![label.font isEqual:font];
    NSAttributedString *attributed = label.attributedText;
    if (attributed.length) {
        __block BOOL differs = NO;
        __block BOOL attrFontChanged = NO;
        NSRange full = NSMakeRange(0, attributed.length);
        [attributed enumerateAttributesInRange:full options:0 usingBlock:^(NSDictionary<NSAttributedStringKey, id> *attrs, NSRange range, BOOL *stop) {
            UIFont *runFont = attrs[NSFontAttributeName];
            UIColor *runColor = attrs[NSForegroundColorAttributeName];
            if (![runFont isEqual:font]) {
                differs = YES;
                attrFontChanged = YES;
            }
            if (![runColor isEqual:ink]) differs = YES;
            if (differs && attrFontChanged) *stop = YES;
        }];
        if (differs) {
            NSMutableAttributedString *mapped = [attributed mutableCopy];
            [mapped addAttribute:NSFontAttributeName value:font range:full];
            [mapped addAttribute:NSForegroundColorAttributeName value:ink range:full];
            label.attributedText = mapped;
        }
        if (attrFontChanged) fontChanged = YES;
    }
    if (![label.font isEqual:font]) label.font = font;
    if (![label.textColor isEqual:ink]) label.textColor = ink;
    if (label.numberOfLines == 1 && label.lineBreakMode != NSLineBreakByTruncatingTail) label.lineBreakMode = NSLineBreakByTruncatingTail;
    if (fontChanged) {
        [label invalidateIntrinsicContentSize];
        UIView *parent = label.superview;
        [parent invalidateIntrinsicContentSize];
        if (parent && SGClassIs(parent.class, @"SPTEncoreLabel")) [parent.superview invalidateIntrinsicContentSize];
    }
    sg_dressingLabel = NO;
}

// Updates both plain and attributedText (SPTEncoreLabel paints Encore.Label-internal through attributedText) and
// re-applies if SPTEncoreLabel writes new text after our layout pass.
static void dress(UILabel *label, UIFont *font, UIColor *ink) {
    if (!label || !font || !ink) return;
    SGRSavedInLabelStyle *style = objc_getAssociatedObject(label, &kLabelStyleKey);
    if (!style) {
        style = [SGRSavedInLabelStyle new];
        objc_setAssociatedObject(label, &kLabelStyleKey, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    style.font = font;
    style.ink = ink;
    applyLabelStyle(label, font, ink);
    if (!objc_getAssociatedObject(label, &kLabelObservedKey)) {
        objc_setAssociatedObject(label, &kLabelObservedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        SGRObserveText(label, ^(UILabel *updated) {
            SGRSavedInLabelStyle *kept = objc_getAssociatedObject(updated, &kLabelStyleKey);
            if (kept) applyLabelStyle(updated, kept.font, kept.ink);
        });
    }
}

static UILabel *firstButtonLabel(UIView *button) {
    return (UILabel *)SGFirstView(button, ^BOOL(UIView *v) {
        if (![v isKindOfClass:UILabel.class]) return NO;
        UILabel *l = (UILabel *)v;
        return l.text.length > 0 || l.attributedText.length > 0;
    });
}

static UIColor *contrastInkFor(UIColor *fill) {
    CGFloat r = 0, g = 0, b = 0, a = 1;
    if (![fill getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat w = 0;
        if ([fill getWhite:&w alpha:&a]) r = g = b = w;
    }
    CGFloat luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    return luminance > 0.5 ? UIColor.blackColor : UIColor.whiteColor;
}

static void tintEncoreIcon(UIView *icon, UIColor *ink) {
    if (!icon || !ink) return;
    if (![icon.tintColor isEqual:ink]) icon.tintColor = ink;
    SEL setFg = @selector(setForegroundColor:);
    if ([icon respondsToSelector:setFg]) ((void (*)(id, SEL, id))objc_msgSend)(icon, setFg, ink);
    SEL setActiveFg = @selector(setActiveForegroundColor:);
    if ([icon respondsToSelector:setActiveFg]) ((void (*)(id, SEL, id))objc_msgSend)(icon, setActiveFg, ink);
}

static BOOL isOwnedTopBarView(UIView *view) {
    NSString *identifier = view.accessibilityIdentifier;
    return [identifier isEqualToString:kTopCloseIdentifier] ||
           [identifier isEqualToString:kTopDoneIdentifier] ||
           [identifier isEqualToString:kTopTitleIdentifier];
}

static UIView *artworkIn(UIView *row) {
    Class icon = objc_getClass("SPTEncoreIconView");
    return SGFindRemembered(row, &kArtKey, ^BOOL(UIView *v) {
        if (v.hidden || v.alpha < kShownAlpha) return NO;
        if ([v.accessibilityIdentifier isEqualToString:kArtworkIdentifier]) return YES;
        CGSize side = v.bounds.size;
        return icon && [v isMemberOfClass:UIView.class] && side.width == side.height && side.width >= kBoxSmallestSide &&
               side.width <= kThumbLargestSide && SGRChildOfClass(v, icon);
    });
}

static void applyThumbCorner(UIView *view) {
    if (!view) return;
    CALayer *layer = view.layer;
    if (layer.cornerRadius != SGRRadiusCover) layer.cornerRadius = SGRRadiusCover;
    if (![layer.cornerCurve isEqualToString:kCACornerCurveContinuous]) layer.cornerCurve = kCACornerCurveContinuous;
    if (!view.clipsToBounds) view.clipsToBounds = YES;
}

static void roundArtwork(UIView *art) {
    if (!art) return;
    applyThumbCorner(art);
    if ([art.accessibilityIdentifier isEqualToString:kArtworkIdentifier]) {
        for (UIView *child in art.subviews) {
            if ([child isKindOfClass:UIImageView.class]) applyThumbCorner(child);
        }
    }
}

static void styleNewPlaylistTile(UIView *row, SGRSavedInInk ink, UIUserInterfaceStyle style) {
    Class icon = objc_getClass("SPTEncoreIconView");
    if (!row || !icon) return;
    BOOL legacy = SGBelowiOS26();
    SGForEachView(row, ^(UIView *box) {
        if (![box isMemberOfClass:UIView.class] || !CGSizeEqualToSize(box.bounds.size, CGSizeMake(48, 48)) ||
            !SGRChildOfClass(box, icon)) return;
        if (box.backgroundColor && ![box.backgroundColor isEqual:UIColor.clearColor]) box.backgroundColor = UIColor.clearColor;
        if (box.opaque) box.opaque = NO;
        applyThumbCorner(box);
        if (legacy) SGRGlassFlatBox(box, NO);
        else SGRGlassAddBox(box, &kAddBoxKey, SGRRadiusCover);
        for (UIView *sub in box.subviews) {
            if ([sub isKindOfClass:icon]) {
                tintEncoreIcon(sub, ink.accent);
            } else if (SGIsGlassSurface(sub)) {
                if (sub.overrideUserInterfaceStyle != style) sub.overrideUserInterfaceStyle = style;
            }
        }
    });
}

static void watchSelectionToggle(UIControl *control, UIView *row) {
    if (!control || objc_getAssociatedObject(control, &kToggleObservedKey)) return;
    objc_setAssociatedObject(control, &kToggleObservedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIView *weakRow = row;
    [control addAction:[UIAction actionWithHandler:^(UIAction *action) {
        UIView *r = weakRow;
        if (!r.window) return;
        UIView *container = containerFor(r);
        if (!container) return;
        SGRSavedInStyleContainer(container);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (container.window) SGRSavedInStyleContainer(container);
        });
    }] forControlEvents:UIControlEventTouchUpInside];
}

static void refreshIndicator(UIView *row) {
    UIView *add = SGRFindByIdentifier(row, @"Components.UI.AddToButton", &kAddButtonKey);
    if ([add isKindOfClass:UIButton.class]) {
        watchSelectionToggle((UIButton *)add, row);
        SGRPlainCheckRefreshButton((UIButton *)add);
    } else if (add) {
        [add setNeedsLayout];
        [add layoutIfNeeded];
    }
    UIView *curation = SGRFindByIdentifier(row, @"Components.UI.CurationButton", &kCurationButtonKey);
    if (curation) {
        if ([curation isKindOfClass:UIControl.class]) watchSelectionToggle((UIControl *)curation, row);
        Class iconClass = objc_getClass("SPTEncoreIconView");
        UIView *icon = iconClass ? SGFindRemembered(curation, &kCurationIconKey, ^BOOL(UIView *v) {
            return [v isKindOfClass:iconClass];
        }) : nil;
        if (icon) {
            [icon setNeedsLayout];
            [icon layoutIfNeeded];
        }
    }
}

// The row's title, for the hairline to start at.
static UILabel *styleRow(UIView *row, SGRSavedInInk ink, UIUserInterfaceStyle style) {
    BOOL isNewPlaylist = [row.accessibilityIdentifier isEqualToString:kNewPlaylistRowIdentifier];
    roundArtwork(artworkIn(row));
    if (isNewPlaylist) styleNewPlaylistTile(row, ink, style);
    refreshIndicator(row);
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    SGForEachView(row, ^(UIView *v) { if (shownLabel(v, row)) [labels addObject:(UILabel *)v]; });
    [labels sortUsingComparator:^NSComparisonResult(UILabel *a, UILabel *b) {
        CGFloat top = CGRectGetMinY([a convertRect:a.bounds toView:row]), other = CGRectGetMinY([b convertRect:b.bounds toView:row]);
        return top < other ? NSOrderedAscending : top > other ? NSOrderedDescending : NSOrderedSame;
    }];
    UILabel *eyebrow = nil, *title = labels.firstObject, *subtitle = nil;
    if (labels.count >= 3) {
        eyebrow = labels[0];
        title = labels[1];
        subtitle = labels[2];
    } else if (labels.count == 2) {
        if (effectivePointSize(labels[0]) < effectivePointSize(labels[1]) * kEyebrowShare) {
            eyebrow = labels[0];
            title = labels[1];
        } else subtitle = labels[1];
    }
    dress(eyebrow, cappedFont(UIFontTextStyleCaption1, UIFontWeightSemibold), ink.secondary);
    dress(title, cappedFont(UIFontTextStyleBody, UIFontWeightRegular), isNewPlaylist ? ink.accent : ink.primary);
    dress(subtitle, cappedFont(UIFontTextStyleFootnote, UIFontWeightRegular), ink.secondary);
    return title;
}

// CGRectNull hides the line.
static void placeLine(UIView *host, const void *key, CGRect frame, UIColor *ink) {
    CALayer *line = objc_getAssociatedObject(host, key);
    BOOL shown = !CGRectIsEmpty(frame);
    if (!line && !shown) return;
    if (!line) {
        line = [CALayer layer];
        line.zPosition = 1;
        objc_setAssociatedObject(host, key, line, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (line.superlayer != host.layer) [host.layer addSublayer:line];
    if (line.hidden == shown) line.hidden = !shown;
    if (shown) {
        if (!CGRectEqualToRect(line.frame, frame)) line.frame = frame;
        if (!CGColorEqualToColor(line.backgroundColor, ink.CGColor)) line.backgroundColor = ink.CGColor;
    }
    [CATransaction commit];
}

// From the title's leading edge to the trailing margin, mirrored right to left.
static CGRect rowLineFrame(UITableViewCell *cell, UILabel *title, CGFloat thickness) {
    if (!title) return CGRectNull;
    CGRect text = [title convertRect:title.bounds toView:cell];
    BOOL rtl = SGRRightToLeft(cell);
    CGFloat start = rtl ? SGRSideMargin : CGRectGetMinX(text);
    CGFloat end = rtl ? CGRectGetMaxX(text) : cell.bounds.size.width - SGRSideMargin;
    if (end <= start) return CGRectNull;
    return CGRectMake(start, cell.bounds.size.height - thickness, end - start, thickness);
}

// Spotify's full-width line between the sections gives way to a hairline across the margins. The search bar's header
// holds controls and is left alone.
static void styleDividers(UITableView *list, SGRSavedInInk ink, CGFloat thickness) {
    CGFloat width = list.bounds.size.width;
    for (UIView *header in list.subviews) {
        if ([header isKindOfClass:UITableViewCell.class]) continue;
        [header layoutIfNeeded];
        if (header.bounds.size.width >= width * kWashWidthShare && isSheetWash(header)) {
            header.backgroundColor = UIColor.clearColor;
            header.opaque = NO;
        }
        BOOL controls = SGFirstView(header, ^BOOL(UIView *v) { return [v isKindOfClass:UIControl.class]; }) != nil;
        UIView *line = controls ? nil : SGFindRemembered(header, &kDividerKey, ^BOOL(UIView *v) {
            CGSize size = v.bounds.size;
            return v != header && !v.subviews.count && size.height > 0 && size.height <= kDividerThickest &&
                   size.width >= width * kDividerShare && v.backgroundColor && CGColorGetAlpha(v.backgroundColor.CGColor) > 0;
        });
        CGRect frame = CGRectNull;
        if (line) {
            SGRVanish(line);
            CGFloat y = CGRectGetMidY([line convertRect:line.bounds toView:header]) - thickness / 2;
            frame = CGRectMake(SGRSideMargin, y, MAX(0, header.bounds.size.width - 2 * SGRSideMargin), thickness);
        }
        placeLine(header, &kDividerLineKey, frame, ink.hairline);
    }
}

static void styleCellInList(UITableViewCell *cell, UITableView *list, SGRSavedInInk ink, UIUserInterfaceStyle style, CGFloat thickness) {
    SGRClearCellPaint(cell);
    NSSet<NSString *> *rows = rowIdentifiers();
    UIView *row = SGFindRemembered(cell, &kRowKey, ^BOOL(UIView *v) {
        NSString *identifier = v.accessibilityIdentifier;
        return identifier && [rows containsObject:identifier];
    });
    UILabel *title = row ? styleRow(row, ink, style) : nil;
    NSIndexPath *path = [list indexPathForCell:cell];
    BOOL between = path && path.row + 1 < [list numberOfRowsInSection:path.section];
    placeLine(cell, &kRowLineKey, between ? rowLineFrame(cell, title, thickness) : CGRectNull, ink.hairline);
}

static void clearSheetWashes(UIView *view, UIView *stopAt, CGFloat sheetWidth) {
    if (!view || view == stopAt || sheetWidth <= 0 || SGIsGlassSurface(view) ||
        SGClassIs(view.class, @"SGRSurfacePlate") || [view isKindOfClass:UIControl.class] ||
        [view isKindOfClass:UIImageView.class] || [view isKindOfClass:UITableViewCell.class] ||
        [view.accessibilityIdentifier isEqualToString:kArtworkIdentifier] || SGKeepsColor(view) ||
        isOwnedTopBarView(view)) return;
    if (view.bounds.size.width >= sheetWidth * kWashWidthShare && isSheetWash(view)) {
        view.backgroundColor = UIColor.clearColor;
        view.opaque = NO;
    }
    for (UIView *child in view.subviews) clearSheetWashes(child, stopAt, sheetWidth);
}

static NSString *rowIdentityForCell(UITableViewCell *cell) {
    NSMutableString *joined = [NSMutableString string];
    SGForEachView(cell.contentView, ^(UIView *v) {
        if (!shownLabel(v, cell.contentView)) return;
        UILabel *label = (UILabel *)v;
        NSString *text = label.text.length ? label.text : label.attributedText.string;
        if (text.length) {
            if (joined.length) [joined appendString:@"\n"];
            [joined appendString:text];
        }
    });
    return joined;
}

static BOOL readCellSelection(UITableViewCell *cell, BOOL *savedOut) {
    UIView *add = SGRFindByIdentifier(cell, @"Components.UI.AddToButton", &kAddButtonKey);
    if ([add isKindOfClass:UIButton.class] && !add.hidden) {
        *savedOut = ((UIButton *)add).isSelected;
        return YES;
    }
    UIView *curation = SGRFindByIdentifier(cell, @"Components.UI.CurationButton", &kCurationButtonKey);
    if (curation && !curation.hidden) {
        UIView *savedMark = SGFirstView(curation, ^BOOL(UIView *v) {
            return [v.accessibilityIdentifier isEqualToString:SGRPlainCheckIdentifier] && !v.hidden && v.alpha > kShownAlpha;
        });
        *savedOut = savedMark != nil;
        return YES;
    }
    return NO;
}

static BOOL selectionActiveIn(SGRSavedInTopBar *bar, UITableView *list) {
    if (!bar || !list) return NO;
    NSMutableDictionary<NSIndexPath *, SGRSavedInRowState *> *states = bar.rowStates;
    NSInteger sections = list.numberOfSections;
    for (NSIndexPath *path in [states allKeys]) {
        if (path.section < 0 || path.section >= sections ||
            path.row < 0 || path.row >= [list numberOfRowsInSection:path.section]) {
            [states removeObjectForKey:path];
        }
    }
    for (UITableViewCell *cell in list.visibleCells) {
        NSIndexPath *path = [list indexPathForCell:cell];
        if (!path) continue;
        BOOL saved = NO;
        if (!readCellSelection(cell, &saved)) {
            [states removeObjectForKey:path];
            continue;
        }
        NSString *identity = rowIdentityForCell(cell);
        SGRSavedInRowState *entry = states[path];
        if (!entry || (identity.length && entry.identity.length && ![entry.identity isEqualToString:identity])) {
            entry = [SGRSavedInRowState new];
            entry.identity = identity;
            entry.initialSaved = saved;
            entry.currentSaved = saved;
            states[path] = entry;
        } else {
            if (!entry.identity.length && identity.length) entry.identity = identity;
            entry.currentSaved = saved;
        }
    }
    for (SGRSavedInRowState *entry in states.allValues) {
        if (entry.currentSaved || entry.currentSaved != entry.initialSaved) return YES;
    }
    return NO;
}

static void styleCircleGlass(UIButton *button, const void *glassKey, BOOL accentTinted,
                             SGRSavedInInk ink, UIUserInterfaceStyle style, SGRThemePalette *palette) {
    UIView *shape = SGRGlassInside(button, glassKey, SGRGlassCircleSize);
    if (!shape) return;
    if (shape.overrideUserInterfaceStyle != style) shape.overrideUserInterfaceStyle = style;
    BOOL solid = SGRReduceTransparency() || SGOptimizedModeActive();
    BOOL legacy = SGBelowiOS26();
    BOOL solidShape = solid || ![shape isKindOfClass:UIVisualEffectView.class];
    SGRSavedInGlassState *state = objc_getAssociatedObject(shape, &kCircleStateKey);
    BOOL effectMissing = !solidShape && [shape isKindOfClass:UIVisualEffectView.class] && ((UIVisualEffectView *)shape).effect == nil;
    BOOL changed = !state || state.solid != solid || state.accent != accentTinted || state.legacy != legacy ||
                   state.style != style || state.palette != palette || effectMissing ||
                   (accentTinted && ![state.accentColor isEqual:ink.accent]);
    if (changed) {
        if (!state) {
            state = [SGRSavedInGlassState new];
            objc_setAssociatedObject(shape, &kCircleStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        state.solid = solid;
        state.accent = accentTinted;
        state.legacy = legacy;
        state.style = style;
        state.accentColor = ink.accent;
        state.palette = palette;
    }
    if (solidShape) {
        if ([shape isKindOfClass:UIVisualEffectView.class]) {
            UIVisualEffectView *ev = (UIVisualEffectView *)shape;
            if (ev.effect) ev.effect = nil;
            if (ev.contentView.backgroundColor && ![ev.contentView.backgroundColor isEqual:UIColor.clearColor]) {
                ev.contentView.backgroundColor = UIColor.clearColor;
            }
        }
        // SGRGlassInside rewrites solid shapes to SGRSolidGlassFill() on every call; always re-assert the intended fill.
        UIColor *fill = accentTinted ? ink.accent
                      : palette ? (palette.card ?: palette.glass)
                      : (style == UIUserInterfaceStyleLight ? [UIColor colorWithWhite:0 alpha:0.08] : SGRSolidGlassFill());
        if (![shape.backgroundColor isEqual:fill]) shape.backgroundColor = fill;
        if (shape.layer.cornerRadius != SGRGlassCircleSize / 2) shape.layer.cornerRadius = SGRGlassCircleSize / 2;
        if (![shape.layer.cornerCurve isEqualToString:kCACornerCurveContinuous]) shape.layer.cornerCurve = kCACornerCurveContinuous;
        if (!shape.clipsToBounds) shape.clipsToBounds = YES;
    } else if (changed) {
        UIVisualEffectView *ev = (UIVisualEffectView *)shape;
        ev.backgroundColor = UIColor.clearColor;
        if (!legacy) {
            UIVisualEffect *fx = SGRGlassEffect();
            BOOL isNativeGlass = NO;
            if (@available(iOS 26.0, *)) {
                if ([fx isKindOfClass:UIGlassEffect.class]) {
                    isNativeGlass = YES;
                    UIGlassEffect *glass = (UIGlassEffect *)fx;
                    if (accentTinted) {
                        glass.tintColor = [ink.accent colorWithAlphaComponent:kAccentGlassTintAlpha];
                    } else if (palette && palette.glass) {
                        glass.tintColor = [palette.glass colorWithAlphaComponent:style == UIUserInterfaceStyleLight ? 0.40 : 0.30];
                    }
                }
            }
            if (isNativeGlass) {
                ev.effect = fx;
                ev.contentView.backgroundColor = UIColor.clearColor;
                SGShapeGlass(ev, SGRGlassCircleSize / 2, YES);
            } else {
                ev.effect = fx ?: [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                                   ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                ev.contentView.backgroundColor = accentTinted ? [ink.accent colorWithAlphaComponent:kAccentBlurTintAlpha]
                                               : (palette.glass ? [palette.glass colorWithAlphaComponent:0.45] : UIColor.clearColor);
                SGShapeGlass(ev, SGRGlassCircleSize / 2, YES);
            }
        } else {
            if (accentTinted) {
                ev.effect = [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                             ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                ev.contentView.backgroundColor = [ink.accent colorWithAlphaComponent:kAccentBlurTintAlpha];
            } else if (palette) {
                SGRThemeGlass(ev, palette);
            } else {
                ev.effect = [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                             ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                ev.contentView.backgroundColor = UIColor.clearColor;
            }
            ev.layer.cornerRadius = SGRGlassCircleSize / 2;
            ev.layer.cornerCurve = kCACornerCurveContinuous;
            ev.clipsToBounds = YES;
        }
    }
    UIColor *glyphInk = accentTinted ? contrastInkFor(ink.accent) : ink.primary;
    if (![button.tintColor isEqual:glyphInk]) button.tintColor = glyphInk;
}

static void styleSearchPill(UIView *pill, SGRSavedInInk ink, UIUserInterfaceStyle style, SGRThemePalette *palette) {
    if (!pill || CGRectIsEmpty(pill.bounds)) return;
    if (pill.backgroundColor && ![pill.backgroundColor isEqual:UIColor.clearColor]) pill.backgroundColor = UIColor.clearColor;
    if (pill.opaque) pill.opaque = NO;
    if (pill.overrideUserInterfaceStyle != style) pill.overrideUserInterfaceStyle = style;

    if ([pill isKindOfClass:UITextField.class]) {
        UITextField *field = (UITextField *)pill;
        if (field.borderStyle != UITextBorderStyleNone) field.borderStyle = UITextBorderStyleNone;
        if (![field.textColor isEqual:ink.primary]) field.textColor = ink.primary;
        if (![field.tintColor isEqual:ink.accent]) field.tintColor = ink.accent;
        UIKeyboardAppearance wantKb = style == UIUserInterfaceStyleLight ? UIKeyboardAppearanceLight : UIKeyboardAppearanceDark;
        if (field.keyboardAppearance != wantKb) field.keyboardAppearance = wantKb;
        NSString *placeholderText = field.attributedPlaceholder.string ?: field.placeholder;
        if (placeholderText.length) {
            UIColor *currentColor = field.attributedPlaceholder.length
                ? [field.attributedPlaceholder attribute:NSForegroundColorAttributeName atIndex:0 effectiveRange:NULL] : nil;
            if (![currentColor isEqual:ink.secondary]) {
                field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:placeholderText
                                                                              attributes:@{NSForegroundColorAttributeName: ink.secondary}];
            }
        }
        for (UIView *sub in field.subviews) {
            if (SGClassNamed(sub.class, @"SearchFieldBackgroundView")) {
                sub.hidden = YES;
                sub.alpha = 0;
            }
        }
    }

    UIVisualEffectView *glass = objc_getAssociatedObject(pill, &kSearchGlassKey);
    if (!glass) {
        glass = [[UIVisualEffectView alloc] initWithFrame:pill.bounds];
        glass.accessibilityIdentifier = kSearchGlassIdentifier;
        glass.userInteractionEnabled = NO;
        glass.accessibilityElementsHidden = YES;
        glass.layer.zPosition = -1;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(pill, &kSearchGlassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (glass.superview != pill || pill.subviews.firstObject != glass) [pill insertSubview:glass atIndex:0];
    if (!CGRectEqualToRect(glass.frame, pill.bounds)) glass.frame = pill.bounds;
    CGFloat height = CGRectGetHeight(pill.bounds);
    CGFloat radius = height > 0 ? MIN(height / 2, kSearchMaxRadius) : kSearchMaxRadius;
    SGShapeGlass(glass, radius, height > 0 && height <= 44);
    if (glass.overrideUserInterfaceStyle != style) glass.overrideUserInterfaceStyle = style;

    BOOL solid = SGRReduceTransparency() || SGOptimizedModeActive();
    BOOL legacy = SGBelowiOS26();
    SGRSavedInGlassState *state = objc_getAssociatedObject(glass, &kCircleStateKey);
    BOOL changed = !state || state.solid != solid || state.legacy != legacy || state.style != style || state.palette != palette;
    if (changed) {
        if (!state) {
            state = [SGRSavedInGlassState new];
            objc_setAssociatedObject(glass, &kCircleStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        state.solid = solid;
        state.legacy = legacy;
        state.style = style;
        state.palette = palette;
        if (solid) {
            glass.effect = nil;
            glass.backgroundColor = palette ? (palette.card ?: palette.glass)
                                  : (style == UIUserInterfaceStyleLight ? [UIColor colorWithWhite:0.88 alpha:1] : [UIColor colorWithWhite:0.20 alpha:1]);
            glass.contentView.backgroundColor = UIColor.clearColor;
        } else if (!legacy) {
            UIVisualEffect *fx = SGRGlassEffect();
            BOOL isNativeGlass = NO;
            if (@available(iOS 26.0, *)) {
                if ([fx isKindOfClass:UIGlassEffect.class]) {
                    isNativeGlass = YES;
                    UIGlassEffect *g = (UIGlassEffect *)fx;
                    g.interactive = NO;
                    if (palette && palette.glass) g.tintColor = [palette.glass colorWithAlphaComponent:0.35];
                }
            }
            glass.backgroundColor = UIColor.clearColor;
            if (isNativeGlass) {
                glass.effect = fx;
                glass.contentView.backgroundColor = UIColor.clearColor;
            } else {
                glass.effect = fx ?: [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                                      ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                glass.contentView.backgroundColor = palette.glass ? [palette.glass colorWithAlphaComponent:0.40]
                                                  : [UIColor colorWithWhite:style == UIUserInterfaceStyleLight ? 0 : 1 alpha:0.06];
            }
        } else {
            glass.backgroundColor = UIColor.clearColor;
            glass.effect = [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                            ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
            glass.contentView.backgroundColor = palette.glass ? [palette.glass colorWithAlphaComponent:0.45]
                                              : [UIColor colorWithWhite:style == UIUserInterfaceStyleLight ? 0 : 1 alpha:0.08];
        }
    }

    if (![pill isKindOfClass:UITextField.class]) {
        Class iconClass = objc_getClass("SPTEncoreIconView");
        SGForEachView(pill, ^(UIView *v) {
            if (v == pill || v == glass || [v isDescendantOfView:glass]) return;
            if ([v isKindOfClass:UILabel.class]) {
                dress((UILabel *)v, cappedFont(UIFontTextStyleBody, UIFontWeightRegular), ink.secondary);
            } else if ((iconClass && [v isKindOfClass:iconClass]) || [v isKindOfClass:UIImageView.class]) {
                tintEncoreIcon(v, ink.secondary);
            }
        });
    }
}

static void styleSearchBars(UIView *root, SGRSavedInInk ink, UIUserInterfaceStyle style, SGRThemePalette *palette) {
    if (!root) return;
    SGForEachView(root, ^(UIView *v) {
        if (v.hidden || v.alpha < kShownAlpha) return;
        if ([v.accessibilityIdentifier isEqualToString:kSearchFieldIdentifier]) {
            styleSearchPill(v, ink, style, palette);
        } else if ([v isKindOfClass:UISearchBar.class]) {
            UISearchBar *bar = (UISearchBar *)v;
            bar.backgroundColor = UIColor.clearColor;
            bar.barTintColor = UIColor.clearColor;
            if (!bar.backgroundImage) bar.backgroundImage = [UIImage new];
            bar.searchBarStyle = UISearchBarStyleMinimal;
            bar.overrideUserInterfaceStyle = style;
            styleSearchPill(bar.searchTextField, ink, style, palette);
        } else if ([v isKindOfClass:UITextField.class]) {
            for (UIView *p = v.superview; p && p != root; p = p.superview) {
                if ([p isKindOfClass:UISearchBar.class] || [p.accessibilityIdentifier isEqualToString:kSearchFieldIdentifier]) return;
            }
            styleSearchPill(v, ink, style, palette);
        }
    });
}

static BOOL sg_hidingDoneHost = NO;

static void keepDoneHostHidden(UIView *doneHost) {
    if (!doneHost || sg_hidingDoneHost) return;
    sg_hidingDoneHost = YES;
    if (doneHost.backgroundColor && ![doneHost.backgroundColor isEqual:UIColor.clearColor]) doneHost.backgroundColor = UIColor.clearColor;
    if (doneHost.opaque) doneHost.opaque = NO;
    if ([doneHost.layer isKindOfClass:CAGradientLayer.class]) {
        CAGradientLayer *gradient = (CAGradientLayer *)doneHost.layer;
        if (gradient.colors.count) gradient.colors = nil;
    }
    for (CALayer *layer in doneHost.layer.sublayers) {
        if ([layer isKindOfClass:CAGradientLayer.class] && !layer.hidden) layer.hidden = YES;
    }
    // Suppress holds alpha=0 across Spotify's Swift setAlpha: mutations on row toggles; ConcealView masks the layer.
    SGRSuppress(doneHost);
    SGRConcealView(doneHost);
    if (![doneHost.superview isKindOfClass:UIStackView.class] && !doneHost.hidden) doneHost.hidden = YES;
    sg_hidingDoneHost = NO;
}

static UIControl *hideDoneButtonView(UIView *sheet, UITableView *list) {
    Class doneCls = atpDoneViewClass();
    UIView *doneHost = SGFindRemembered(sheet, &kDoneHostKey, ^BOOL(UIView *v) {
        return (doneCls && [v isKindOfClass:doneCls]) || SGClassEndsWith(v.class, @"ATPDoneButtonView");
    });
    UIView *doneView = SGRFindByIdentifier(doneHost ?: sheet, kDoneButtonIdentifier, &kDoneButtonKey);
    UIControl *doneControl = [doneView isKindOfClass:UIControl.class] ? (UIControl *)doneView : SGFirstControlIn(doneView);
    if (doneHost) {
        keepDoneHostHidden(doneHost);
        if (!objc_getAssociatedObject(doneHost, &kDoneObservedKey)) {
            objc_setAssociatedObject(doneHost, &kDoneObservedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak UIView *weakHost = doneHost;
            SGRObserveVisibility(doneHost, ^{
                UIView *host = weakHost;
                if (host && (host.alpha > 0 || !host.hidden || host.userInteractionEnabled || !host.layer.hidden)) {
                    keepDoneHostHidden(host);
                }
            });
        }
        if (list) {
            UIEdgeInsets insets = list.contentInset;
            if (insets.bottom > SGRSideMargin) {
                insets.bottom = SGRSideMargin;
                list.contentInset = insets;
            }
            UIEdgeInsets scrollInsets = list.verticalScrollIndicatorInsets;
            if (scrollInsets.bottom > 0) {
                scrollInsets.bottom = 0;
                list.verticalScrollIndicatorInsets = scrollInsets;
            }
            UIView *footer = list.tableFooterView;
            if (footer && !footer.subviews.count && CGRectGetHeight(footer.frame) > SGRSideMargin) {
                CGRect footerFrame = footer.frame;
                footerFrame.size.height = SGRSideMargin;
                footer.frame = footerFrame;
                list.tableFooterView = footer;
            }
            CGFloat sheetHeight = CGRectGetHeight(sheet.bounds);
            if (sheetHeight > 0 && CGRectGetMinY(doneHost.frame) >= CGRectGetMaxY(list.frame) - 2 &&
                CGRectGetMaxY(list.frame) < sheetHeight - 1) {
                CGRect listFrame = list.frame;
                listFrame.size.height = MAX(0, sheetHeight - CGRectGetMinY(listFrame));
                list.frame = listFrame;
            }
        }
    }
    return doneControl;
}

static SGRSavedInTopBar *topBarFor(UIView *container) {
    SGRSavedInTopBar *bar = objc_getAssociatedObject(container, &kTopBarKey);
    if (bar) return bar;
    bar = [SGRSavedInTopBar new];
    bar.container = container;

    UIImageSymbolConfiguration *closeConfig = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    close.accessibilityIdentifier = kTopCloseIdentifier;
    close.accessibilityTraits = UIAccessibilityTraitButton;
    [close setImage:[[UIImage systemImageNamed:@"xmark" withConfiguration:closeConfig] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]
           forState:UIControlStateNormal];
    [close addTarget:bar action:@selector(closeTapped:) forControlEvents:UIControlEventTouchUpInside];
    bar.closeButton = close;

    UIImageSymbolConfiguration *doneConfig = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightBold];
    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    done.accessibilityIdentifier = kTopDoneIdentifier;
    done.accessibilityTraits = UIAccessibilityTraitButton;
    [done setImage:[[UIImage systemImageNamed:@"checkmark" withConfiguration:doneConfig] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]
          forState:UIControlStateNormal];
    [done addTarget:bar action:@selector(doneTapped:) forControlEvents:UIControlEventTouchUpInside];
    bar.doneButton = done;

    UILabel *title = [UILabel new];
    title.accessibilityIdentifier = kTopTitleIdentifier;
    title.textAlignment = NSTextAlignmentCenter;
    title.numberOfLines = 1;
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    title.adjustsFontSizeToFitWidth = YES;
    title.minimumScaleFactor = 0.8;
    title.userInteractionEnabled = NO;
    title.isAccessibilityElement = YES;
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    bar.titleLabel = title;

    objc_setAssociatedObject(container, &kTopBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return bar;
}

static UILabel *headerTitleSourceIn(UIView *header) {
    if (!header) return nil;
    UILabel *remembered = objc_getAssociatedObject(header, &kHeaderTitleSourceKey);
    if (remembered && [remembered isDescendantOfView:header]) return remembered;
    UILabel *found = (UILabel *)SGFirstView(header, ^BOOL(UIView *v) { return shownLabel(v, header); });
    if (found) objc_setAssociatedObject(header, &kHeaderTitleSourceKey, found, OBJC_ASSOCIATION_ASSIGN);
    return found;
}

static NSString *accessibilityLabelFrom(UIView *source, NSString *fallback) {
    NSString *explicit = source.accessibilityLabel;
    if (explicit.length) return explicit;
    NSString *text = SGRFirstLabelText(source);
    return text.length ? text : fallback;
}

static void syncTopBarState(UIView *container, UIView *mainView, UITableView *list,
                            SGRSavedInInk ink, UIUserInterfaceStyle style, SGRThemePalette *palette) {
    SGRSavedInTopBar *bar = container ? objc_getAssociatedObject(container, &kTopBarKey) : nil;
    if (!bar) return;

    UIView *header = mainView ? SGRFindByIdentifier(mainView, kHeaderIdentifier, &kHeaderKey) : nil;
    UILabel *sourceTitle = headerTitleSourceIn(header);
    if (sourceTitle) {
        bar.titleSource = sourceTitle;
        NSString *liveText = sourceTitle.text.length ? sourceTitle.text : sourceTitle.attributedText.string;
        if (liveText.length && ![bar.titleLabel.text isEqualToString:liveText]) bar.titleLabel.text = liveText;
        if (!objc_getAssociatedObject(sourceTitle, &kHeaderTitleSyncedKey)) {
            objc_setAssociatedObject(sourceTitle, &kHeaderTitleSyncedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak SGRSavedInTopBar *weakBar = bar;
            SGRObserveText(sourceTitle, ^(UILabel *updated) {
                SGRSavedInTopBar *strongBar = weakBar;
                if (!strongBar) return;
                NSString *next = updated.text.length ? updated.text : updated.attributedText.string;
                if (next.length && ![strongBar.titleLabel.text isEqualToString:next]) strongBar.titleLabel.text = next;
                SGRVanish(updated);
                if (updated.superview && SGClassIs(updated.superview.class, @"SPTEncoreLabel")) SGRVanish(updated.superview);
            });
        }
        SGRVanish(sourceTitle);
        if (sourceTitle.superview && SGClassIs(sourceTitle.superview.class, @"SPTEncoreLabel")) SGRVanish(sourceTitle.superview);
    }

    UIFont *titleFont = cappedFont(UIFontTextStyleHeadline, UIFontWeightBold);
    if (![bar.titleLabel.font isEqual:titleFont]) bar.titleLabel.font = titleFont;
    if (![bar.titleLabel.textColor isEqual:ink.primary]) bar.titleLabel.textColor = ink.primary;
    bar.titleLabel.hidden = bar.titleLabel.text.length == 0;

    NSString *closeLabel = accessibilityLabelFrom(bar.cancelSource, SGL(@"common.close", @"Close"));
    if (![bar.closeButton.accessibilityLabel isEqualToString:closeLabel]) bar.closeButton.accessibilityLabel = closeLabel;

    UIControl *primaryDone = bar.doneBottomSource ?: bar.doneTopSource;
    NSString *doneLabel = accessibilityLabelFrom(bar.doneBottomSource ?: bar.doneTopSource, SGL(@"common.done", @"Done"));
    if (![bar.doneButton.accessibilityLabel isEqualToString:doneLabel]) bar.doneButton.accessibilityLabel = doneLabel;

    BOOL doneEnabled = !primaryDone || SGRSourceEnabled(primaryDone);
    BOOL doneActive = doneEnabled && selectionActiveIn(bar, list);
    bar.doneButton.enabled = doneEnabled;
    bar.doneButton.alpha = doneEnabled ? 1.0 : 0.5;

    styleCircleGlass(bar.closeButton, &kTopCloseGlassKey, NO, ink, style, palette);
    styleCircleGlass(bar.doneButton, &kTopDoneGlassKey, doneActive, ink, style, palette);
}

static void styleTopBar(UIView *container, UIView *mainView, UITableView *list, UIControl *doneBottom,
                        SGRSavedInInk ink, UIUserInterfaceStyle style, SGRThemePalette *palette, BOOL syncState) {
    CGFloat width = CGRectGetWidth(container.bounds);
    if (width <= 0) return;
    SGRSavedInTopBar *bar = topBarFor(container);
    if (doneBottom) bar.doneBottomSource = doneBottom;

    CGFloat mid = width * 0.5;
    BOOL rtl = SGRRightToLeft(container);
    for (UIView *child in container.subviews) {
        if (child == mainView || (mainView && [child isDescendantOfView:mainView]) || isOwnedTopBarView(child) ||
            SGIsGlassSurface(child) || SGClassIs(child.class, @"SGRSurfacePlate")) continue;
        SGForEachView(child, ^(UIView *v) {
            if (![v isKindOfClass:UIControl.class]) return;
            UIControl *control = (UIControl *)v;
            NSString *identifier = control.accessibilityIdentifier;
            if ([identifier isEqualToString:kTopNewPlaylistIdentifier]) {
                bar.topNewPlaylistSource = control;
            } else if ([identifier isEqualToString:@"Encore.Button.Tertiary"] || SGClassEndsWith(control.class, @"8Tertiary")) {
                CGFloat centerX = CGRectGetMidX([control convertRect:control.bounds toView:container]);
                BOOL leading = rtl ? centerX >= mid : centerX < mid;
                if (leading) bar.cancelSource = control;
                else bar.doneTopSource = control;
            }
        });
    }

    if (bar.cancelSource) SGRVanish(bar.cancelSource);
    if (bar.doneTopSource) SGRVanish(bar.doneTopSource);

    UIView *headerNew = mainView ? SGRFindByIdentifier(mainView, kHeaderNewPlaylistIdentifier, &kHeaderNewPlaylistKey) : nil;
    UIView *rowNew = mainView ? SGRFindByIdentifier(mainView, kNewPlaylistRowIdentifier, &kNewRowKey) : nil;
    BOOL hasInnerNewPlaylist = (headerNew && !headerNew.hidden && headerNew.alpha >= kShownAlpha) ||
                               (rowNew && !rowNew.hidden && rowNew.alpha >= kShownAlpha);
    CGFloat topBarY = kTopBarDefaultY;
    UIView *ref = bar.cancelSource ?: bar.topNewPlaylistSource;
    if (ref && !CGRectIsEmpty(ref.frame)) {
        CGFloat refMidY = CGRectGetMidY([ref convertRect:ref.bounds toView:container]);
        if (refMidY >= 22 && refMidY <= 52) topBarY = MAX(12, round(refMidY - SGRGlassCircleSize / 2));
    }
    UIView *header = mainView ? SGRFindByIdentifier(mainView, kHeaderIdentifier, &kHeaderKey) : nil;
    if (header && !CGRectIsEmpty(header.frame)) {
        CGFloat headerTopInContainer = CGRectGetMinY([header convertRect:header.bounds toView:container]);
        if (headerTopInContainer >= SGRGlassCircleSize + 8 && topBarY + SGRGlassCircleSize > headerTopInContainer - 4) {
            topBarY = MAX(8, headerTopInContainer - SGRGlassCircleSize - 4);
        }
    }

    if (bar.topNewPlaylistSource) {
        if (hasInnerNewPlaylist) {
            SGRVanish(bar.topNewPlaylistSource);
        } else {
            bar.topNewPlaylistSource.alpha = 1;
            bar.topNewPlaylistSource.userInteractionEnabled = YES;
            bar.topNewPlaylistSource.accessibilityElementsHidden = NO;
            dress(firstButtonLabel(bar.topNewPlaylistSource), cappedFont(UIFontTextStyleSubheadline, UIFontWeightSemibold), ink.accent);
            if (![bar.topNewPlaylistSource.tintColor isEqual:ink.accent]) bar.topNewPlaylistSource.tintColor = ink.accent;
            CGRect f = bar.topNewPlaylistSource.frame;
            if (!CGRectIsEmpty(f)) {
                CGFloat clearX = rtl ? (SGRSideMargin + SGRGlassCircleSize + 8)
                                     : (width - SGRSideMargin - SGRGlassCircleSize - 8 - CGRectGetWidth(f));
                f.origin.x = clearX;
                f.origin.y = round(topBarY + (SGRGlassCircleSize - CGRectGetHeight(f)) / 2);
                if (!CGRectEqualToRect(bar.topNewPlaylistSource.frame, f)) bar.topNewPlaylistSource.frame = f;
            }
        }
    }

    for (UIView *owned in @[bar.titleLabel, bar.closeButton, bar.doneButton]) {
        if (owned.superview != container) [container addSubview:owned];
        else [container bringSubviewToFront:owned];
    }

    CGRect closeFrame = CGRectMake(rtl ? width - SGRSideMargin - SGRGlassCircleSize : SGRSideMargin,
                                   topBarY, SGRGlassCircleSize, SGRGlassCircleSize);
    CGRect doneFrame = CGRectMake(rtl ? SGRSideMargin : width - SGRSideMargin - SGRGlassCircleSize,
                                  topBarY, SGRGlassCircleSize, SGRGlassCircleSize);
    CGFloat titleInset = SGRSideMargin + SGRGlassCircleSize + kTopBarTitleGap;
    CGRect titleFrame = CGRectMake(titleInset, topBarY, MAX(0, width - 2 * titleInset), SGRGlassCircleSize);
    if (!CGRectEqualToRect(bar.closeButton.frame, closeFrame)) bar.closeButton.frame = closeFrame;
    if (!CGRectEqualToRect(bar.doneButton.frame, doneFrame)) bar.doneButton.frame = doneFrame;
    if (!CGRectEqualToRect(bar.titleLabel.frame, titleFrame)) bar.titleLabel.frame = titleFrame;

    if (syncState) syncTopBarState(container, mainView, list, ink, style, palette);
}

static void applyModernSheetSurface(UIView *surfaceRoot, UIUserInterfaceStyle style, SGRThemePalette *palette) {
    if (!surfaceRoot || CGRectIsEmpty(surfaceRoot.bounds)) return;
    CGFloat radius = surfaceRoot.layer.cornerRadius > 0 ? surfaceRoot.layer.cornerRadius : kDefaultSheetRadius;
    if (surfaceRoot.layer.cornerRadius != radius) surfaceRoot.layer.cornerRadius = radius;
    if (![surfaceRoot.layer.cornerCurve isEqualToString:kCACornerCurveContinuous]) surfaceRoot.layer.cornerCurve = kCACornerCurveContinuous;
    CACornerMask topCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    if (surfaceRoot.layer.maskedCorners != topCorners) surfaceRoot.layer.maskedCorners = topCorners;
    if (!surfaceRoot.clipsToBounds) surfaceRoot.clipsToBounds = YES;

    SGRSavedInGlassSurface *surface = objc_getAssociatedObject(surfaceRoot, &kSheetSurfaceKey);
    if (!surface) {
        surface = [[SGRSavedInGlassSurface alloc] initWithFrame:surfaceRoot.bounds];
        objc_setAssociatedObject(surfaceRoot, &kSheetSurfaceKey, surface, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (surface.superview != surfaceRoot || surfaceRoot.subviews.firstObject != surface) {
        [surfaceRoot insertSubview:surface atIndex:0];
    }

    BOOL solid = SGRReduceTransparency() || SGOptimizedModeActive();
    BOOL changed = !surface.configured || surface.solid != solid || surface.appearanceStyle != style || surface.palette != palette;
    if (changed) {
        surface.configured = YES;
        surface.solid = solid;
        surface.appearanceStyle = style;
        surface.palette = palette;
        surface.overrideUserInterfaceStyle = style;
        if (solid) {
            surface.effect = nil;
            UIColor *fill = palette ? (palette.glass ?: palette.card)
                          : (style == UIUserInterfaceStyleLight ? [UIColor colorWithWhite:0.95 alpha:1]
                                                                : [UIColor colorWithWhite:0.12 alpha:1]);
            surface.backgroundColor = fill;
            surface.contentView.backgroundColor = UIColor.clearColor;
        } else {
            surface.backgroundColor = UIColor.clearColor;
            UIVisualEffect *fx = SGRGlassEffect();
            BOOL isNativeGlass = NO;
            if (@available(iOS 26.0, *)) {
                if ([fx isKindOfClass:UIGlassEffect.class]) {
                    isNativeGlass = YES;
                    UIGlassEffect *glass = (UIGlassEffect *)fx;
                    glass.interactive = NO;
                    if (palette) {
                        UIColor *tint = palette.glass ?: palette.card;
                        if (tint) glass.tintColor = [tint colorWithAlphaComponent:style == UIUserInterfaceStyleLight ? 0.52 : 0.44];
                    }
                }
            }
            if (isNativeGlass) {
                surface.effect = fx;
                surface.contentView.backgroundColor = UIColor.clearColor;
            } else if (palette) {
                surface.effect = [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                                  ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                UIColor *tint = palette.glass ?: palette.card;
                surface.contentView.backgroundColor = tint ? [tint colorWithAlphaComponent:0.52] : UIColor.clearColor;
            } else {
                surface.effect = fx ?: [UIBlurEffect effectWithStyle:style == UIUserInterfaceStyleLight
                                        ? UIBlurEffectStyleSystemThinMaterialLight : UIBlurEffectStyleSystemThinMaterialDark];
                surface.contentView.backgroundColor = UIColor.clearColor;
            }
        }
    }

    SGShapeGlass(surface, radius, NO);
    if (!surface.clipsToBounds) {
        CGRect extended = CGRectMake(0, 0, CGRectGetWidth(surfaceRoot.bounds), CGRectGetHeight(surfaceRoot.bounds) + radius);
        if (!CGRectEqualToRect(surface.frame, extended)) surface.frame = extended;
    } else {
        if (surface.layer.maskedCorners != topCorners) surface.layer.maskedCorners = topCorners;
        if (!CGRectEqualToRect(surface.frame, surfaceRoot.bounds)) surface.frame = surfaceRoot.bounds;
    }
}

void SGRSavedInStyleContainer(UIView *container) {
    if (!container.window) return;
    static NSMutableSet<NSString *> *logged;
    if (SGLogFirst(&logged, @"container")) SGLog(@"redesign saved in: styling container %@", NSStringFromClass(container.class));
    Class mainCls = atpMainViewClass();
    UIView *mainView = SGFindRemembered(container, &kMainViewKey, ^BOOL(UIView *v) {
        return (mainCls && [v isKindOfClass:mainCls]) || SGClassEndsWith(v.class, @"ATPMainView");
    });
    UIView *sheet = SGRSheetAround(container);
    UIView *surfaceRoot = sheet ?: container;
    CGFloat width = CGRectGetWidth(surfaceRoot.bounds);

    SGRThemePalette *palette = paletteFor(container);
    objc_setAssociatedObject(container, sel_registerName("sgr_savedInPalette"), palette, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIUserInterfaceStyle style = effectiveStyleFor(container, palette);
    UIUserInterfaceStyle overrideStyle = SGBelowiOS26() ? style
        : ((palette && [palette respondsToSelector:@selector(style)]) ? palette.style : UIUserInterfaceStyleUnspecified);
    if (surfaceRoot.overrideUserInterfaceStyle != overrideStyle) {
        surfaceRoot.overrideUserInterfaceStyle = overrideStyle;
        if (@available(iOS 17.0, *)) [surfaceRoot updateTraitsIfNeeded];
    }
    if (container != surfaceRoot && container.overrideUserInterfaceStyle != overrideStyle) {
        container.overrideUserInterfaceStyle = overrideStyle;
        if (@available(iOS 17.0, *)) [container updateTraitsIfNeeded];
    }

    // Strip opaque gray fills on sheet drop-shadow/clipping ancestors (UIDropShadowView -> _UIDropShadowClippingView -> sheet-view)
    // without touching UITransitionView or modal dimming views.
    for (UIView *ancestor = sheet.superview; ancestor && ![ancestor isKindOfClass:UIWindow.class]; ancestor = ancestor.superview) {
        if (SGClassNamed(ancestor.class, @"TransitionView") || SGClassNamed(ancestor.class, @"Dimming")) break;
        if (SGClassNamed(ancestor.class, @"DropShadow") && isSheetWash(ancestor)) {
            ancestor.backgroundColor = UIColor.clearColor;
            ancestor.opaque = NO;
        }
    }
    clearSheetWashes(surfaceRoot, mainView, width);

    if (SGBelowiOS26()) {
        UIView *modernSurface = objc_getAssociatedObject(surfaceRoot, &kSheetSurfaceKey);
        if (modernSurface) {
            [modernSurface removeFromSuperview];
            objc_setAssociatedObject(surfaceRoot, &kSheetSurfaceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (sheet) SGRSheetPaneSurface(sheet);
        else if (width > 0) SGRSurfaceIn(container, container.layer.cornerRadius ?: kDefaultSheetRadius);
        if (surfaceRoot.overrideUserInterfaceStyle != style) surfaceRoot.overrideUserInterfaceStyle = style;
    } else {
        applyModernSheetSurface(surfaceRoot, style, palette);
    }

    SGRSavedInInk ink = inkFor(container, palette, style);
    UITableView *list = nil;
    UIControl *doneBottom = nil;
    if (mainView) {
        UIView *table = SGRFindByIdentifier(mainView, kTableIdentifier, &kListKey) ?: SGTableIn(mainView, 4);
        if ([table isKindOfClass:UITableView.class]) list = (UITableView *)table;
        doneBottom = hideDoneButtonView(mainView, list);
    }
    styleTopBar(container, mainView, list, doneBottom, ink, style, palette, mainView == nil);
    if (mainView) SGRSavedInStyleSheet(mainView);
}

void SGRSavedInStyleSheet(UIView *sheet) {
    if (!sheet.window) return;
    static NSMutableSet<NSString *> *logged;
    if (SGLogFirst(&logged, @"sheet")) SGLog(@"redesign saved in: styling sheet %@", NSStringFromClass(sheet.class));
    if (isSheetWash(sheet)) {
        sheet.backgroundColor = UIColor.clearColor;
        sheet.opaque = NO;
    }
    SGRThemePalette *palette = paletteFor(sheet);
    UIUserInterfaceStyle style = effectiveStyleFor(sheet, palette);
    SGRSavedInInk ink = inkFor(sheet, palette, style);

    UIView *container = containerFor(sheet);
    BOOL hasTopBar = container && objc_getAssociatedObject(container, &kTopBarKey) != nil;
    UIView *header = SGRFindByIdentifier(sheet, kHeaderIdentifier, &kHeaderKey);
    if (!hasTopBar) {
        UILabel *title = headerTitleSourceIn(header);
        dress(title, cappedFont(UIFontTextStyleTitle3, UIFontWeightBold), ink.primary);
    }
    UIView *newPlaylist = SGRFindByIdentifier(sheet, kHeaderNewPlaylistIdentifier, &kHeaderNewPlaylistKey);
    dress(firstButtonLabel(newPlaylist), cappedFont(UIFontTextStyleSubheadline, UIFontWeightSemibold), ink.accent);
    UIView *manage = SGRFindByIdentifier(sheet, kManageDefaultsIdentifier, &kManageKey);
    if (manage) {
        dress(firstButtonLabel(manage), cappedFont(UIFontTextStyleSubheadline, UIFontWeightSemibold), ink.accent);
        if (![manage.tintColor isEqual:ink.accent]) manage.tintColor = ink.accent;
        Class iconClass = objc_getClass("SPTEncoreIconView");
        if (iconClass) {
            SGForEachView(manage, ^(UIView *v) {
                if ([v isKindOfClass:iconClass]) tintEncoreIcon(v, ink.accent);
            });
        }
    }

    UIView *table = SGRFindByIdentifier(sheet, kTableIdentifier, &kListKey) ?: SGTableIn(sheet, 4);
    UITableView *list = [table isKindOfClass:UITableView.class] ? (UITableView *)table : nil;
    clearSheetWashes(sheet, list, CGRectGetWidth(sheet.bounds));
    UIControl *doneBottom = hideDoneButtonView(sheet, list);
    if (hasTopBar && doneBottom) {
        SGRSavedInTopBar *bar = objc_getAssociatedObject(container, &kTopBarKey);
        bar.doneBottomSource = doneBottom;
    }
    styleSearchBars(sheet, ink, style, palette);
    UIView *row = SGRFindByIdentifier(sheet, kNewPlaylistRowIdentifier, &kNewRowKey);
    if (row) styleRow(row, ink, style);
    if (list) SGRSavedInStyleList(list);
    if (hasTopBar) syncTopBarState(container, sheet, list, ink, style, palette);
}

void SGRSavedInStyleList(UITableView *list) {
    if (!list.window) return;
    static NSMutableSet<NSString *> *logged;
    if (SGLogFirst(&logged, @"list")) SGLog(@"redesign saved in: styling list %@ (%lu visible cells)", NSStringFromClass(list.class), (unsigned long)list.visibleCells.count);
    if (isSheetWash(list)) {
        list.backgroundColor = UIColor.clearColor;
        list.opaque = NO;
    }
    if (list.backgroundView && isSheetWash(list.backgroundView)) {
        list.backgroundView.backgroundColor = UIColor.clearColor;
        list.backgroundView.opaque = NO;
    }
    if (list.superview) hideDoneButtonView(list.superview, list);
    SGRThemePalette *palette = paletteFor(list);
    UIUserInterfaceStyle style = effectiveStyleFor(list, palette);
    SGRSavedInInk ink = inkFor(list, palette, style);
    CGFloat thickness = hairlineThickness(list);
    for (UITableViewCell *cell in list.visibleCells) {
        [cell layoutIfNeeded];
        styleCellInList(cell, list, ink, style, thickness);
    }
    styleDividers(list, ink, thickness);
    styleSearchBars(list, ink, style, palette);
    UIView *container = containerFor(list);
    if (container && objc_getAssociatedObject(container, &kTopBarKey)) {
        Class mainCls = atpMainViewClass();
        UIView *mainView = SGFindRemembered(container, &kMainViewKey, ^BOOL(UIView *v) {
            return (mainCls && [v isKindOfClass:mainCls]) || SGClassEndsWith(v.class, @"ATPMainView");
        });
        syncTopBarState(container, mainView, list, ink, style, palette);
    }
}

void SGRSavedInStyleCell(UITableViewCell *cell) {
    if (!cell.window) return;
    Class tableCls = atpTableViewClass();
    UITableView *list = nil;
    for (UIView *v = cell.superview; v; v = v.superview) {
        if ([v isKindOfClass:UITableView.class]) {
            if ([v.accessibilityIdentifier isEqualToString:kTableIdentifier] ||
                (tableCls && [v isKindOfClass:tableCls]) || SGClassEndsWith(v.class, @"ATPTableView")) {
                list = (UITableView *)v;
            }
            break;
        }
    }
    if (!list) return;
    SGRThemePalette *palette = paletteFor(list);
    UIUserInterfaceStyle style = effectiveStyleFor(list, palette);
    SGRSavedInInk ink = inkFor(list, palette, style);
    styleCellInList(cell, list, ink, style, hairlineThickness(list));
    UIView *container = containerFor(list);
    if (container && objc_getAssociatedObject(container, &kTopBarKey)) {
        Class mainCls = atpMainViewClass();
        UIView *mainView = SGFindRemembered(container, &kMainViewKey, ^BOOL(UIView *v) {
            return (mainCls && [v isKindOfClass:mainCls]) || SGClassEndsWith(v.class, @"ATPMainView");
        });
        syncTopBarState(container, mainView, list, ink, style, palette);
    }
}