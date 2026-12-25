package de.sofa.android.player

import android.media.MediaCodecList

/** The codecs this device decodes, best first, as `POST /play` wants them (docs/api.md "Playing: formats"). */
object Formats {
    /** AV1 and HEVC only where the chip decodes them; H.264 and AAC every Android has. */
    val preferred: List<String> by lazy {
        val hardware = MediaCodecList(MediaCodecList.REGULAR_CODECS).codecInfos
            .filter { !it.isEncoder && it.isHardwareAccelerated }.flatMap { it.supportedTypes.asList() }.map { it.lowercase() }
        listOfNotNull("av01".takeIf { "video/av01" in hardware }, "hvc1".takeIf { "video/hevc" in hardware }, "avc1", "mp4a")
    }
}
