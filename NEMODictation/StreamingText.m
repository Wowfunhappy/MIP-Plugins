#import "StreamingText.h"

@implementation NDStreamingText {
    NSString *hypothesis;
    BOOL awaitingPunctuation;
}

- (void)acceptText:(NSString *)text final:(BOOL)final
   latePunctuation:(NSString *)punctuation finishing:(BOOL)finishing
              emit:(void (^)(NSString *, BOOL))emit
{
    // An endpoint can precede its punctuation. Keep that one phrase marked
    // in DictationIM until the next word or the end-of-stream flush.
    if (awaitingPunctuation) {
        if (!text.length && !punctuation.length && !finishing) return;
        emit([hypothesis stringByAppendingString:punctuation], YES);
        awaitingPunctuation = NO;
        hypothesis = nil;
        if (!text.length) return;
    }

    if (finishing || (final && !text.length)) {
        // An empty final retracts a provisional recognition after silence.
        emit(text, YES);
        hypothesis = nil;
        return;
    }
    if (![text isEqual:hypothesis]) {
        emit(text, NO);
        hypothesis = text;
    }
    awaitingPunctuation = final;
}
@end
