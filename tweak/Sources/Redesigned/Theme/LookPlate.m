// The look's plate in the now playing card's pane, and in the pane that stands for the card while the player closes.
#import <objc/runtime.h>
#import "AppLook.h"
#import "LookKit.h"

// Deep enough for a square plate's pixel frame.
static const CGFloat kSquareEndPt = 8;

static char kPlateKey, kCarriedKey;

@interface SGRLookCarriedPlate : UIView
@property (nonatomic) CGFloat imageScale, radius;
@property (nonatomic) BOOL square;
@end
@implementation SGRLookCarriedPlate
@end

void SGRLookPlateCard(UIView *glass, CGFloat radius) {
    UIView *content = SGRLookRoom(glass);
    UIImageView *plate = objc_getAssociatedObject(glass, &kPlateKey);
    if (!plate) {
        plate = [UIImageView new];
        plate.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        objc_setAssociatedObject(glass, &kPlateKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [content insertSubview:plate atIndex:0];
    }
    plate.frame = content.bounds;
    plate.image = SGRLookPlate(glass.bounds.size, radius);
}

void SGRLookCarryPlate(UIView *glass, UIView *copy, CGFloat radius) {
    UIImage *image = ((UIImageView *)objc_getAssociatedObject(glass, &kPlateKey)).image;
    if (!image) return;
    CGSize size = image.size;
    SGRLookCarriedPlate *plate = [SGRLookCarriedPlate new];
    plate.square = SGRLookNow().square;
    plate.imageScale = image.scale;
    plate.radius = MIN(radius, size.height / 2);
    plate.userInteractionEnabled = NO;
    // The drawing's own ends are kept and its middle stretched, so the picture made for the bar serves every size.
    CGFloat across = MIN(plate.square ? kSquareEndPt : size.height, size.width / 2);
    CGFloat down = plate.square ? MIN(kSquareEndPt, size.height / 2) : plate.radius;
    plate.layer.contents = (__bridge id)image.CGImage;
    plate.layer.contentsCenter = CGRectMake(across / size.width, down / size.height,
                                            1 - 2 * across / size.width, 1 - 2 * down / size.height);
    plate.layer.contentsScale = image.scale;
    plate.layer.cornerCurve = kCACornerCurveContinuous;
    plate.clipsToBounds = plate.square;
    objc_setAssociatedObject(copy, &kCarriedKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [SGRLookRoom(copy) insertSubview:plate atIndex:0];
}

void SGRLookShapePlate(UIView *copy, CGFloat radius) {
    SGRLookCarriedPlate *plate = objc_getAssociatedObject(copy, &kCarriedKey);
    if (!plate) return;
    plate.frame = copy.bounds;
    // The ends are drawn at the picture's pixels over this scale, which makes their round the pane's own.
    if (!plate.square) plate.layer.contentsScale = plate.imageScale * plate.radius / radius;
    else plate.layer.cornerRadius = radius;
}
