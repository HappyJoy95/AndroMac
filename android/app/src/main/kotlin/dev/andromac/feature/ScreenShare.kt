// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.

package dev.andromac.feature

import android.app.*
import android.content.*
import android.media.projection.MediaProjectionConfig
import android.media.projection.MediaProjectionManager
import android.net.Network
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.WindowManager
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import dev.andromac.BuildConfig
import dev.andromac.R
import dev.andromac.core.Link
import dev.andromac.core.ScreenPacket
import dev.andromac.core.Session
import dev.andromac.core.Store
import dev.andromac.ui.theme.setAndroMacContent
import java.net.Socket
import java.net.SocketAddress
import org.json.JSONObject

/** A grant belongs to one foreground interaction and one existing, paired Mac connection. */
class ScreenRequest(val id: String, val name: String, val link: Session, val address: SocketAddress, val network: Network?) {
    var sharing by mutableStateOf(false)
    var control by mutableStateOf(false)
    var service: ShareScreenService? = null

    fun intent(ctx: Context) = Intent(ctx, ShareScreenActivity::class.java)
        .putExtra("id", id).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)

    fun state(status: String) {
        if (Link.isCurrent(link)) Link.send(JSONObject().put("t", "screen_state").put("id", id).put("state", status))
    }

    fun notification(ctx: Context): Notification {
        val nm = ctx.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("screen_share", ctx.getString(R.string.share_channel), NotificationManager.IMPORTANCE_HIGH))
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val builder = Notification.Builder(ctx, "screen_share")
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(ctx.getString(if (sharing) R.string.share_active else R.string.share_request, name))
            .setContentIntent(PendingIntent.getActivity(ctx, id.hashCode(), intent(ctx), flags))
            .setVisibility(Notification.VISIBILITY_PRIVATE).setOngoing(true).setOnlyAlertOnce(true)
        if (sharing && Build.VERSION.SDK_INT >= 31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        fun action(tag: String, title: Int) {
            val i = Intent(ctx, EndShareReceiver::class.java).setAction(tag).putExtra("id", id)
            builder.addAction(Notification.Action.Builder(null as android.graphics.drawable.Icon?, ctx.getString(title),
                PendingIntent.getBroadcast(ctx, id.hashCode(), i, flags)).build())
        }
        if (control) action("view", R.string.share_stop_control)
        action("end", if (sharing) R.string.share_end else R.string.share_decline)
        return builder.build()
    }

    fun viewOnly(ctx: Context) {
        control = false
        ScreenInputService.active?.reset()
        state("view")
        ctx.getSystemService(NotificationManager::class.java).notify(ScreenShare.NOTICE, notification(ctx))
    }

    fun finish(ctx: Context, status: String = "ended") {
        if (ScreenShare.request !== this) return
        ScreenShare.request = null
        control = false
        ScreenInputService.active?.reset()
        service?.shutdown()
        ctx.getSystemService(NotificationManager::class.java).cancel(ScreenShare.NOTICE)
        state(status)
        Updater.transferEnded()
    }
}

/** The link thread posts these events to the main looper, as do system callbacks. */
object ScreenShare {
    const val NOTICE = 21091
    var request by mutableStateOf<ScreenRequest?>(null)
        internal set

    fun detached(ctx: Context, link: Session) {
        request?.takeIf { it.link === link }?.finish(ctx)
    }

    fun receive(ctx: Context, link: Session, socket: Socket, network: Network?, msg: JSONObject) {
        if (!Link.isCurrent(link)) return
        val id = msg.optString("id")
        val current = request
        when (msg.optString("t")) {
            "screen_request" -> {
                if (id.length != 36 || current?.sharing == true) return
                current?.finish(ctx)
                val offer = ScreenRequest(id, Store(ctx).pairedName, link, socket.remoteSocketAddress, network)
                request = offer
                ctx.getSystemService(NotificationManager::class.java).notify(NOTICE, offer.notification(ctx))
                Handler(Looper.getMainLooper()).postDelayed({
                    if (!offer.sharing) offer.finish(ctx, "expired")
                }, 120_000)
            }
            "screen_stop" -> current?.takeIf { it.id == id }?.finish(ctx)
            "screen_input" -> {
                val service = current?.service ?: return
                if (current.link !== link || !ScreenPacket.allows(current.id, service.revision, current.control && service.ready,
                        id, msg.optInt("rev", -1))) return
                val x = msg.optDouble("x")
                val y = msg.optDouble("y")
                if (!(x >= 0 && x < 1 && y >= 0 && y < 1)) return
                ScreenInputService.active?.input(msg.optString("op"), (x * service.width).toFloat(), (y * service.height).toFloat())
            }
        }
    }
}

class EndShareReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val req = ScreenShare.request?.takeIf { it.id == intent.getStringExtra("id") } ?: return
        if (intent.action == "view") req.viewOnly(context) else req.finish(context)
    }
}

class ShareScreenActivity : ComponentActivity() {
    private var wantsControl = false
    private var asking by mutableStateOf(false)
    private val capture = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val request = ScreenShare.request?.takeIf { it.id == intent.getStringExtra("id") && !it.sharing }
        if (request != null) {
            if (result.resultCode == RESULT_OK && result.data != null) {
                request.sharing = true
                request.control = wantsControl && ScreenInputService.active != null
                try {
                    startForegroundService(Intent(this, ShareScreenService::class.java)
                        .putExtra("id", request.id).putExtra("grant", result.data))
                } catch (_: RuntimeException) {
                    request.finish(this, "failed")
                    Toast.makeText(this, R.string.share_error, Toast.LENGTH_SHORT).show()
                }
            } else request.finish(this, "declined")
        }
        finish()
    }

    private fun start(control: Boolean) {
        wantsControl = control
        asking = true
        val manager = getSystemService(MediaProjectionManager::class.java)
        val prompt = if (control && Build.VERSION.SDK_INT >= 34) {
            manager.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay())
        } else manager.createScreenCaptureIntent()
        capture.launch(prompt)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        wantsControl = savedInstanceState?.getBoolean("control") ?: false
        asking = savedInstanceState?.getBoolean("asking") ?: false
        setAndroMacContent {
            val req = ScreenShare.request
            if (req == null || req.id != intent.getStringExtra("id")) {
                LaunchedEffect(Unit) { finish() }
                return@setAndroMacContent
            }
            BackHandler {
                if (!req.sharing && !asking) req.finish(this, "declined")
                finish()
            }
            Surface(Modifier.fillMaxSize()) {
                Column(Modifier.fillMaxSize().safeDrawingPadding().verticalScroll(rememberScrollState()).padding(24.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically)) {
                    Text(stringResource(if (req.sharing) R.string.share_active else R.string.share_request, req.name),
                        style = MaterialTheme.typography.headlineSmall)
                    if (req.sharing) {
                        if (req.control) OutlinedButton({ req.viewOnly(this@ShareScreenActivity) }, Modifier.fillMaxWidth()) {
                            Text(stringResource(R.string.share_stop_control))
                        }
                        Button({ req.finish(this@ShareScreenActivity) }, Modifier.fillMaxWidth()) { Text(stringResource(R.string.share_end)) }
                    } else if (!asking) {
                        Text(stringResource(R.string.share_hint))
                        Button({ start(false) }, Modifier.fillMaxWidth()) { Text(stringResource(R.string.share_view)) }
                        if (!BuildConfig.FROM_PLAY) {
                            val granted = ScreenInputService.active != null
                            Text(stringResource(R.string.share_touch_hint), style = MaterialTheme.typography.bodyMedium)
                            OutlinedButton({
                                if (granted) start(true) else startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                            }, Modifier.fillMaxWidth()) {
                                Text(stringResource(if (granted) R.string.share_control else R.string.share_enable))
                            }
                        }
                        TextButton({ req.finish(this@ShareScreenActivity, "declined") }) { Text(stringResource(R.string.share_decline)) }
                    }
                }
            }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        outState.putBoolean("control", wantsControl)
        outState.putBoolean("asking", asking)
        super.onSaveInstanceState(outState)
    }
}
