package com.himi.syncwatch.asr

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.IBinder
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * 700：AI 听译音频采集（安卓）——AudioPlaybackCapture 系统混音
 * （simul 同款验证路线；不动内核）。
 *
 * 流程：`start` → MediaProjection 授权弹窗（首次一次）→ 前台服务
 * （mediaProjection 类型，安卓 14+ 强制）→ AudioRecord 混音采集
 * 16k 单声道 PCM → EventChannel `himi_asr_audio/frames` 喂 Dart。
 *
 * 拒绝授权 → `start` 报 `denied`；安卓 10 以下 → `unsupported`。
 */
class HimiAsrCaptureChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    companion object {
        const val METHOD_CHANNEL = "himi_asr_audio"
        const val EVENT_CHANNEL = "himi_asr_audio/frames"
        const val REQ_PROJECTION = 0xA17
    }

    private val method = MethodChannel(messenger, METHOD_CHANNEL)
    private val events = EventChannel(messenger, EVENT_CHANNEL)
    private var pendingResult: MethodChannel.Result? = null

    init {
        method.setMethodCallHandler(this)
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
                HimiAsrCaptureService.frameSink = sink
            }

            override fun onCancel(arguments: Any?) {
                HimiAsrCaptureService.frameSink = null
            }
        })
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> startCapture(result)
            "stop" -> {
                stopCapture()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun startCapture(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.error("unsupported", "Android 10 以上才支持系统混音采集", null)
            return
        }
        if (HimiAsrCaptureService.capturing) {
            result.success(null)
            return
        }
        val mpm = activity.getSystemService(Context.MEDIA_PROJECTION_SERVICE)
            as MediaProjectionManager
        pendingResult = result
        activity.startActivityForResult(mpm.createScreenCaptureIntent(), REQ_PROJECTION)
    }

    private fun stopCapture() {
        activity.stopService(Intent(activity, HimiAsrCaptureService::class.java))
    }

    /** 授权弹窗结果（MainActivity.onActivityResult 转发）。 */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQ_PROJECTION) return
        val res = pendingResult ?: return
        pendingResult = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            res.error("denied", "用户拒绝了音频采集授权", null)
            return
        }
        HimiAsrCaptureService.start(activity, resultCode, data)
        res.success(null)
    }
}

/**
 * 采集前台服务：mediaProjection 类型（安卓 14+ 强制），AudioRecord 混音
 * 采集循环跑在本服务线程；帧经 [frameSink]（通道层注入）推给 Dart。
 */
class HimiAsrCaptureService : Service() {
    companion object {
        @Volatile
        var frameSink: EventChannel.EventSink? = null

        @Volatile
        var capturing: Boolean = false

        private const val NOTIF_ID = 700_01
        private const val CHANNEL_ID = "himi_asr_capture"

        fun start(context: Context, resultCode: Int, data: Intent) {
            val intent = Intent(context, HimiAsrCaptureService::class.java)
                .putExtra("resultCode", resultCode)
                .putExtra("data", data)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }
    }

    private var projection: MediaProjection? = null
    private var record: AudioRecord? = null
    private var worker: Thread? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForegroundWithNotification()
        val resultCode = intent?.getIntExtra("resultCode", Activity.RESULT_CANCELED)
            ?: Activity.RESULT_CANCELED
        @Suppress("DEPRECATION")
        val data: Intent? = intent?.getParcelableExtra("data")
        if (resultCode != Activity.RESULT_OK || data == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        startCapture(resultCode, data)
        return START_NOT_STICKY
    }

    private fun startForegroundWithNotification() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                nm.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        "AI 听译音频采集",
                        NotificationManager.IMPORTANCE_LOW,
                    ),
                )
            }
        }
        val notif: Notification = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
            .setContentTitle("AI 听译已开启")
            .setContentText("正在采集播放声音用于实时听译")
            .setSmallIcon(android.R.drawable.ic_btn_speak_now)
            .build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(NOTIF_ID, notif)
        }
    }

    private fun startCapture(resultCode: Int, data: Intent) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            stopSelf()
            return
        }
        val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val proj = mpm.getMediaProjection(resultCode, data) ?: run {
            stopSelf()
            return
        }
        projection = proj
        // 安卓 14+：必须注册回调，否则系统回收投影。
        proj.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() {
                stopSelf()
            }
        }, null)

        val config = AudioPlaybackCaptureConfiguration.Builder(proj)
            .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
            .addMatchingUsage(AudioAttributes.USAGE_GAME)
            .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
            .build()
        val format = AudioFormat.Builder()
            .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
            .setSampleRate(16000)
            .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
            .build()
        val bufBytes = 2048 * 2 // 2048 采样余量
        val rec = AudioRecord.Builder()
            .setAudioFormat(format)
            .setBufferSizeInBytes(bufBytes)
            .setAudioPlaybackCaptureConfig(config)
            .build()
        record = rec
        capturing = true
        worker = Thread {
            val buf = ShortArray(1024)
            rec.startRecording()
            try {
                while (capturing && !Thread.currentThread().isInterrupted) {
                    val n = rec.read(buf, 0, buf.size)
                    if (n <= 0) continue
                    val out = FloatArray(n)
                    for (i in 0 until n) out[i] = buf[i] / 32768f
                    frameSink?.success(out)
                }
            } catch (_: Throwable) {
            }
        }.also { it.start() }
    }

    override fun onDestroy() {
        capturing = false
        worker?.interrupt()
        worker = null
        try {
            record?.stop()
        } catch (_: Throwable) {
        }
        record?.release()
        record = null
        projection?.stop()
        projection = null
        super.onDestroy()
    }
}

/**
 * 700：ASR 模型解包（随包分发）：APK `assets/models/*` → 应用支持目录
 * （写 `.ok` 标记幂等；缺文件 = 构建前没跑 `scripts/fetch_asr_models.py`）。
 */
class HimiAsrModelsChannel(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "himi_asr_models"
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "copyTo") {
            result.notImplemented()
            return
        }
        val target = call.argument<String>("target")
        if (target == null) {
            result.error("badArgs", "target 缺失", null)
            return
        }
        try {
            val dir = File(target)
            dir.mkdirs()
            val names = context.assets.list("models")?.toList().orEmpty()
            if (names.isEmpty()) {
                result.error("missing", "assets/models 为空（构建前跑 scripts/fetch_asr_models.py）", null)
                return
            }
            for (name in names) {
                context.assets.open("models/$name").use { input ->
                    File(dir, name).outputStream().use { output -> input.copyTo(output) }
                }
            }
            File(dir, ".ok").writeText("ok")
            result.success(null)
        } catch (t: Throwable) {
            result.error("copyFailed", t.message, null)
        }
    }
}
