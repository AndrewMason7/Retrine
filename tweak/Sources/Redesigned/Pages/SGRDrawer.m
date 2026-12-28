#import "SGRDrawer.h"
#import "Core/SGCore.h"
#import "Core/SGVisualMode.h"
#import "Redesigned/Home/Home.h"
#import "Redesigned/Home/SGRPageAmbient.h"
#import "Redesigned/Kit/SGRGlass.h"
#import "Redesigned/Kit/SGRPlayingColour.h"
#import "Redesigned/Kit/SGRTokens.h"
#import "Redesigned/Library/Library.h"
#import "Redesigned/Theme/AppLook.h"
#import "Redesigned/Theme/SGRTheme.h"
#import "Shared/AppBackground/SGAppBackgroundStore.h"
#import "Shared/AppBackground/SGBackgroundContrast.h"

static char wellKey, washKey;
static CGFloat wellSide(void) { return SGRGlassCircleSize - SGRGrid; }

static NSInteger drawerRGB(UIColor *color) {
    CGFloat r, g, b;
    [color getRed:&r green:&g blue:&b alpha:NULL];
    return (lround(r * 255) << 16) | (lround(g * 255) << 8) | lround(b * 255);
}

static CGFloat washOpacity(SGRThemePalette *theme) {
    BOOL increased = UIAccessibilityDarkerSystemColorsEnabled();
    CGFloat maximum = increased || UIAccessibilityIsReduceTransparencyEnabled() ? 0.06 : theme ? 0.16 : 1;
    BOOL light = theme.style == UIUserInterfaceStyleLight;
    NSInteger canvas = theme ? drawerRGB(theme.canvas) : 0;
    CGFloat ink = theme ? SGLuminanceRGB(drawerRGB(theme.primary)) : 1;
    CGFloat ratio = increased ? 7 : 4.5;
    CGFloat target = (ink + 0.05) * (light ? ratio : 1 / ratio) - 0.05;
    // A cached tint can come from the opposite theme. Bound the entire group, including
    // the moving field, against the least readable possible pixel at any point in the fade.
    NSInteger low = 0, high = floor(maximum * 255) + 1;
    while (low + 1 < high) {
        NSInteger mid = (low + high) / 2;
        CGFloat y = SGLuminanceRGB(SGMixRGB(canvas, light ? 0 : 0xFFFFFF, mid / 255.0));
        if (light ? y >= target : y <= target) low = mid;
        else high = mid;
    }
    return low / 255.0;
}

@interface SGRDrawerWash : UIView
- (void)refresh;
@end

@implementation SGRDrawerWash
+ (Class)layerClass { return CAGradientLayer.class; }

- (void)didMoveToWindow {
    [super didMoveToWindow];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self];
    if (!self.window) {
        [self.subviews.firstObject removeFromSuperview];
        return;
    }
    for (NSString *name in @[NSUserDefaultsDidChangeNotification, SGRPlayingColourDidChangeNotification,
                             SGRPageAmbientChanged, SGAppBackgroundChanged, SGPageThemeDidChange,
                             UIAccessibilityReduceTransparencyStatusDidChangeNotification,
                             UIAccessibilityDarkerSystemColorsStatusDidChangeNotification])
        [center addObserver:self selector:@selector(changed:) name:name object:nil];
    [self refresh];
}

- (void)changed:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self changed:note]; });
        return;
    }
    if (self.window) [self refresh];
}

- (void)refresh {
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    BOOL available = SGBackgroundEffectiveMode() == SGBackgroundDefault;
    BOOL follow = available && ([prefs boolForKey:SGRKeyLibraryPlayingColour] ||
        (SGRHomeLook() && [prefs boolForKey:SGRKeyHomePlayingColour]));
    BOOL flow = available && [prefs boolForKey:SGRKeyPageAmbient];
    UIColor *color = follow ? [SGRPalette playingColour] : nil;
    CAGradientLayer *layer = (id)self.layer;
    NSArray *colors = color ? @[(id)color.CGColor, (id)[color colorWithAlphaComponent:0].CGColor] : nil;
    if (layer.colors != colors && ![layer.colors isEqualToArray:colors]) layer.colors = colors;
    UIView *ambient = self.subviews.firstObject;
    if (!flow) [ambient removeFromSuperview];
    else if (!ambient) [self addSubview:SGRBackgroundAmbient(self)];

    SGRThemePalette *theme = SGRThemeForPage(@"drawer");
    BOOL hidden = !color && !flow;
    if (!hidden) self.alpha = washOpacity(theme);
    if (self.hidden != hidden) self.hidden = hidden;
    if (theme && SGRThemeStyle) {
        UIView *list = SGFirstView(self.superview, ^BOOL(UIView *view) {
            return [view isKindOfClass:UICollectionView.class] && SGClassNamed(view.class, @"SideDrawerListCollectionView");
        });
        if (list) SGRThemeStyle(list, nil, hidden ? theme.canvas : UIColor.clearColor);
    }
}
@end

// Leave the canvas to the page (or its wallpaper), including between recycled cells.
static void clearBands(UIView *view, CGFloat width, SGRThemePalette *theme) {
    if ([view isKindOfClass:SGRDrawerWash.class] || SGKeepsColor(view) || view.layer.cornerRadius > 0 || SGRIsGlassShape(view) ||
        [view isKindOfClass:UIScrollView.class] || SGClassNamed(view.class, @"SGAppBackgroundView")) return;
    if (width > 0 && view.bounds.size.width >= width - 2 * SGRSideMargin) {
        CGColorRef fill = view.layer.backgroundColor;
        CGFloat white, alpha;
        if (fill && ((theme && (CGColorEqualToColor(fill, theme.canvas.CGColor) || CGColorEqualToColor(fill, theme.card.CGColor))) ||
                     ([[UIColor colorWithCGColor:fill] getWhite:&white alpha:&alpha] && alpha == 1 && white <= 32.0 / 255))) {
            view.backgroundColor = UIColor.clearColor;
            view.opaque = NO;
        }
    }
    for (UIView *child in view.subviews) clearBands(child, width, theme);
}

void SGRDrawerPage(UIView *root) {
    SGRThemePalette *theme = SGRThemeForPage(@"drawer");
    UIColor *canvas = theme.canvas ?: UIColor.blackColor;
    if (![root.backgroundColor isEqual:canvas]) root.backgroundColor = canvas;
    if (!SGCurrentVisualMode() && !SGRLookNow()) {
        SGRDrawerWash *wash = objc_getAssociatedObject(root, &washKey);
        if (!wash) {
            wash = [[SGRDrawerWash alloc] initWithFrame:root.bounds];
            wash.userInteractionEnabled = NO;
            wash.accessibilityElementsHidden = YES;
            wash.opaque = NO;
            wash.layer.allowsGroupOpacity = YES;
            wash.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            objc_setAssociatedObject(root, &washKey, wash, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (root.subviews.firstObject != wash) [root insertSubview:wash atIndex:0];
        if (wash.window) [wash refresh];
    }
    for (UIView *child in root.subviews) clearBands(child, root.bounds.size.width, theme);
}

static void iconWell(UIView *host, CGPoint center, BOOL refreshAccent) {
    UIView *shape = SGRGlassInsideAt(host, &wellKey, wellSide(), center);
    if (refreshAccent) SGRRefreshGlass(shape);
}

void SGRDrawerEntry(UIControl *entry, UIImageView *icon, UILabel *title, BOOL refreshAccent) {
    SGRThemePalette *theme = SGRThemeForPage(@"drawer");
    UIColor *accent = theme.accent ?: [UIColor colorWithCGColor:SGRAccent().CGColor];
    UIColor *primary = theme.primary ?: SGRPrimary();
    if (![icon.tintColor isEqual:accent]) icon.tintColor = accent;
    if (![title.textColor isEqual:primary]) title.textColor = primary;
    iconWell(entry, icon.center, refreshAccent);
}

void SGRDrawerList(UICollectionView *list, BOOL refreshAccent) {
    SGRThemePalette *theme = SGRThemeForPage(@"drawer");
    if (!theme && SGIsVisibleColor(list.layer.backgroundColor)) list.backgroundColor = UIColor.clearColor;
    for (UIView *child in list.subviews) clearBands(child, list.bounds.size.width, theme);
    for (UICollectionViewCell *cell in list.visibleCells) {
        UIView *host = cell.contentView;
        UIView *icon = SGFirstView(host, ^BOOL(UIView *view) {
            return [view isKindOfClass:SGClassOnce(objc_lookUpClass("SPTEncoreIconView"))];
        });
        CGRect frame = icon ? SGFrameIn(icon, host) : CGRectZero;
        CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
        CGFloat lead = host.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft
            ? host.bounds.size.width - center.x : center.x;
        // Only the leading action glyph, never an account disc, status mark or trailing accessory.
        CGFloat radius = wellSide() / 2;
        BOOL leading = icon && SGShownUnder(icon, host) && lead >= radius && lead + radius <= SGRActionHeight &&
            center.y >= radius && center.y + radius <= host.bounds.size.height &&
            !CGRectIsEmpty(frame) && MAX(frame.size.width, frame.size.height) <= wellSide() &&
            !SGClassNamed(cell.class, @"AddAccountCell") && !SGClassNamed(cell.class, @"ListeningActivity");
        for (UIView *v = icon; leading && v != host; v = v.superview)
            if (v.layer.cornerRadius > 0 || SGClassNamed(v.class, @"Facepile")) leading = NO;
        if (leading) iconWell(host, center, refreshAccent);
        else {
            UIView *well = objc_getAssociatedObject(host, &wellKey);
            well.hidden = YES;
        }
    }
}
