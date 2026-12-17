package com.parking.parking

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var notificationText = ""
    private var pressureResult: MethodChannel.Result? = null
    private var listener: SensorEventListener? = null
    private val handler = Handler(Looper.getMainLooper())
    private val manager get() = getSystemService(SENSOR_SERVICE) as SensorManager
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "com.parking.parking/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pressure" -> measure(result)
                    "notify" -> {
                        if (pending != null) { result.error("BUSY", "Permission pending", null) }
                        else {
                            notificationText = call.argument<String>("text") ?: "주차 위치"
                            if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                pending = result
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 404)
                            } else result.success(showParking())
                        }
                    }
                    "cancelNotification" -> {
                        (getSystemService(NOTIFICATION_SERVICE) as NotificationManager).cancel(100)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
    private fun finishPressure(value: Double?) {
        val r = pressureResult ?: return
        pressureResult = null
        listener?.let { manager.unregisterListener(it) }; listener = null
        r.success(value)
    }
    private fun measure(result: MethodChannel.Result) {
        if (pressureResult != null) { result.error("BUSY", "Sensor busy", null); return }
        val sensor = manager.getDefaultSensor(Sensor.TYPE_PRESSURE)
        if (sensor == null) { result.success(null); return }
        pressureResult = result
        listener = object : SensorEventListener {
            override fun onAccuracyChanged(s: Sensor?, a: Int) {}
            override fun onSensorChanged(e: SensorEvent) {
                val value = e.values[0].toDouble()
                if (value.isFinite() && value > 0) finishPressure(value)
            }
        }
        try {
            if (!manager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_NORMAL)) finishPressure(null)
            handler.postDelayed({ if (pressureResult === result) finishPressure(null) }, 4000)
        } catch (_: Exception) { finishPressure(null) }
    }
    private fun showParking(): Boolean {
        val nm = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 24 && !nm.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel("parking", "주차 위치", NotificationManager.IMPORTANCE_DEFAULT))
            if (nm.getNotificationChannel("parking").importance == NotificationManager.IMPORTANCE_NONE) return false
        }
        val intent = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val pi = PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, "parking") else Notification.Builder(this)
        nm.notify(100, builder.setSmallIcon(com.parking.parking.R.drawable.ic_parking_notification)
            .setContentTitle("내 차 주차 위치").setContentText(notificationText)
            .setContentIntent(pi).setAutoCancel(true).build())
        return true
    }
    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        if (code == 404) {
            val r = pending; pending = null
            r?.success(grants.isNotEmpty() && grants[0] == PackageManager.PERMISSION_GRANTED && showParking())
        }
    }
    override fun onDestroy() {
        finishPressure(null)
        pending?.success(false); pending = null
        handler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }
}
