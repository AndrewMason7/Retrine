#import "SGUpdaterCertificate.h"
#import <Security/Security.h>

FOUNDATION_EXPORT NSDictionary *SGUpdaterValidateIdentity(NSData *p12, NSString *password, NSData *profile, SGUpdaterImportError *error,
    BOOL (^use)(NSDictionary *verifiedProfile, SecIdentityRef identity, NSArray *chain));
