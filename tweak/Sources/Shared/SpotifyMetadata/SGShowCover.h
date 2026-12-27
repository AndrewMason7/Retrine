#import <Foundation/Foundation.h>
#import "Shared/AdBlock/Protobuf.h"

@class UIImage;
enum { SGMetadataShow = 11, SGMetadataEpisode = 12 };
NSString *SGShowCoverIn(NSData *reply, NSString *showURI);
// The album's picture in a song's Track message: the first Spotify names, 300 pixels wide.
NSString *SGTrackCoverIn(NSArray<SGPBField *> *track);
// An episode's own picture in its Episode message, the smallest that fills a row of a list.
NSString *SGEpisodeCoverIn(NSArray<SGPBField *> *episode);
void SGSpotifyShowCover(NSString *showURI, void (^done)(UIImage *cover));
