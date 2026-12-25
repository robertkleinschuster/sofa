import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.media.MediaMuxer;
import java.io.DataOutputStream;
import java.io.FileOutputStream;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.List;

/**
 * The stand-in's silent test clip, made by the phone's own encoders: a grey picture whose white bar runs
 * from left to right once in SECONDS, so that a screenshot shows the position. Arguments: folder, SECONDS.
 * clip.mp4 is the whole; clip.es the same samples for hls.py: per sample a byte 'v' or 'a', a byte 1 for a
 * key frame, the time (int64, microseconds), the length (int32) and the bytes (Annex B; bare AAC-LC).
 */
public class MakeClip {
    static final int W = 640, H = 360, FPS = 10, RATE = 48000, GOP_S = 2;

    record Sample(boolean video, boolean key, long us, byte[] bytes) {}

    public static void main(String[] a) throws Exception {
        int seconds = Integer.parseInt(a[1]);
        MediaFormat[] formats = new MediaFormat[2];
        MediaFormat v = MediaFormat.createVideoFormat("video/avc", W, H);
        v.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420SemiPlanar);
        v.setInteger(MediaFormat.KEY_BIT_RATE, 300_000);
        v.setInteger(MediaFormat.KEY_FRAME_RATE, FPS);
        v.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, GOP_S);
        v.setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0);
        List<Sample> video = encode(v, true, seconds * FPS, 1_000_000L / FPS, formats);
        MediaFormat s = MediaFormat.createAudioFormat("audio/mp4a-latm", RATE, 2);
        s.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC);
        s.setInteger(MediaFormat.KEY_BIT_RATE, 64_000);
        List<Sample> audio = encode(s, false, seconds * RATE / 1024, 0, formats);

        MediaMuxer mux = new MediaMuxer(a[0] + "/clip.mp4", MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4);
        int vt = mux.addTrack(formats[0]), at = mux.addTrack(formats[1]);
        mux.start();
        List<Sample> all = new ArrayList<>(video);
        all.addAll(audio);
        all.sort((x, y) -> Long.compare(x.us, y.us));
        byte[] csd = join(formats[0].getByteBuffer("csd-0"), formats[0].getByteBuffer("csd-1"));
        try (DataOutputStream es = new DataOutputStream(new java.io.BufferedOutputStream(new FileOutputStream(a[0] + "/clip.es")))) {
            for (Sample p : all) {
                MediaCodec.BufferInfo i = new MediaCodec.BufferInfo();
                i.set(0, p.bytes.length, p.us, p.key ? MediaCodec.BUFFER_FLAG_KEY_FRAME : 0);
                mux.writeSampleData(p.video ? vt : at, ByteBuffer.wrap(p.bytes), i);
                byte[] head = p.video && p.key ? csd : new byte[0];
                es.writeByte(p.video ? 'v' : 'a');
                es.writeByte(p.key ? 1 : 0);
                es.writeLong(p.us);
                es.writeInt(head.length + p.bytes.length);
                es.write(head);
                es.write(p.bytes);
            }
        }
        mux.stop();
        mux.release();
        System.out.println("ok " + video.size() + " pictures, " + audio.size() + " sounds");
        System.exit(0);
    }

    static List<Sample> encode(MediaFormat f, boolean video, int count, long step, MediaFormat[] formats) throws Exception {
        MediaCodec c = MediaCodec.createEncoderByType(f.getString(MediaFormat.KEY_MIME));
        c.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
        c.start();
        List<Sample> out = new ArrayList<>();
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        for (int n = 0; ; ) {
            int in = n <= count ? c.dequeueInputBuffer(2_000) : -1;
            if (in >= 0) {
                long us = video ? n * step : n * 1024L * 1_000_000 / RATE;
                if (n == count) c.queueInputBuffer(in, 0, 0, us, MediaCodec.BUFFER_FLAG_END_OF_STREAM);
                else {
                    byte[] raw = video ? picture(n, count) : new byte[1024 * 4];
                    c.getInputBuffer(in).put(raw);
                    c.queueInputBuffer(in, 0, raw.length, us, 0);
                }
                n++;
            }
            int o = c.dequeueOutputBuffer(info, 2_000);
            if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) formats[video ? 0 : 1] = c.getOutputFormat();
            if (o < 0) continue;
            if (info.size > 0 && (info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                byte[] b = new byte[info.size];
                c.getOutputBuffer(o).position(info.offset).get(b);
                out.add(new Sample(video, !video || (info.flags & MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0, info.presentationTimeUs, b));
            }
            c.releaseOutputBuffer(o, false);
            if ((info.flags & MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break;
        }
        c.stop();
        c.release();
        return out;
    }

    static byte[] picture(int n, int count) {
        byte[] p = new byte[W * H * 3 / 2];
        int bar = (int) ((long) n * (W - 16) / count);
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++)
            p[y * W + x] = (byte) (x >= bar && x < bar + 16 ? 235 : x < bar ? 110 : 60);
        java.util.Arrays.fill(p, W * H, p.length, (byte) 128);
        return p;
    }

    static byte[] join(ByteBuffer a, ByteBuffer b) {
        byte[] r = new byte[a.remaining() + b.remaining()];
        int n = a.remaining();
        a.duplicate().get(r, 0, n);
        b.duplicate().get(r, n, r.length - n);
        return r;
    }
}
