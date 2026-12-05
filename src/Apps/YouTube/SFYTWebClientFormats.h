// SFYTWebClientFormats - which of YouTube's formats the web API's client gets (docs/api.md "Playing:
// formats", docs/streaming.md): the codecs it decodes, in its order of preference, as the engine's
// requirement for the session (res/sofa-yt lib/formats.ts pickVideo/pickAudio). Pure
// (tests/units/ytwebclientformats.m).
#import <Foundation/Foundation.h>

// `formats`: the client's codecs (SFAVHLSCodec names: avc1, hvc1, av01, mp4a) in its order. ->
// {vcodecs, acodecs}: the engine's names of those YouTube offers in fragmented MP4 (avc1, av01; mp4a),
// in the same order. A client naming none of a kind gets H.264 resp. AAC - what every Apple device
// decodes.
NSDictionary *SFYTWebClientCodecs(NSArray *formats);
