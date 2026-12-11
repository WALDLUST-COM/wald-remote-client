package com.carriez.flutter_hbb

import android.Manifest.permission.WRITE_SECURE_SETTINGS
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.util.Log
import androidx.core.content.ContextCompat
import java.io.File
import java.io.IOException
import kotlin.concurrent.thread

/**
 * Waldlust(DSK-02 — 부록 A-44, 결정 D40): 원격지원 도우미(co.kr.waldlust.remote.helper) 관리.
 *
 * 도우미는 이 앱을 앱 정보에서 강제 종료한 채 재부팅해도 부팅 때 이 앱을 깨우는 따로인 작은 앱이다(런처 아이콘 없음).
 * - 설치 파일은 이 APK 의 assets/wald-helper.apk 다(빌드 스크립트가 같은 서명으로 넣는다 — 시험 빌드에는 없을 수 있다).
 *   설치·업데이트는 [WaldBundledApp](입력 플러그인과 같은 길 — 결정 D48).
 * - 도우미 버전은 원격 앱과 따로다(wald-helper/version.properties — 도우미가 바뀐 릴리스에서만 올린다).
 * - 새로 설치한 앱은 stopped 라 부팅 신호를 받지 못한다. 아이콘이 없어 사람이 열 수 없으니, 이 앱이 켜질 때·설치가 끝났을 때
 *   도우미에 명시적 신호(ACTIVATE)를 보내 stopped 를 푼다(신호가 전달되면 Android 가 푼다).
 */
object WaldHelper {
    const val PKG = "co.kr.waldlust.remote.helper"
    private const val RECEIVER = "$PKG.BootReceiver"
    private const val ACTION_ACTIVATE = "$PKG.ACTIVATE"
    private const val WAKE_ACTIVITY = "$PKG.WakeActivity"
    private const val EXTRA_ACTIVATE_ONLY = "activate_only" // 도우미 WakeActivity — 이 앱을 다시 깨우지 않고 닫힌다
    const val ACTION_INSTALL_STATUS = "co.kr.waldlust.remote.WALD_HELPER_INSTALL_STATUS"
    const val logTag = "WaldHelperMgr"
    const val EXTRA_SILENT = "wald_silent"
    const val EXTRA_TARGET = "wald_target"

    val bundle = WaldBundledApp(PKG, "wald-helper.apk", "helper")

    private fun isStopped(context: Context): Boolean = try {
        (context.packageManager.getApplicationInfo(PKG, 0).flags and ApplicationInfo.FLAG_STOPPED) != 0
    } catch (e: PackageManager.NameNotFoundException) {
        false
    }

    /** 도우미가 stopped 면 신호를 보내 푼다(이 앱을 열 때·설치가 끝났을 때). 도우미는 받기만 하고 이 앱을 다시 깨우지 않는다. */
    fun activateIfStopped(context: Context) {
        if (!isStopped(context) && !WaldInputBridge.bindRefused) return
        // MediaTek(IM-H092W) 등은 강제 종료된 도우미를 방송·바인딩으로 띄우지 않는다('process is bad' — 지웠다 깔아도 남는다).
        // 짧은 시간에 두 번 죽은 앱(Android 'bad' 프로세스)도 같다. 앞에 뜬 이 앱이 도우미 화면(WakeActivity — 화면 없이 바로
        // 닫힌다)을 열면 풀린다(부록 A-50 시험). 못 열면(뒤에 있을 때) 방송만 간다.
        try {
            context.startActivity(Intent().apply {
                component = ComponentName(PKG, WAKE_ACTIVITY)
                putExtra(EXTRA_ACTIVATE_ONLY, true)
                addFlags(Intent.FLAG_ACTIVITY_NO_ANIMATION)
                if (context !is Activity) addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            })
        } catch (e: Exception) {
            Log.w(logTag, "cannot open helper activity: ${e.message}")
        }
        val intent = Intent(ACTION_ACTIVATE).apply {
            component = ComponentName(PKG, RECEIVER)
            addFlags(Intent.FLAG_INCLUDE_STOPPED_PACKAGES)
        }
        context.sendBroadcast(intent)
        Log.d(logTag, "helper activated")
        WaldInputBridge.onHelperActivated(context)
    }

    /** 홈 '자동 복구' 카드(flutter/lib/mobile/widgets/wald_helper_card.dart)가 읽는 상태. */
    fun status(context: Context): Map<String, Boolean> {
        activateIfStopped(context)
        val installed = bundle.installedVersion(context)
        val bundled = bundle.bundledVersion(context)
        val inject = WaldInjector.bundle
        return mapOf(
            "installed" to (installed != null),
            "hasBundle" to (bundled != null),
            "needsUpdate" to (installed != null && bundled != null && bundled > installed),
            "adbGranted" to (ContextCompat.checkSelfPermission(context, WRITE_SECURE_SETTINGS) == PackageManager.PERMISSION_GRANTED),
            // 2단계(결정 D41): 도우미에 입력 제어 기능이 있는가 / 도우미 입력 제어가 켜져 있는가
            "inputCapable" to (installed != null && WaldInputBridge.helperInputComponent(context) != null),
            "inputOn" to WaldInputBridge.isHelperInputOn(),
            // adb 권한으로 켜려 했는데 시스템이 거절했다 — Play 프로텍트 '제한된 설정'(부록 A-83)
            "inputRestricted" to WaldInputBridge.isHelperInputRefused(),
            // 이 앱에 접근성이 있는가 — 수신 전용은 없어 입력 제어는 도우미로만 된다(부록 A-83)
            "mainInput" to RootUtil.mainInputDeclared(context),
            // 입력 플러그인(결정 D48): 이 기기 플랫폼 키와 맞는 플러그인이 들어 있는가 / 깔렸는가 / 더 새 것이 있는가 / 쓰고 있는가
            "injectApplicable" to WaldInjector.applicable(context),
            "injectInstalled" to inject.isInstalled(context),
            "injectNeedsUpdate" to inject.needsUpdate(context),
            "injectUsed" to WaldInjector.isUsed(),
            "noTouch" to WaldInjector.noTouch(context),
        )
    }

    /** 설치(업데이트)를 시작한다 — [WaldBundledApp.install]. */
    fun install(activity: Activity): String = bundle.install(activity)

    /** 이 앱에 든 도우미가 깔린 것보다 새 버전이면 사람 없이 업데이트한다 — [WaldBundledApp.updateSilentlyIfNeeded]. */
    fun updateSilentlyIfNeeded(context: Context) = bundle.updateSilentlyIfNeeded(context)

    /** '출처를 알 수 없는 앱 설치'를 허용하고 돌아왔으면 설치를 이어 간다. */
    fun resumePendingInstall(activity: Activity) = bundle.resumePendingInstall(activity)

    /** 도우미 앱 정보 — ⋮ '제한된 설정 허용'이 여기 있다(부록 A-83). 아이콘이 없어 사람이 찾기 어렵다.
     *  설정이 접근성 화면으로 열려 있으면 그 화면만 앞으로 와서 앱 정보가 안 뜨므로 설정 작업을 새로 연다. */
    fun openAppInfo(context: Context): Boolean {
        return try {
            context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$PKG"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK))
            true
        } catch (e: Exception) {
            Log.w(logTag, "open helper app info failed: ${e.message}")
            false
        }
    }

    /** 설치 결과를 홈 카드에 알린다(server_page.dart androidChannelInit 'wald_helper_changed'). */
    fun notifyFlutter(event: String, message: String = "") {
        Handler(Looper.getMainLooper()).post {
            MainActivity.flutterMethodChannel?.invokeMethod(
                "wald_helper_changed", mapOf("event" to event, "message" to message)
            )
        }
    }
}

/**
 * Waldlust(DSK-02 — 결정 D40·D48): 이 APK 의 assets 에 넣어 둔 따로인 앱 하나(도우미·입력 플러그인)의 설치·업데이트.
 * - 설치 파일은 빌드 스크립트가 넣는다(시험 빌드·양방향 빌드에는 없을 수 있다). 시스템 설치 창으로 설치한다(Android 8+ 는 처음
 *   한 번 이 앱의 '출처를 알 수 없는 앱 설치' 허용 — 도우미와 플러그인이 같은 허용을 쓴다).
 * - 버전은 원격 앱과 따로다(<앱>/version.properties). 더 새 버전이 들어 있으면 Android 12+ 는 앱을 열 때·앱이 업데이트된 뒤 창 없이
 *   바꾸고([updateSilentlyIfNeeded]), 그 밖은 홈 카드가 권한다.
 * - 결과는 [WaldHelperInstallReceiver] 가 받는다([target] 으로 구분).
 */
class WaldBundledApp(val pkg: String, private val asset: String, val target: String) {
    /** '출처를 알 수 없는 앱 설치' 설정에 보냈다 — 허용하고 돌아오면 설치를 이어 간다(MainActivity.onResume). */
    @Volatile
    private var pendingInstall = false

    @Volatile
    private var bundledVersion: Long? = null

    @Volatile
    private var bundledChecked = false

    /** 이 프로세스에서 창 없는 업데이트를 이미 시작했다(한 번만). */
    @Volatile
    private var silentStarted = false

    private fun versionCodeOf(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode
        else @Suppress("DEPRECATION") info.versionCode.toLong()

    fun installedVersion(context: Context): Long? = try {
        versionCodeOf(context.packageManager.getPackageInfo(pkg, 0))
    } catch (e: PackageManager.NameNotFoundException) {
        null
    }

    fun isInstalled(context: Context): Boolean = installedVersion(context) != null

    /** 설치 파일을 캐시로 꺼낸다(버전 읽기·설치용). 이 빌드에 없으면 null. */
    private fun copyBundled(context: Context): File? = try {
        val file = File(context.cacheDir, asset)
        context.assets.open(asset).use { input -> file.outputStream().use { input.copyTo(it) } }
        file
    } catch (e: IOException) {
        null
    }

    fun bundledVersion(context: Context): Long? {
        if (!bundledChecked) {
            bundledVersion = copyBundled(context)?.let { file ->
                context.packageManager.getPackageArchiveInfo(file.path, 0)?.let { versionCodeOf(it) }
            }
            bundledChecked = true
        }
        return bundledVersion
    }

    /** 깔려 있고 이 앱에 더 새 버전이 들어 있다. */
    fun needsUpdate(context: Context): Boolean {
        val installed = installedVersion(context) ?: return false
        val bundled = bundledVersion(context) ?: return false
        return bundled > installed
    }

    fun canRequestInstall(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O || context.packageManager.canRequestPackageInstalls()

    /**
     * 설치(업데이트)를 시작한다. 돌려주는 값: "started"(시스템 설치 창 — 결과는 [WaldHelperInstallReceiver]),
     * "settings"(출처 허용 화면으로 보냄 — 돌아오면 이어 감), "no_bundle"(이 빌드에 설치 파일 없음), "error".
     */
    fun install(activity: Activity): String {
        val file = copyBundled(activity) ?: return "no_bundle"
        if (!canRequestInstall(activity)) {
            pendingInstall = true
            activity.startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}"))
            )
            return "settings"
        }
        pendingInstall = false
        return try {
            commitSession(activity, file, false)
            "started"
        } catch (e: Exception) {
            Log.w(WaldHelper.logTag, "$target install failed: ${e.message}")
            "error"
        }
    }

    /** 사람이 누른 다른 설치(도우미)에 이어서 설치한다 — 출처 허용이 이미 있을 때만, 확인은 시스템 설치 창으로(결정 D48). */
    fun installFollowing(context: Context) {
        val app = context.applicationContext
        if (!canRequestInstall(app)) return
        thread {
            try {
                copyBundled(app)?.let { commitSession(app, it, false) }
            } catch (e: Exception) {
                Log.w(WaldHelper.logTag, "$target install failed: ${e.message}")
            }
        }
    }

    private fun commitSession(context: Context, file: File, silent: Boolean) {
        val installer = context.packageManager.packageInstaller
        // setPackageSource 는 부르지 않는다(UNSPECIFIED): LOCAL_FILE·DOWNLOADED_FILE 로 표시하면 Android 13·14 가 도우미 접근성에
        // '제한된 설정'을 건다. 세션 설치라 지금은 도우미 접근성 토글이 막히지 않는다(2단계 — 결정 D41).
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(pkg)
            // Android 12+: 이 앱이 깐 앱의 업데이트는 확인 창 없이 된다(원격 앱 자기 업데이트와 같다 — 처음 설치는 창이 뜬다).
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
        }
        val sessionId = installer.createSession(params)
        installer.openSession(sessionId).use { session ->
            file.inputStream().use { input ->
                session.openWrite(asset, 0, file.length()).use { out ->
                    input.copyTo(out)
                    session.fsync(out)
                }
            }
            // 시스템이 결과를 extras 로 채워 보내므로 Android 12+ 는 MUTABLE 이어야 한다(명시적 인텐트).
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
            val callback = Intent(context, WaldHelperInstallReceiver::class.java).setAction(WaldHelper.ACTION_INSTALL_STATUS)
                .putExtra(WaldHelper.EXTRA_SILENT, silent)
                .putExtra(WaldHelper.EXTRA_TARGET, target)
            session.commit(PendingIntent.getBroadcast(context, sessionId, callback, flags).intentSender)
        }
    }

    /**
     * 이 앱에 든 것이 깔린 것보다 새 버전이면 사람 없이 업데이트한다 — Android 12+ 이고 이 앱이 깐 것일 때만
     * (USER_ACTION_NOT_REQUIRED 조건). 앱을 열 때·앱 안 업데이트 뒤에 부른다. 그 밖은 지금처럼 홈 카드가 권한다.
     */
    fun updateSilentlyIfNeeded(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || silentStarted) return
        val app = context.applicationContext
        val installed = installedVersion(app) ?: return
        val bundled = bundledVersion(app) ?: return
        if (bundled <= installed || !canRequestInstall(app)) return
        val installerOfRecord = try {
            app.packageManager.getInstallSourceInfo(pkg).installingPackageName
        } catch (e: PackageManager.NameNotFoundException) {
            null
        }
        if (installerOfRecord != app.packageName) {
            Log.i(WaldHelper.logTag, "$target $installed < $bundled but installed by $installerOfRecord — leave it to the home card")
            return
        }
        silentStarted = true
        Log.i(WaldHelper.logTag, "$target silent update $installed -> $bundled")
        thread {
            try {
                copyBundled(app)?.let { commitSession(app, it, true) }
            } catch (e: Exception) {
                Log.w(WaldHelper.logTag, "$target silent update failed: ${e.message}")
            }
        }
    }

    /** '출처를 알 수 없는 앱 설치'를 허용하고 돌아왔으면 설치를 이어 간다. */
    fun resumePendingInstall(activity: Activity) {
        if (pendingInstall && canRequestInstall(activity)) {
            install(activity)
        }
    }
}

/** Waldlust(DSK-02 — 결정 D40): 도우미 설치 세션의 결과. 사용자 확인이 필요하면 시스템 설치 창을 띄운다. */
class WaldHelperInstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        // 결정 D48: 같은 수신기가 입력 플러그인 설치 결과도 받는다(EXTRA_TARGET — 없으면 옛 도우미 세션).
        val inject = intent.getStringExtra(WaldHelper.EXTRA_TARGET) == WaldInjector.bundle.target
        when (val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                // 창 없는 업데이트(updateSilentlyIfNeeded)인데 시스템이 확인을 요구했다 — 뒤에서 창을 띄우지 않고 홈 카드 권유에 맡긴다.
                if (intent.getBooleanExtra(WaldHelper.EXTRA_SILENT, false)) {
                    Log.i(WaldHelper.logTag, "${if (inject) "inject" else "helper"} silent update needs user action — left to the home card")
                    return
                }
                @Suppress("DEPRECATION")
                val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
                if (confirm == null) {
                    WaldHelper.notifyFlutter(if (inject) "inject_failed" else "failed", "no confirm intent")
                    return
                }
                confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                try {
                    context.startActivity(confirm)
                } catch (e: Exception) {
                    Log.w(WaldHelper.logTag, "cannot show install dialog: ${e.message}")
                    WaldHelper.notifyFlutter(if (inject) "inject_failed" else "failed", e.message ?: "")
                }
            }
            PackageInstaller.STATUS_SUCCESS -> if (inject) {
                Log.d(WaldHelper.logTag, "inject plugin installed")
                WaldInjector.ensureBound(context)
                WaldHelper.notifyFlutter("inject_installed")
            } else {
                Log.d(WaldHelper.logTag, "helper installed")
                WaldHelper.activateIfStopped(context)
                // 2단계: 새 도우미의 입력 제어에 연결하고, adb 권한이 있으면 도우미 접근성을 켠다(이 앱 것은 켜진 뒤 뺀다).
                WaldInputBridge.ensureBound(context)
                RootUtil.enableInputServiceIfPermitted(context)
                WaldHelper.notifyFlutter("installed")
                // 결정 D48: 사람이 누른 도우미 설치에 이어 이 기기에 맞는 입력 플러그인도 설치 창을 띄운다(창 없는 업데이트 뒤에는 안 한다).
                if (!intent.getBooleanExtra(WaldHelper.EXTRA_SILENT, false) && WaldInjector.needsInstall(context)) {
                    WaldInjector.bundle.installFollowing(context)
                }
            }
            else -> {
                val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: ""
                Log.w(WaldHelper.logTag, "${if (inject) "inject" else "helper"} install status $status: $message")
                // BLOCKED: Google Play 프로텍트 등이 막음(Android 14 GMS 기기는 도우미를 '유해한 앱'으로 막는다 — 결정 D41, 넘기는 법을 안내)
                val event = when (status) {
                    PackageInstaller.STATUS_FAILURE_ABORTED -> "aborted"
                    PackageInstaller.STATUS_FAILURE_BLOCKED -> "blocked"
                    else -> "failed"
                }
                WaldHelper.notifyFlutter(if (inject) "inject_$event" else event, message)
            }
        }
    }
}
