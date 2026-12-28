// IPC adapter for NEMO's compiled C SDK. No NEMO implementation is compiled here.
#import <Foundation/Foundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#import <libkern/OSAtomic.h>
#import "nemo_speech/asr.h"
#import "Meter.h"
#import "StreamingText.h"
#include <math.h>
#include <signal.h>

static void Emit(NSDictionary *message)
{
    NSData *json = [NSJSONSerialization dataWithJSONObject:message options:0 error:NULL];
    flockfile(stdout);
    fwrite([json bytes], 1, [json length], stdout); fputc('\n', stdout); fflush(stdout);
    funlockfile(stdout);
}

@interface NDHelper : NSObject {
@public
    dispatch_queue_t worker;
    nemo_speech_asr_recognizer *recognizer;
    nemo_speech_asr_stream *stream;
    AudioQueueRef audio;
    volatile int64_t activeID;
    volatile int32_t pendingBytes;
    int64_t workerID;
    BOOL streaming;
    NSMutableData *recording;
    NSString *language;
    NDStreamingText *streamText;
}
- (void)command:(NSDictionary *)command;
- (void)audioData:(NSData *)data session:(int64_t)session;
- (void)stopAudio;
- (void)fail:(NSString *)message session:(int64_t)session;
- (BOOL)drain:(int64_t)session finishing:(BOOL)finishing;
@end

static void InputCallback(void *context, AudioQueueRef queue, AudioQueueBufferRef buffer,
                          const AudioTimeStamp *time, UInt32 packets,
                          const AudioStreamPacketDescription *descriptions)
{
    NDHelper *helper = (__bridge NDHelper *)context;
    @autoreleasepool {
        int64_t session = OSAtomicAdd64Barrier(0, &helper->activeID);
        if (!session) return;
        int32_t length = buffer->mAudioDataByteSize;
        if (OSAtomicAdd32Barrier(length, &helper->pendingBytes) > 16000*4*20) {
            OSAtomicAdd32Barrier(-length, &helper->pendingBytes);
            dispatch_async(dispatch_get_main_queue(), ^{ [helper fail:@"Dictation could not keep up with the microphone." session:session]; });
            return;
        }
        NSData *data = [NSData dataWithBytes:buffer->mAudioData length:length];
        float power=NDMeterPower([data bytes],[data length]/sizeof(float));
        Emit(@{@"event":@"meter", @"id":@(session), @"level":@(power)});
        dispatch_async(helper->worker, ^{
            @autoreleasepool {
                [helper audioData:data session:session];
                OSAtomicAdd32Barrier(-length, &helper->pendingBytes);
            }
        });
        AudioQueueEnqueueBuffer(queue, buffer, 0, NULL);
    }
}

@implementation NDHelper
- (id)init
{
    if ((self = [super init])) worker = dispatch_queue_create("NEMODictation.Inference", DISPATCH_QUEUE_SERIAL);
    return self;
}
- (void)stopAudio
{
    if (audio) { AudioQueueStop(audio, true); AudioQueueDispose(audio, true); audio = NULL; }
}
- (void)fail:(NSString *)message session:(int64_t)session
{
    if (session && OSAtomicAdd64Barrier(0, &activeID) != session) return;
    [self stopAudio]; OSAtomicCompareAndSwap64Barrier(session, 0, &activeID);
    Emit(@{@"event":@"error", @"id":@(session), @"message":message?:@"Recognition failed."});
}
- (void)workerFailed:(int64_t)session
{
    NSString *message = [NSString stringWithUTF8String:nemo_speech_asr_last_error()]?:@"Recognition failed.";
    dispatch_async(dispatch_get_main_queue(), ^{ [self fail:message session:session]; });
}
- (BOOL)drain:(int64_t)session finishing:(BOOL)finishing
{
    for (;;) {
        nemo_speech_asr_result *result = NULL;
        if (nemo_speech_asr_stream_next(stream, &result) != NEMO_SPEECH_ASR_OK) { [self workerFailed:session]; return NO; }
        if (!result) return YES;
        NSString *text = [NSString stringWithUTF8String:nemo_speech_asr_result_transcript(result, 0)?:""]?:@"";
        BOOL final = nemo_speech_asr_result_is_final(result);
        if (OSAtomicAdd64Barrier(0, &activeID) == session) {
            NSString *late = [NSString stringWithUTF8String:nemo_speech_asr_result_late_punctuation(result)] ?: @"";
            [streamText acceptText:text final:final latePunctuation:late finishing:finishing
                              emit:^(NSString *value, BOOL commit) {
                Emit(@{@"event":commit?@"final":@"hypothesis", @"id":@(session), @"text":value});
            }];
        }
        nemo_speech_asr_result_destroy(result);
    }
}
- (void)audioData:(NSData *)data session:(int64_t)session
{
    if (workerID != session || OSAtomicAdd64Barrier(0, &activeID) != session) return;
    if (streaming) {
        if (nemo_speech_asr_stream_push_f32(stream, [data bytes], [data length]/sizeof(float), 16000) != NEMO_SPEECH_ASR_OK)
            [self workerFailed:session];
        else [self drain:session finishing:NO];
    } else {
        // Apple's original non-enhanced mode limits recordings to 30 seconds.
        if ([recording length]+[data length] > 16000*4*31) return;
        [recording appendData:data];
    }
}
- (void)startAudio:(NSDictionary *)command
{
    int64_t session = [command[@"id"] longLongValue];
    if (OSAtomicAdd64Barrier(0, &activeID) != session) return;
    AudioStreamBasicDescription format = {0};
    format.mSampleRate=16000; format.mFormatID=kAudioFormatLinearPCM;
    format.mFormatFlags=kAudioFormatFlagsNativeFloatPacked;
    format.mBytesPerPacket=format.mBytesPerFrame=4; format.mFramesPerPacket=1;
    format.mChannelsPerFrame=1; format.mBitsPerChannel=32;
    OSStatus status = AudioQueueNewInput(&format, InputCallback, (__bridge void *)self, NULL, NULL, 0, &audio);
    NSString *mic = command[@"microphone"];
    if (!status && [mic length]) {
        CFStringRef uid = (__bridge CFStringRef)mic;
        status = AudioQueueSetProperty(audio, kAudioQueueProperty_CurrentDevice, &uid, sizeof(uid));
    }
    for (int i=0;!status && i<3;i++) {
        AudioQueueBufferRef buffer = NULL;
        status = AudioQueueAllocateBuffer(audio, 2560*sizeof(float), &buffer);
        if (!status) status = AudioQueueEnqueueBuffer(audio, buffer, 0, NULL);
    }
    if (!status) status = AudioQueueStart(audio, NULL);
    if (status) [self fail:[NSString stringWithFormat:@"The microphone could not be started (%d).", (int)status] session:session];
    else Emit(@{@"event":@"begin", @"id":@(session)});
}
- (void)command:(NSDictionary *)command
{
    NSString *action = command[@"command"];
    int64_t session = [command[@"id"] longLongValue];
    if ([action isEqual:@"start"]) {
        [self stopAudio];
        OSAtomicCompareAndSwap64Barrier(OSAtomicAdd64Barrier(0, &activeID), session, &activeID);
        dispatch_async(worker, ^{ @autoreleasepool {
            if (stream) { nemo_speech_asr_stream_close(stream); stream=NULL; }
            workerID=session; streaming=[command[@"streaming"] boolValue];
            language=command[@"language"]?:@"en-US";
            streamText = streaming ? [NDStreamingText new] : nil;
            recording = streaming ? nil : [NSMutableData data];
            nemo_speech_asr_recognition_options options = nemo_speech_asr_recognition_options_default();
            // Unlike the CLI, the C SDK defaults punctuation/casing off.
            options.enable_automatic_punctuation=true;
            options.language_code=[language UTF8String]; options.interim_results=true;
            if (streaming && nemo_speech_asr_streaming_recognize(recognizer, &options, &stream) != NEMO_SPEECH_ASR_OK) {
                [self workerFailed:session]; return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{ [self startAudio:command]; });
        }});
    } else if ([action isEqual:@"stop"] && session == OSAtomicAdd64Barrier(0, &activeID)) {
        // Stop the microphone immediately. Previously enqueued audio is drained
        // before finishing recognition; a user can cancel during that work.
        [self stopAudio]; Emit(@{@"event":@"end", @"id":@(session)});
        dispatch_async(worker, ^{ @autoreleasepool {
            if (workerID != session || OSAtomicAdd64Barrier(0, &activeID) != session) return;
            BOOL ok = YES;
            if (streaming) {
                ok = nemo_speech_asr_stream_finish(stream) == NEMO_SPEECH_ASR_OK;
                if (ok) ok = [self drain:session finishing:YES];
                streamText = nil;
                nemo_speech_asr_stream_close(stream); stream=NULL;
            } else if ([recording length]) {
                nemo_speech_asr_recognition_options options = nemo_speech_asr_recognition_options_default();
                options.enable_automatic_punctuation=true;
                options.language_code = [language UTF8String];
                nemo_speech_asr_result *result = NULL;
                ok = nemo_speech_asr_recognize_f32(recognizer, &options, [recording bytes], [recording length]/4, 16000, &result) == NEMO_SPEECH_ASR_OK;
                if (ok && OSAtomicAdd64Barrier(0, &activeID) == session) {
                    NSString *text = [NSString stringWithUTF8String:nemo_speech_asr_result_transcript(result, 0)?:""]?:@"";
                    Emit(@{@"event":@"final", @"id":@(session), @"text":text});
                }
                nemo_speech_asr_result_destroy(result);
            }
            recording=nil;
            if (!ok) [self workerFailed:session];
            else if (OSAtomicCompareAndSwap64Barrier(session, 0, &activeID)) Emit(@{@"event":@"done", @"id":@(session)});
        }});
    } else if ([action isEqual:@"cancel"] && session == OSAtomicAdd64Barrier(0, &activeID)) {
        OSAtomicCompareAndSwap64Barrier(session, 0, &activeID); [self stopAudio];
        dispatch_async(worker, ^{
            if (workerID == session) {
                if (stream) { nemo_speech_asr_stream_close(stream); stream=NULL; }
                streamText=nil;
                recording=nil;
            }
        });
    }
}
@end

// Decode WAV input through the exact same SDK path used for dictation, without
// opening a microphone. Used by the integration checks; output is JSONL.
static int TranscribeFile(nemo_speech_asr_recognizer *recognizer, NSString *path, BOOL streaming, NSString *language)
{
    ExtAudioFileRef file=NULL;
    OSStatus status=ExtAudioFileOpenURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], &file);
    AudioStreamBasicDescription format={0};
    format.mSampleRate=16000; format.mFormatID=kAudioFormatLinearPCM;
    format.mFormatFlags=kAudioFormatFlagsNativeFloatPacked; format.mChannelsPerFrame=1;
    format.mBitsPerChannel=32; format.mFramesPerPacket=1; format.mBytesPerFrame=format.mBytesPerPacket=4;
    if (!status) status=ExtAudioFileSetProperty(file,kExtAudioFileProperty_ClientDataFormat,sizeof(format),&format);
    if (status) { if(file)ExtAudioFileDispose(file); return 1; }
    nemo_speech_asr_recognition_options options=nemo_speech_asr_recognition_options_default();
    options.enable_automatic_punctuation=true;
    options.language_code=[language UTF8String]; options.interim_results=true;
    NDHelper *helper=[NDHelper new]; helper->recognizer=recognizer; helper->streaming=streaming;
    helper->activeID=helper->workerID=1; helper->recording=[NSMutableData data];
    if (streaming) helper->streamText=[NDStreamingText new];
    if (streaming && nemo_speech_asr_streaming_recognize(recognizer,&options,&helper->stream)) return 1;
    float samples[2560];
    while (!status) {
        UInt32 count=2560; AudioBufferList list={1,{{1,sizeof(samples),samples}}};
        status=ExtAudioFileRead(file,&count,&list);
        if (status || !count) break;
        [helper audioData:[NSData dataWithBytes:samples length:count*4] session:1];
    }
    ExtAudioFileDispose(file);
    if (streaming) {
        if(nemo_speech_asr_stream_finish(helper->stream) || ![helper drain:1 finishing:YES]) return 1;
        nemo_speech_asr_stream_close(helper->stream); helper->stream=NULL;
    } else {
        nemo_speech_asr_result *result=NULL;
        if(nemo_speech_asr_recognize_f32(recognizer,&options,[helper->recording bytes],[helper->recording length]/4,16000,&result)) return 1;
        Emit(@{@"event":@"final", @"id":@1, @"text":[NSString stringWithUTF8String:nemo_speech_asr_result_transcript(result,0)?:""]});
        nemo_speech_asr_result_destroy(result);
    }
    return status?1:0;
}

// Usage: nemo-dictation-helper MODEL [--cpu] [--file WAV [--stream]]
int main(int argc, char **argv)
{
    signal(SIGPIPE,SIG_IGN);
    @autoreleasepool {
        if (argc<2) return 2;
        BOOL cpu=NO, fileStreaming=NO; const char *file=NULL;
        for (int i=2;i<argc;i++) {
            if (!strcmp(argv[i],"--cpu")) cpu=YES;
            else if (!strcmp(argv[i],"--stream")) fileStreaming=YES;
            else if (!strcmp(argv[i],"--file") && i+1<argc) file=argv[++i];
            else return 2;
        }
        NDHelper *helper=[NDHelper new];
        nemo_speech_asr_model_config model={0}; model.size=sizeof(model); model.path=argv[1];
        nemo_speech_asr_endpointing_config endpoints={0}; endpoints.size=sizeof(endpoints);
        // Allow pauses within a sentence without slowing interim updates.
        endpoints.enable=true; endpoints.stop_history_eou_ms=1600;
        nemo_speech_asr_backend_config backend={0}; backend.size=sizeof(backend); backend.gpu=-1;
        nemo_speech_asr_recognizer_config config={0}; config.size=sizeof(config);
        // Without --cpu the backend is unset: the SDK selects the device and
        // recovers on the CPU from GPU errors. --cpu never initializes a GPU.
        config.model=&model; config.endpointing=&endpoints;
        if (cpu) config.backend=&backend;
        if (nemo_speech_asr_create(&config,&helper->recognizer)) {
            Emit(@{@"event":@"error",@"id":@0,@"message":[NSString stringWithUTF8String:nemo_speech_asr_last_error()]?:@"Could not load dictation data."}); return 1;
        }
        if (file) {
            int result=TranscribeFile(helper->recognizer,[NSString stringWithUTF8String:file],fileStreaming,@"en-US");
            nemo_speech_asr_destroy(helper->recognizer); return result;
        }
        Emit(@{@"event":@"ready",@"id":@0});
        dispatch_async(dispatch_get_global_queue(0,0), ^{
            char *line=NULL; size_t capacity=0; ssize_t length;
            while ((length=getline(&line,&capacity,stdin))>0) { @autoreleasepool {
                if (length>65536) break;
                NSDictionary *command=[NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:line length:length] options:0 error:NULL];
                if ([command isKindOfClass:[NSDictionary class]]) dispatch_async(dispatch_get_main_queue(), ^{ [helper command:command]; });
            }}
            free(line);
            dispatch_async(dispatch_get_main_queue(), ^{
                helper->activeID=0; [helper stopAudio];
                dispatch_async(helper->worker, ^{ if(helper->stream)nemo_speech_asr_stream_close(helper->stream); nemo_speech_asr_destroy(helper->recognizer); exit(0); });
            });
        });
        CFRunLoopRun();
    }
    return 0;
}
