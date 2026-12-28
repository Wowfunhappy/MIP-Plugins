#import "../StreamingText.h"
#include <assert.h>

int main(void)
{
    @autoreleasepool {
        NSMutableArray *events = [NSMutableArray array];
        void (^emit)(NSString *, BOOL) = ^(NSString *text, BOOL final) {
            [events addObject:@[text, @(final)]];
        };
        NDStreamingText *stream = [NDStreamingText new];
        [stream acceptText:@"Is" final:NO latePunctuation:@"" finishing:NO emit:emit];
        [stream acceptText:@"Is it" final:NO latePunctuation:@"" finishing:NO emit:emit];
        [stream acceptText:@"Is it" final:YES latePunctuation:@"" finishing:NO emit:emit];
        [stream acceptText:@"" final:NO latePunctuation:@"" finishing:NO emit:emit];
        assert(([events isEqual:@[@[@"Is", @NO], @[@"Is it", @NO]]]));

        // The next interim closes the previous phrase before starting its own.
        [events removeAllObjects];
        [stream acceptText:@"Yes" final:NO latePunctuation:@"?" finishing:NO emit:emit];
        [stream acceptText:@"Yes" final:NO latePunctuation:@"" finishing:NO emit:emit];
        assert(([events isEqual:@[@[@"Is it?", @YES], @[@"Yes", @NO]]]));

        // A revised endpoint stays visible. A second endpoint may be the
        // first result for the following phrase, with no interim in between.
        [events removeAllObjects];
        [stream acceptText:@"Yes indeed" final:YES latePunctuation:@"" finishing:NO emit:emit];
        [stream acceptText:@"it is" final:YES latePunctuation:@"," finishing:NO emit:emit];
        [stream acceptText:@"" final:YES latePunctuation:@"." finishing:YES emit:emit];
        assert(([events isEqual:@[@[@"Yes indeed", @NO], @[@"Yes indeed,", @YES],
                                  @[@"it is", @NO], @[@"it is.", @YES]]]));

        // On stop, deliver both the pending phrase and any remaining audio.
        [events removeAllObjects];
        stream = [NDStreamingText new];
        [stream acceptText:@"你好" final:YES latePunctuation:@"" finishing:NO emit:emit];
        [stream acceptText:@"再见" final:YES latePunctuation:@"。" finishing:YES emit:emit];
        assert(([events isEqual:@[@[@"你好", @NO], @[@"你好。", @YES], @[@"再见", @YES]]]));

        // Preserve an unpunctuated fragment and discard a cancelled session.
        [events removeAllObjects];
        stream = [NDStreamingText new];
        [stream acceptText:@"cancelled" final:YES latePunctuation:@"" finishing:NO emit:emit];
        stream = [NDStreamingText new];
        [stream acceptText:@"a fragment" final:YES latePunctuation:@"" finishing:NO emit:emit];
        [stream acceptText:@"" final:YES latePunctuation:@"" finishing:YES emit:emit];
        assert(([events isEqual:@[@[@"cancelled", @NO], @[@"a fragment", @NO], @[@"a fragment", @YES]]]));

        [events removeAllObjects];
        stream = [NDStreamingText new];
        [stream acceptText:@"maybe" final:NO latePunctuation:@"" finishing:NO emit:emit];
        [stream acceptText:@"" final:YES latePunctuation:@"" finishing:YES emit:emit];
        assert(([events isEqual:@[@[@"maybe", @NO], @[@"", @YES]]]));
        puts("Streaming revisions and late punctuation: PASS");
    }
    return 0;
}
