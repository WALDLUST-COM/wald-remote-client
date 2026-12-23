package com.carriez.flutter_hbb

import android.Manifest.permission.WRITE_SECURE_SETTINGS
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.util.Log
import androidx.core.content.ContextCompat

/**
 * Waldlust: 루팅된 무인 키오스크에서 "켜면 자동으로 원격이 되는" 것을 위한 root 헬퍼.
 *
 * 표준 안드로이드는 (1) 화면공유(MediaProjection) 동의 팝업, (2) 접근성(입력) 수동 활성화 때문에
 * 무인 동작이 막힌다. 제어 가능한(루팅된) 박스에서는 su 로 접근성을 자동 활성화하고,
 * 화면공유 팝업은 접근성 서비스가 자동 클릭하도록 하여 사람 손 없이 동작하게 한다.
 *
 * 모든 호출은 실패해도 조용히 넘어간다(루트 없음/명령 실패 시 기존 수동 흐름으로 폴백).
 */
object RootUtil {
    private const val logTag = "WaldRoot"

    /** su 로 한 줄 명령 실행. 성공 시 stdout, 실패/루트없음 시 null. */
    fun runAsRoot(cmd: String): String? {
        return try {
            val p = Runtime.getRuntime().exec(arrayOf("su", "-c", cmd))
            val out = p.inputStream.bufferedReader().readText()
            val err = p.errorStream.bufferedReader().readText()
            val code = p.waitFor()
            if (code != 0) {
                Log.w(logTag, "root cmd rc=$code cmd=$cmd err=${err.trim()}")
            }
            out
        } catch (e: Exception) {
            Log.w(logTag, "root unavailable or cmd failed: $cmd (${e.message})")
            null
        }
    }

    /**
     * Waldlust(DSK-02): root 없이 접근성(입력)을 켠다. 앱을 강제 종료하면 시스템이 접근성 목록에서 이 앱을 지우므로
     * 앱을 열 때·화면공유를 요청할 때 다시 켠다. 설치자가 adb 로 한 번 허용해 둔 기기에서만 된다:
     * `adb shell pm grant <패키지> android.permission.WRITE_SECURE_SETTINGS`(앱을 지우기 전까지 유지).
     * 권한이 없으면 아무것도 하지 않는다(설치자 수동 활성화 그대로). 켰으면(이미 켜져 있었으면) true.
     * 2단계(결정 D41): 도우미에 입력 기능이 있으면 이 앱 대신 도우미 접근성을 켠다(WaldInputBridge — 브리지 연결 뒤).
     */
    fun enableInputServiceIfPermitted(context: Context): Boolean {
        if (ContextCompat.checkSelfPermission(context, WRITE_SECURE_SETTINGS) != PackageManager.PERMISSION_GRANTED) {
            return false
        }
        if (WaldInputBridge.helperInputComponent(context) != null) {
            WaldInputBridge.requestHelperEnable(context)
            return true
        }
        if (!mainInputDeclared(context)) return false // 수신 전용 — 이 앱에는 접근성이 없다(입력은 도우미, 부록 A-83)
        if (InputService.isOpen) return true
        WaldInputBridge.setMainInputHidden(context, false) // 도우미가 없어졌다 — 숨겨 둔 이 앱 접근성을 먼저 되살린다(부록 A-50)
        return enableWithRetry(context, ComponentName(context, InputService::class.java)) { InputService.isOpen }
    }

    /** service 를 접근성 목록에 넣는다. 곧 연결되지 않으면(isConnected) 뺐다가 다시 넣는다. */
    fun enableWithRetry(context: Context, service: ComponentName, isConnected: () -> Boolean): Boolean {
        val now = SystemClock.elapsedRealtime()
        if (now - lastEnableMs < 3_000L) return true // 앱 시작·서비스 시작이 겹쳐 불려도 한 번만
        lastEnableMs = now
        val app = context.applicationContext
        if (!putInputServiceEnabled(app, true, service)) return false
        // Android 11 은 강제 종료된 접근성 서비스를 '충돌'로 기록해 목록에 다시 넣어도 바인드하지 않는다(D2s).
        // 곧 연결되지 않으면 목록에서 뺐다가 다시 넣어 그 기록을 지운다.
        val handler = Handler(Looper.getMainLooper())
        handler.postDelayed({
            if (!isConnected()) {
                Log.d(logTag, "accessibility not bound, toggling off and on")
                putInputServiceEnabled(app, false, service)
                handler.postDelayed({ putInputServiceEnabled(app, true, service) }, 500)
            }
        }, 1_500)
        // 시스템이 목록에서 다시 뺐으면 켜기를 거절한 것이다 — Android 14+ 는 Play 프로텍트가 '제한된 설정'을 건 앱을
        // adb 권한으로도 켤 수 없다(부록 A-83). 홈 카드가 '제한된 설정 허용'을 안내하고, 앱으로 돌아오면 다시 켠다.
        handler.postDelayed({
            val refused = !isConnected() && !isListed(app, service)
            if (refused) Log.w(logTag, "accessibility ${service.shortClassName} refused by system (restricted settings?)")
            val next = if (refused) service else refusedService?.takeIf { it != service }
            if (next != refusedService) {
                refusedService = next
                WaldHelper.notifyFlutter("input")
            }
        }, 3_500)
        return true
    }

    /** 이 앱이 켠 접근성 가운데 시스템이 거절한 것(마지막 시도 기준). 없으면 null. */
    @Volatile
    var refusedService: ComponentName? = null
        private set

    private fun isListed(context: Context, service: ComponentName): Boolean {
        val current = Settings.Secure.getString(context.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
        return current.split(':').any { ComponentName.unflattenFromString(it) == service }
    }

    @Volatile
    private var lastEnableMs = 0L

    @Volatile
    private var mainInputDeclaredCache: Boolean? = null

    /**
     * 이 앱 매니페스트에 접근성 서비스(InputService)가 있는가. 수신 전용 빌드는 뺀다(부록 A-83 — Play 프로텍트 사기 방지 강화가
     * 접근성을 선언한 사이드로드 APK 를 우회 없이 막는다, 입력은 도우미). 없으면 이 앱 접근성을 켜거나 숨기지 않는다.
     */
    fun mainInputDeclared(context: Context): Boolean {
        mainInputDeclaredCache?.let { return it }
        val declared = try {
            @Suppress("DEPRECATION")
            context.packageManager.getServiceInfo(ComponentName(context, InputService::class.java), PackageManager.GET_DISABLED_COMPONENTS)
            true
        } catch (e: PackageManager.NameNotFoundException) {
            false
        }
        mainInputDeclaredCache = declared
        return declared
    }

    /** service(기본 = 이 앱 InputService)를 접근성 목록에 넣거나 뺀다. 다른 앱 항목은 그대로 둔다. */
    fun putInputServiceEnabled(
        context: Context,
        enabled: Boolean,
        service: ComponentName = ComponentName(context, InputService::class.java)
    ): Boolean {
        return try {
            val resolver = context.contentResolver
            val current = Settings.Secure.getString(resolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: ""
            // 짧은 형식(패키지/.클래스)으로 저장돼 있을 수 있어 컴포넌트로 비교한다.
            val others = current.split(':').filter { it.isNotBlank() && ComponentName.unflattenFromString(it) != service }
            val merged = (if (enabled) others + service.flattenToString() else others).joinToString(":")
            if (merged != current) {
                Settings.Secure.putString(resolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES, merged)
                Log.d(logTag, "accessibility ${service.shortClassName} ${if (enabled) "enabled" else "disabled"} via WRITE_SECURE_SETTINGS")
            }
            if (enabled) Settings.Secure.putInt(resolver, Settings.Secure.ACCESSIBILITY_ENABLED, 1)
            true
        } catch (e: Exception) {
            Log.w(logTag, "set accessibility failed: ${e.message}")
            false
        }
    }

    fun isRootAvailable(): Boolean {
        val out = runAsRoot("id") ?: return false
        return out.contains("uid=0")
    }

    /**
     * 무인 동작에 필요한 표준 권한/설정을 root 로 한 번에 확정한다.
     *  - 접근성 InputService 활성화(입력)
     *  - 배터리 최적화 화이트리스트(부팅/백그라운드 유지)
     *  - 다른 앱 위에 표시(SYSTEM_ALERT_WINDOW) — BootReceiver 통과 조건
     * 이미 되어 있으면 무해하게 통과. 부팅 시/서비스 시작 시 호출한다.
     */
    fun ensureUnattendedGrants(context: Context) {
        val pkg = context.packageName
        // 접근성(입력) 활성화 — 도우미에 입력 기능이 있으면 도우미 접근성(2단계, 결정 D41)
        // applicationId(co.kr.waldlust.remote)와 Kotlin 네임스페이스가 달라 클래스 이름은 전체 이름으로 적는다(Q-29, D35).
        val service = WaldInputBridge.helperInputComponent(context)?.flattenToString()
            ?: if (mainInputDeclared(context)) "$pkg/com.carriez.flutter_hbb.InputService" else null // 수신 전용은 도우미만(부록 A-83)
        if (service != null) {
            val current = runAsRoot("settings get secure enabled_accessibility_services")?.trim() ?: ""
            if (!current.contains(service)) {
                val merged = if (current.isBlank() || current == "null") service else "$current:$service"
                runAsRoot("settings put secure enabled_accessibility_services '$merged'")
            }
            runAsRoot("settings put secure accessibility_enabled 1")
        }

        // 배터리 최적화 예외(도즈 화이트리스트)
        runAsRoot("dumpsys deviceidle whitelist +$pkg")

        // 다른 앱 위에 표시(오버레이) 허용 — BootReceiver 의 SYSTEM_ALERT_WINDOW 조건 통과용
        runAsRoot("appops set $pkg SYSTEM_ALERT_WINDOW allow")
    }
}
