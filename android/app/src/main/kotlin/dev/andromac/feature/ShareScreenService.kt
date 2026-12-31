// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

package dev.andromac.feature

import android.app.Activity
import android.app.Service
import android.content.*
import android.content.pm.ServiceInfo
import android.content.res.Configuration
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.*
import android.util.DisplayMetrics
import android.view.Surface
import android.view.WindowManager
import dev.andromac.core.Link
import dev.andromac.core.ScreenPacket
import dev.andromac.core.Session
import dev.andromac.core.Store
import java.net.Socket
import java.util.concurrent.ArrayBlockingQueue
import kotlin.concurrent.thread
import kotlin.math.roundToInt
import org.json.JSONObject

/** The foreground service exists only for a single MediaProjection grant. */
class ShareScreenService : Service() {
    private lateinit var request: ScreenRequest
    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    @Volatile private var encoder: MediaCodec? = null
    private var surface: Surface? = null
    private val codecThread = HandlerThread("screen-encoder")
    private val socket = Socket()
    private val packets = ArrayBlockingQueue<ByteArray>(3)
    private var sender: Thread? = null
    private var stopped = false
    var width = 0
        private set
    var height = 0
        private set
    var revision = 0
        private set
    var ready = false
        private set

    override fun onBind(intent: Intent?) = null

    private val screenOff = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context, intent: Intent) { request.finish(this@ShareScreenService) }
    }

    private val projectionEvents = object : MediaProjection.Callback() {
        override fun onStop() { request.finish(this@ShareScreenService) }
        override fun onCapturedContentVisibilityChanged(isVisible: Boolean) {
            if (!isVisible && !stopped && request.control) request.viewOnly(this@ShareScreenService)
        }
        override fun onCapturedContentResize(width: Int, height: Int) {
            if (!stopped && width > 0 && height > 0) resize(width, height)
        }
    }

    @Suppress("DEPRECATION")
    private fun screen(): Pair<Int, Int> {
        val wm = getSystemService(WindowManager::class.java)
        if (Build.VERSION.SDK_INT >= 30) {
            val bounds = wm.maximumWindowMetrics.bounds
            return bounds.width() to bounds.height()
        }
        val dm = DisplayMetrics()
        wm.defaultDisplay.getRealMetrics(dm)
        return dm.widthPixels to dm.heightPixels
    }

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent, flags: Int, startId: Int): Int {
        val offer = ScreenShare.request
        if (offer == null || offer.id != intent.getStringExtra("id") || !offer.sharing) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        request = offer
        offer.service = this
        codecThread.start()
        registerReceiver(screenOff, IntentFilter(Intent.ACTION_SCREEN_OFF))
        try {
            startForeground(ScreenShare.NOTICE, offer.notification(this), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
            val grant = requireNotNull(intent.getParcelableExtra<Intent>("grant"))
            projection = checkNotNull(getSystemService(MediaProjectionManager::class.java)
                .getMediaProjection(Activity.RESULT_OK, grant)).also {
                it.registerCallback(projectionEvents, Handler(mainLooper))
            }
            val (w, h) = screen()
            resize(w, h, initial = true)
            if (!stopped) sender = thread(name = "screen-send") { stream(offer) }
        } catch (_: RuntimeException) {
            offer.finish(this, "failed")
        }
        return START_NOT_STICKY
    }

    /** Reuse the route, peer pin and protocol of the authenticated control connection. */
    private fun stream(offer: ScreenRequest) {
        try {
            val store = Store(this)
            val (priv, pub) = store.identity()
            offer.network?.bindSocket(socket)
            socket.tcpNoDelay = true
            socket.connect(offer.address, 6000)
            socket.soTimeout = 10000
            Session.connect(socket, priv, pub, offer.name, offer.link.suite, store::secretOf) {
                offer.link.peerStaticPub
            }.use { video ->
                check(Link.isCurrent(offer.link))
                video.send(JSONObject().put("t","screen_video").put("id",offer.id))
                while (!Thread.currentThread().isInterrupted) video.sendFrame(packets.take())
            }
        } catch (_: Exception) {
            mainExecutor.execute { offer.finish(this, "failed") }
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        if (stopped || display == null) return
        if (Build.VERSION.SDK_INT < 34) {
            val (w,h) = screen()
            resize(w,h)
        } else if (screen() != (width to height)) {
            ready = false
            ScreenInputService.active?.reset()
        }
    }

    private fun resize(w: Int, h: Int, initial: Boolean = false) {
        val sameDisplay = screen() == (w to h)
        ready = sameDisplay && (!initial || Build.VERSION.SDK_INT < 34)
        if (request.control && !sameDisplay) request.viewOnly(this)
        if (w == width && h == height) {
            if (ready && request.control) request.state("control")
            return
        }
        ScreenInputService.active?.reset()
        width = w
        height = h
        val rev = ++revision
        val scale = minOf(1.0, 720.0 / minOf(w,h), 1600.0 / maxOf(w,h))
        val videoWidth = (w * scale / 2).roundToInt() * 2
        val videoHeight = (h * scale / 2).roundToInt() * 2
        val dpi = resources.displayMetrics.densityDpi
        try {
            display?.surface = null
            releaseEncoder()
            val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, videoWidth, videoHeight).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_FRAME_RATE, 30)
                setFloat(MediaFormat.KEY_MAX_FPS_TO_ENCODER, 30f)
                setInteger(MediaFormat.KEY_BIT_RATE, 3_000_000)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
                setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0)
            }
            val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
            encoder = codec
            codec.setCallback(Output(rev,videoWidth,videoHeight), Handler(codecThread.looper))
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            surface = codec.createInputSurface()
            codec.start()
            val live = display
            if (live == null) {
                display = checkNotNull(projection!!.createVirtualDisplay("AshuiLink", videoWidth,videoHeight,dpi,
                    DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, surface,null,null))
            } else {
                live.resize(videoWidth,videoHeight,dpi)
                live.surface = surface
            }
            request.state(if (ready && request.control) "control" else "view")
        } catch (_: Exception) {
            request.finish(this, "failed")
        }
    }

    private inner class Output(val epoch: Int, val w: Int, val h: Int) : MediaCodec.Callback() {
        private var config = emptyList<ByteArray>()
        private var needKey = true
        override fun onInputBufferAvailable(codec: MediaCodec, index: Int) = Unit
        override fun onError(codec: MediaCodec, error: MediaCodec.CodecException) {
            mainExecutor.execute { if (codec === encoder) request.finish(this@ShareScreenService, "failed") }
        }
        override fun onOutputFormatChanged(codec: MediaCodec, format: MediaFormat) {
            config = listOfNotNull("csd-0","csd-1").mapNotNull { name ->
                format.getByteBuffer(name)?.let { buffer -> ByteArray(buffer.remaining()).also { buffer.get(it) } }
            }
        }

        override fun onOutputBufferAvailable(codec: MediaCodec, index: Int, info: MediaCodec.BufferInfo) {
            if (codec !== encoder) return
            try {
                val key = info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0
                if (info.size == 0 || info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0 || needKey && !key) return
                val data = ByteArray(info.size)
                codec.getOutputBuffer(index)!!.get(data)
                val packet = ScreenPacket.encode(epoch,w,h,if (key) config else emptyList(),data)
                if (packet.size >= Session.MAX_FRAME - 16 || !packets.offer(packet)) {
                    packets.clear()
                    needKey = true
                    codec.setParameters(Bundle().apply { putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0) })
                } else needKey = false
            } catch (_: IllegalStateException) {
                mainExecutor.execute { if (codec === encoder) request.finish(this@ShareScreenService, "failed") }
            } finally {
                if (codec === encoder) {
                    val _ = runCatching { codec.releaseOutputBuffer(index, false) }
                }
            }
        }
    }

    private fun releaseEncoder() {
        val old = encoder
        encoder = null
        old?.release()
        surface?.release()
        surface = null
        packets.clear()
    }

    fun shutdown() {
        if (stopped) return
        stopped = true
        ready = false
        unregisterReceiver(screenOff)
        sender?.interrupt()
        socket.close()
        projection?.unregisterCallback(projectionEvents)
        display?.release()
        releaseEncoder()
        codecThread.quitSafely()
        projection?.stop()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        if (::request.isInitialized) request.finish(this)
        super.onDestroy()
    }
}
