#import <Foundation/Foundation.h>

// One per recognition stream. Only the inference queue uses this object.
@interface NDStreamingText : NSObject
- (void)acceptText:(NSString *)text final:(BOOL)final
   latePunctuation:(NSString *)punctuation finishing:(BOOL)finishing
              emit:(void (^)(NSString *text, BOOL final))emit;
@end
