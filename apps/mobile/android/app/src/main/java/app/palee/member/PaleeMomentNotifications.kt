package app.palee.member

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.capacitorjs.plugins.pushnotifications.MessagingService
import com.getcapacitor.CapConfig
import com.google.firebase.messaging.RemoteMessage
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

/**
 * ADR-850 «Πριν & μετά το τμήμα» on Android: the pushes with buttons
 * («Check-in», «Αργώ λίγο», 😕 🙂 🔥) arrive as data only, so the app shows
 * them itself, with their buttons, even when it is closed. Every other push
 * goes on to @capacitor/push-notifications as before.
 */
class PaleeMessagingService : MessagingService() {
    override fun onMessageReceived(remoteMessage: RemoteMessage) {
        val data = remoteMessage.data
        if (data.containsKey(PaleeMomentNotifications.ACTIONS) && data.containsKey(PaleeMomentNotifications.TOKEN)) {
            PaleeMomentNotifications.show(applicationContext, PaleeMomentNotifications.Moment.fromData(data))
        }
        super.onMessageReceived(remoteMessage)
    }
}

object PaleeMomentNotifications {
    const val ACTIONS = "palee_actions"
    const val TOKEN = "palee_action_token"
    private const val ENDPOINT = "/api/public/class-moments/actions"

    /** One notification with buttons: the push, or what a button answered. */
    data class Moment(
        val title: String,
        val body: String,
        val url: String?,
        val notificationId: String?,
        val tag: String?,
        val token: String,
        val actions: List<Pair<String, String>>,
    ) {
        /** The same number for the push and its answers, so an answer replaces it. */
        val androidId: Int get() = (tag ?: notificationId ?: token).hashCode()

        fun toExtras(intent: Intent): Intent = intent
            .putExtra("title", title)
            .putExtra("body", body)
            .putExtra("url", url)
            .putExtra("notification_id", notificationId)
            .putExtra("tag", tag)
            .putExtra("token", token)

        companion object {
            fun fromData(data: Map<String, String>) = Moment(
                title = data["palee_title"] ?: "Palee",
                body = data["palee_body"] ?: "",
                url = data["url"],
                notificationId = data["notification_id"],
                tag = data["palee_tag"],
                token = data[TOKEN] ?: "",
                actions = parseActions(data[ACTIONS]),
            )

            fun fromIntent(intent: Intent) = Moment(
                title = intent.getStringExtra("title") ?: "Palee",
                body = intent.getStringExtra("body") ?: "",
                url = intent.getStringExtra("url"),
                notificationId = intent.getStringExtra("notification_id"),
                tag = intent.getStringExtra("tag"),
                token = intent.getStringExtra("token") ?: "",
                actions = emptyList(),
            )
        }
    }

    fun parseActions(json: String?): List<Pair<String, String>> {
        if (json.isNullOrEmpty()) return emptyList()
        return try {
            val array = JSONArray(json)
            (0 until array.length()).mapNotNull { index ->
                val item = array.optJSONObject(index) ?: return@mapNotNull null
                val action = item.optString("action")
                val title = item.optString("title")
                if (action.isEmpty() || title.isEmpty()) null else action to title
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun show(context: Context, moment: Moment) {
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) return
        val id = moment.androidId
        val builder = NotificationCompat.Builder(context, context.getString(R.string.palee_push_channel_id))
            .setSmallIcon(R.drawable.ic_stat_palee)
            .setColor(ContextCompat.getColor(context, R.color.palee_primary))
            .setContentTitle(moment.title)
            .setContentText(moment.body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(moment.body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setContentIntent(openApp(context, moment, id))

        moment.actions.forEachIndexed { index, (action, title) ->
            // «Γράψε πώς πήγε» opens the class's entry; the others answer without opening Palee.
            val intent = if (action == "write") openApp(context, moment, id + index + 1) else answer(context, moment, action, id + index + 1)
            builder.addAction(0, title, intent)
        }

        try {
            manager.notify(id, builder.build())
        } catch (_: SecurityException) {
            // Notifications were turned off for the app.
        }
    }

    /** Opens Palee at the moment's link, the way @capacitor/push-notifications reports a tapped push. */
    private fun openApp(context: Context, moment: Moment, requestCode: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("google.message_id", "palee-moment-$requestCode")
        moment.url?.let { intent.putExtra("url", it) }
        moment.notificationId?.let { intent.putExtra("notification_id", it) }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun answer(context: Context, moment: Moment, action: String, requestCode: Int): PendingIntent {
        val intent = moment.toExtras(Intent(context, PaleeMomentActionReceiver::class.java)).putExtra("action", action)
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /**
     * Sends the button to Palee and shows its answer in place of the push.
     * Without an answer the push comes back without buttons: a tap opens Palee.
     */
    fun send(context: Context, moment: Moment, action: String) {
        val next = try {
            val base = CapConfig.loadDefault(context).serverUrl?.trimEnd('/') ?: throw IllegalStateException("no server url")
            val connection = (URL(base + ENDPOINT).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 10_000
                readTimeout = 10_000
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("Accept", "application/json")
            }
            val body = JSONObject()
                .put("token", moment.token)
                .put("action", action)
                .put("notification_id", moment.notificationId ?: JSONObject.NULL)
            connection.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
            if (connection.responseCode !in 200..299) throw IllegalStateException("HTTP ${connection.responseCode}")
            val answer = JSONObject(connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() })
            connection.disconnect()
            moment.copy(
                title = answer.optString("title", moment.title),
                body = answer.optString("body", ""),
                url = answer.optString("url").ifEmpty { moment.url },
                actions = parseActions(answer.optJSONArray("actions")?.toString()),
            )
        } catch (_: Exception) {
            moment.copy(actions = emptyList())
        }
        show(context, next)
    }
}

/** A button of a «Πριν & μετά το τμήμα» push, answered in the background. */
class PaleeMomentActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.getStringExtra("action") ?: return
        val moment = PaleeMomentNotifications.Moment.fromIntent(intent)
        if (moment.token.isEmpty()) return
        val pending = goAsync()
        thread {
            try {
                PaleeMomentNotifications.send(context.applicationContext, moment, action)
            } finally {
                pending.finish()
            }
        }
    }
}
