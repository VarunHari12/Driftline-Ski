package com.maxkendall.skitracker

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Same RGBA contract as the iOS writer. One frame in flight; timestamps come
 * from the replay clock rather than rendering speed. No Photos permission. */
internal class RideMovie(messenger: BinaryMessenger, private val cache: File) {
    private val channel = MethodChannel(messenger, "driftline/movie")
    private val worker = Executors.newSingleThreadExecutor()
    private val width = 720
    private val height = 1280
    private var codec: MediaCodec? = null
    private var muxer: MediaMuxer? = null
    private var output: File? = null
    private var track = -1
    private var rate = 0
    private var frames = 0
    private var written = 0
    private var expected = 0

    init {
        channel.setMethodCallHandler { call, result ->
            worker.execute {
                try {
                    when (call.method) {
                        "begin" -> begin(call.arguments as String, 30, 360)
                        "begin60" -> begin(call.arguments as String, 60, 720)
                        "beginRun" -> begin(call.argument<String>("path")!!,
                            call.argument<Int>("fps")!!, call.argument<Int>("count")!!)
                        "frame" -> push(call.arguments as ByteArray)
                        "end" -> {
                            check(frames == expected && expected > 0)
                            push(null)
                            check(track >= 0 && written == expected) { "Missing video frames" }
                            muxer!!.stop()
                            clear(false)
                        }
                        "cancel" -> clear(true)
                        else -> { result.notImplemented(); return@execute }
                    }
                    result.success(null)
                } catch (e: Exception) {
                    clear(true)
                    result.error("movie", e.message ?: "Try a 30 fps clip", null)
                }
            }
        }
    }
    fun dispose() {
        channel.setMethodCallHandler(null)
        worker.execute { clear(true) }
        worker.shutdown()
    }
    private fun clear(delete: Boolean) {
        runCatching { codec?.release() }
        runCatching { muxer?.release() }
        if (delete) output?.delete()
        codec = null; muxer = null; output = null
        track = -1; expected = 0; frames = 0; written = 0
    }
    private fun begin(path: String, fps: Int, count: Int) {
        val file = File(path).canonicalFile
        require(file.parentFile == cache.canonicalFile && file.name.startsWith("DRIFT-") && file.extension == "mp4")
        require(count > 0 && (fps == 30 || fps == 60))
        clear(true)
        check(file.createNewFile())
        output = file; expected = count; rate = fps
        val config = MediaFormat.createVideoFormat("video/avc",width,height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
            setInteger(MediaFormat.KEY_FRAME_RATE,fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL,1)
            setInteger(MediaFormat.KEY_BIT_RATE,if (fps == 60) 12000000 else 5000000)
            setInteger(MediaFormat.KEY_COLOR_STANDARD,MediaFormat.COLOR_STANDARD_BT601_NTSC)
            setInteger(MediaFormat.KEY_COLOR_RANGE,MediaFormat.COLOR_RANGE_LIMITED)
        }
        val encoder = MediaCodec.createEncoderByType("video/avc")
        codec = encoder
        encoder.configure(config,null,null,MediaCodec.CONFIGURE_FLAG_ENCODE)
        muxer = MediaMuxer(path,MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        encoder.start()
    }
    private fun push(rgba: ByteArray?) {
        val c = checkNotNull(codec)
        val until = SystemClock.elapsedRealtime() + 15000
        var index: Int
        while (true) {
            drain(c,false,until)
            index = c.dequeueInputBuffer(10000)
            if (index >= 0) break
            check(SystemClock.elapsedRealtime() < until) { "Encoder busy" }
        }
        val pts = frames * 1000000L / rate
        if (rgba == null) {
            c.queueInputBuffer(index,0,0,pts,MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            drain(c,true,until)
            return
        }
        require(frames < expected && rgba.size == width*height*4)
        val image = checkNotNull(c.getInputImage(index)) { "No YUV encoder input" }
        val (y,u,v) = image.planes
        val yy=y.buffer; val uu=u.buffer; val vv=v.buffer
        val ys=y.rowStride; val us=u.rowStride; val vs=v.rowStride
        val yp=y.pixelStride; val up=u.pixelStride; val vp=v.pixelStride
        var i = 0
        // Limited range BT.601. Respect the device's row padding and shared UV planes.
        for (row in 0 until height) {
            for (col in 0 until width) {
                val r=rgba[i].toInt() and 255; val g=rgba[i+1].toInt() and 255; val b=rgba[i+2].toInt() and 255
                yy.put(row*ys+col*yp,(((66*r+129*g+25*b+128) shr 8)+16).toByte())
                if (((row or col) and 1)==0) {
                    uu.put(row/2*us+col/2*up,(((-38*r-74*g+112*b+128) shr 8)+128).toByte())
                    vv.put(row/2*vs+col/2*vp,(((112*r-94*g-18*b+128) shr 8)+128).toByte())
                }
                i+=4
            }
        }
        c.queueInputBuffer(index,0,width*height*3/2,pts,0)
        frames++
    }
    private fun drain(c: MediaCodec, flush: Boolean, until: Long) {
        val info=MediaCodec.BufferInfo()
        val mux=checkNotNull(muxer)
        while (true) {
            check(SystemClock.elapsedRealtime() < until) { "Encoder timeout" }
            val i=c.dequeueOutputBuffer(info,if (flush) 10000L else 0L)
            when {
                i == MediaCodec.INFO_TRY_AGAIN_LATER -> if (!flush) return
                i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    check(track < 0); track=mux.addTrack(c.outputFormat); mux.start()
                }
                i >= 0 -> {
                    try {
                        if (info.size>0 && (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG)==0) {
                            mux.writeSampleData(track,checkNotNull(c.getOutputBuffer(i)),info)
                            written++
                        }
                    } finally { c.releaseOutputBuffer(i,false) }
                    if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM)!=0) return
                }
            }
        }
    }
}
