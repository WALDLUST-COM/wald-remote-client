package com.carriez.flutter_hbb

import android.app.Activity
import android.app.ActivityManager
import android.content.Intent
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log

class PermissionRequestTransparentActivity: Activity() {
    private val logTag = "permissionRequest"

    // Waldlust(DSK-02): 서비스가 띄운 동의 창은 답이 올 때까지 자동 승인을 되풀이해 켠다. 요청할 때 한 번(20초)만 켜면 부팅이 느린
    // 셋톱박스에서 도우미 접근성이나 동의 창이 그 뒤에 떠, 누가 원격으로 접속할 때까지 창이 매장 화면을 가린다.
    // 동의 창은 다른 앱 위에 뜨는 시스템 창이라, 매장 앱이 앞에 와서 이 화면이 멈춰도(onStop) 그대로 떠 있다. 그래서 이 화면이 보이는지가
    // 아니라 동의 창이 열려 있는지(consentOpen)로 되풀이를 정하고 10분까지만 한다 — 다른 시스템 창을 잘못 누르지 않게.
    private val autoAccept by lazy { intent.getBooleanExtra(EXT_WALD_AUTO_ACCEPT, false) }
    private val acceptHandler = Handler(Looper.getMainLooper())
    private var acceptUntil = 0L
    private var visible = false
    private val acceptExpire = Runnable { InputService.autoAcceptProjection = false }
    private val acceptRetry = object : Runnable {
        override fun run() {
            if (!visible && !consentOpen()) {
                // 이 화면이 가려진 채 답이 나왔다. 결과는 이 화면이 다시 앞에 올 때 온다 — 남은 자동 승인만 끈다.
                acceptHandler.removeCallbacks(acceptExpire)
                disarm()
                return
            }
            if (SystemClock.elapsedRealtime() >= acceptUntil) {
                Log.w(logTag, "consent dialog still open, auto-accept retry stopped")
                return
            }
            InputService.autoAcceptProjection = true
            InputService.ctx?.tryAutoAcceptProjection()
            WaldInputBridge.armProjectionAccept(ACCEPT_ARM_MS)
            acceptHandler.removeCallbacks(acceptExpire)
            acceptHandler.postDelayed(acceptExpire, ACCEPT_ARM_MS)
            acceptHandler.postDelayed(this, ACCEPT_RETRY_MS)
        }
    }

    companion object {
        private const val ACCEPT_ARM_MS = 20_000L
        private const val ACCEPT_RETRY_MS = 5_000L
        private const val ACCEPT_RETRY_LIMIT_MS = 10 * 60_000L
        // 답을 기다리는, 서비스가 띄운 동의 요청(메인 스레드에서만 쓴다)
        private var waiting: PermissionRequestTransparentActivity? = null
    }

    private fun disarm() {
        InputService.autoAcceptProjection = false
        if (waiting === this) WaldInputBridge.armProjectionAccept(0)
    }

    // 동의 창(시스템UI 액티비티)이 아직 우리 작업의 맨 위에 있는가. 자기 작업은 권한 없이 볼 수 있다.
    // 최신 Android 는 다른 앱의 이름을 비워서 주므로 '우리 패키지가 아님'으로 본다.
    @Suppress("DEPRECATION")
    private fun consentOpen(): Boolean = try {
        (getSystemService(ACTIVITY_SERVICE) as ActivityManager).getRunningTasks(Int.MAX_VALUE).any { task ->
            task.id == taskId && task.topActivity?.let { it.packageName != packageName } == true
        }
    } catch (e: Exception) {
        Log.w(logTag, "consent dialog check failed: $e")
        false
    }

    override fun onStart() {
        super.onStart()
        visible = true
        if (!autoAccept || isFinishing) return
        acceptUntil = SystemClock.elapsedRealtime() + ACCEPT_RETRY_LIMIT_MS
        acceptHandler.removeCallbacks(acceptRetry)
        acceptHandler.post(acceptRetry)
    }

    override fun onStop() {
        visible = false
        super.onStop()
    }

    override fun onDestroy() {
        acceptHandler.removeCallbacks(acceptRetry)
        if (waiting === this) waiting = null
        super.onDestroy()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Log.d(logTag, "onCreate PermissionRequestTransparentActivity: intent.action: ${intent.action}")

        when (intent.action) {
            ACT_REQUEST_MEDIA_PROJECTION -> {
                if (autoAccept) {
                    // 앞서 띄운 동의 창이 남아 있으면 닫는다. 두 창을 차례로 승인하면 Android 13 이하는 나중 승인이 진행 중인 화면 공유를 멈춘다.
                    waiting?.let {
                        it.finishActivity(REQ_REQUEST_MEDIA_PROJECTION)
                        it.finish()
                    }
                    waiting = this
                }
                // Waldlust(DSK-02): 화면 설정(회전·해상도 등)이 바뀌면 시스템이 이 화면을 다시 만든다. 앞서 물은 답은 다시 만든 화면으로
                // 오므로 또 묻지 않는다. 다시 물으면 앞의 답을 받고 이 화면이 끝난 뒤에도 새 동의 창이 주인 없이 남는다.
                if (savedInstanceState != null) return
                val mediaProjectionManager =
                    getSystemService(MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
                // Waldlust(DSK-02 — 부록 A-83): Android 14+ 는 전체 화면만 묻는다. Android 16 이상 동의 창은 기본이 '앱 하나 공유'라
                // 도우미 자동 승인(확인 버튼)이 '공유할 앱 선택'으로 빠져 무인 복구가 멈춘다.
                val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                    mediaProjectionManager.createScreenCaptureIntent(
                        android.media.projection.MediaProjectionConfig.createConfigForDefaultDisplay())
                } else {
                    mediaProjectionManager.createScreenCaptureIntent()
                }
                startActivityForResult(intent, REQ_REQUEST_MEDIA_PROJECTION)
            }
            else -> finish()
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_REQUEST_MEDIA_PROJECTION) {
            if (autoAccept) {
                // 답을 받았다(승인·취소) — 남은 자동 승인을 끈다.
                acceptHandler.removeCallbacksAndMessages(null)
                disarm()
            }
            if (resultCode == RESULT_OK && data != null) {
                launchService(data)
            } else {
                setResult(RES_FAILED)
            }
        }

        finish()
    }

    private fun launchService(mediaProjectionResultIntent: Intent) {
        Log.d(logTag, "Launch MainService")
        val serviceIntent = Intent(this, MainService::class.java)
        serviceIntent.action = ACT_INIT_MEDIA_PROJECTION_AND_SERVICE
        serviceIntent.putExtra(EXT_MEDIA_PROJECTION_RES_INTENT, mediaProjectionResultIntent)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(serviceIntent)
        } else {
            startService(serviceIntent)
        }
    }

}