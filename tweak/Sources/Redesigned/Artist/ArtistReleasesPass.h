#import "ArtistDiscography.h"

@interface SGRArtistDiscography (SGRReleasesPass)
+ (void)snapshotChanged:(UIViewController *)controller;
+ (void)chipsChanged:(UIView *)chips controller:(UIViewController *)controller;
@end
