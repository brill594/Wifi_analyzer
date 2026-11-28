package com.example.wifi_analyzer

import android.Manifest
import android.annotation.SuppressLint
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.wifi.ScanResult
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "wifi_std"
        private const val SCAN_TIMEOUT_MS = 6000L
    }

    private var pendingResult: MethodChannel.Result? = null
    private var isReceiverRegistered = false
    private val mainHandler = Handler(Looper.getMainLooper())
    private var timeoutRunnable: Runnable? = null

    private val wifiScanReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action != WifiManager.SCAN_RESULTS_AVAILABLE_ACTION) return
            val updated = intent.getBooleanExtra(WifiManager.EXTRA_RESULTS_UPDATED, false)
            completeScan(updated = updated, throttled = !updated)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scanWifi" -> startWifiScan(result)
                    "getCachedScanResults" -> returnCachedResults(result)
                    "getSystemInfo" -> result.success(collectSystemInfo())
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        cleanupScanState()
        pendingResult = null
        super.onDestroy()
    }

    private fun hasLocationPermission(): Boolean {
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun isLocationEnabled(): Boolean {
        val lm = applicationContext.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        return lm?.isLocationEnabled == true
    }

    private fun collectSystemInfo(): Map<String, Any> {
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        return mapOf(
            "sdkInt" to Build.VERSION.SDK_INT,
            "release" to Build.VERSION.RELEASE,
            "isWifiEnabled" to wm.isWifiEnabled,
            "isLocationEnabled" to isLocationEnabled(),
            "is5GHzSupported" to wm.is5GHzBandSupported,
            "is6GHzSupported" to wm.is6GHzBandSupported,
            "isWifi6Supported" to wm.isWifiStandardSupported(ScanResult.WIFI_STANDARD_11AX),
            "isWifi7Supported" to wm.isWifiStandardSupported(ScanResult.WIFI_STANDARD_11BE),
        )
    }

    private fun returnCachedResults(result: MethodChannel.Result) {
        if (!hasLocationPermission()) {
            result.error("PERMISSION_DENIED", "需要精确定位权限以读取 Wi-Fi 扫描结果。", null)
            return
        }
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        if (!wm.isWifiEnabled) {
            result.error("WIFI_DISABLED", "Wi-Fi 未开启，请先打开 Wi-Fi。", null)
            return
        }
        if (!isLocationEnabled()) {
            result.error("LOCATION_DISABLED", "系统定位服务未开启，Android 需要开启定位以获取 Wi-Fi 列表。", null)
            return
        }
        try {
            val list = readScanResults(wm)
            result.success(
                mapOf(
                    "updated" to false,
                    "throttled" to false,
                    "results" to list,
                )
            )
        } catch (e: SecurityException) {
            result.error("PERMISSION_DENIED", e.message ?: "缺少扫描权限", null)
        } catch (e: Exception) {
            result.error("NATIVE_ERROR", e.message ?: "获取缓存扫描结果失败", null)
        }
    }

    private fun startWifiScan(result: MethodChannel.Result) {
        if (!hasLocationPermission()) {
            result.error("PERMISSION_DENIED", "需要精确定位权限以扫描 Wi-Fi。", null)
            return
        }
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        if (!wm.isWifiEnabled) {
            result.error("WIFI_DISABLED", "Wi-Fi 未开启，请先打开 Wi-Fi。", null)
            return
        }
        if (!isLocationEnabled()) {
            result.error("LOCATION_DISABLED", "系统定位服务未开启，Android 需要开启定位以获取 Wi-Fi 列表。", null)
            return
        }

        // 若上一次扫描尚未完成，先安全收尾，避免悬挂 Result 或重复注册广播
        if (pendingResult != null) {
            completeScan(updated = false, throttled = true)
        }

        pendingResult = result
        val filter = IntentFilter(WifiManager.SCAN_RESULTS_AVAILABLE_ACTION)
        // Android 14+ (API 34+) 强制要求显式指定 RECEIVER_EXPORTED / RECEIVER_NOT_EXPORTED
        applicationContext.registerReceiver(wifiScanReceiver, filter, Context.RECEIVER_EXPORTED)
        isReceiverRegistered = true

        val runnable = Runnable {
            completeScan(updated = false, throttled = true)
        }
        timeoutRunnable = runnable
        mainHandler.postDelayed(runnable, SCAN_TIMEOUT_MS)

        @Suppress("DEPRECATION")
        val started = try {
            wm.startScan()
        } catch (e: SecurityException) {
            cleanupScanState()
            pendingResult?.error("PERMISSION_DENIED", e.message ?: "缺少扫描权限", null)
            pendingResult = null
            return
        } catch (e: Exception) {
            false
        }

        if (!started) {
            // 系统触发限流（前台 2 分钟内最多 4 次）时立即返回最新缓存
            completeScan(updated = false, throttled = true)
        }
    }

    private fun completeScan(updated: Boolean, throttled: Boolean) {
        val result = pendingResult ?: return
        pendingResult = null
        cleanupScanState()

        try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            val list = readScanResults(wm)
            result.success(
                mapOf(
                    "updated" to updated,
                    "throttled" to throttled,
                    "results" to list,
                )
            )
        } catch (e: SecurityException) {
            result.error("PERMISSION_DENIED", e.message ?: "缺少扫描权限", null)
        } catch (e: Exception) {
            result.error("NATIVE_ERROR", e.message ?: "读取扫描结果失败", null)
        }
    }

    private fun cleanupScanState() {
        timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        timeoutRunnable = null
        if (isReceiverRegistered) {
            try {
                applicationContext.unregisterReceiver(wifiScanReceiver)
            } catch (_: IllegalArgumentException) {
                // 已注销
            }
            isReceiverRegistered = false
        }
    }

    private fun decodeSsidBytes(rawBytes: ByteArray?): String {
        if (rawBytes == null || rawBytes.isEmpty()) return ""
        // 许多企业级 AP 会用全 0 字节广播隐藏 SSID，直接判空避免渲染成框框
        if (rawBytes.all { it == 0.toByte() }) return ""
        // 去掉末尾可能携带的 NUL 填充字节
        var end = rawBytes.size
        while (end > 0 && rawBytes[end - 1] == 0.toByte()) {
            end--
        }
        if (end == 0) return ""
        val trimmed = if (end == rawBytes.size) rawBytes else rawBytes.copyOf(end)

        fun tryDecode(charset: Charset): String? {
            return try {
                charset.newDecoder()
                    .onMalformedInput(CodingErrorAction.REPORT)
                    .onUnmappableCharacter(CodingErrorAction.REPORT)
                    .decode(ByteBuffer.wrap(trimmed))
                    .toString()
            } catch (_: CharacterCodingException) {
                null
            }
        }

        val decoded = tryDecode(StandardCharsets.UTF_8)
            ?: runCatching { tryDecode(Charset.forName("GB18030")) }.getOrNull()
            ?: runCatching { tryDecode(Charset.forName("GBK")) }.getOrNull()
            ?: String(trimmed, StandardCharsets.UTF_8)

        // 清理不可见控制字符（如 \u0000-\u001F, \u007F），避免显示为豆腐块
        val cleaned = decoded.replace(Regex("[\\x00-\\x1F\\x7F]"), "").trim()
        return cleaned
    }

    @SuppressLint("MissingPermission")
    private fun readScanResults(wm: WifiManager): List<Map<String, Any?>> {
        val scanResults: List<ScanResult> = wm.scanResults ?: emptyList()
        return scanResults.map { sr ->
            val ssid = decodeSsidBytes(sr.wifiSsid?.bytes)
            val securityList = sr.securityTypes.map { securityTypeToName(it) }.distinct()
            val mldMac = sr.apMldMacAddress?.toString()
            val mloLinkId = sr.apMloLinkId

            mapOf(
                "ssid" to ssid,
                "bssid" to (sr.BSSID ?: ""),
                "rssi" to sr.level,
                "frequency" to sr.frequency,
                "timestamp" to sr.timestamp,
                "capabilities" to (sr.capabilities ?: ""),
                "wifiStandardCode" to sr.wifiStandard,
                "wifiStandardRaw" to wifiStandardToRawName(sr.wifiStandard),
                "channelWidthCode" to sr.channelWidth,
                "channelWidthRaw" to channelWidthToRawName(sr.channelWidth),
                "centerFreq0" to sr.centerFreq0,
                "centerFreq1" to sr.centerFreq1,
                "securityTypes" to securityList,
                "apMldMacAddress" to mldMac,
                "apMloLinkId" to mloLinkId,
                "is80211mcResponder" to sr.is80211mcResponder,
                "isPasspointNetwork" to sr.isPasspointNetwork,
            )
        }
    }

    private fun wifiStandardToRawName(code: Int): String = when (code) {
        ScanResult.WIFI_STANDARD_11BE -> "WIFI_STANDARD_11BE"
        ScanResult.WIFI_STANDARD_11AD -> "WIFI_STANDARD_11AD"
        ScanResult.WIFI_STANDARD_11AX -> "WIFI_STANDARD_11AX"
        ScanResult.WIFI_STANDARD_11AC -> "WIFI_STANDARD_11AC"
        ScanResult.WIFI_STANDARD_11N -> "WIFI_STANDARD_11N"
        ScanResult.WIFI_STANDARD_LEGACY -> "WIFI_STANDARD_LEGACY"
        else -> "WIFI_STANDARD_UNKNOWN"
    }

    private fun channelWidthToRawName(code: Int): String = when (code) {
        ScanResult.CHANNEL_WIDTH_320MHZ -> "CHANNEL_WIDTH_320MHZ"
        ScanResult.CHANNEL_WIDTH_80MHZ_PLUS_MHZ -> "CHANNEL_WIDTH_80MHZ_PLUS_MHZ"
        ScanResult.CHANNEL_WIDTH_160MHZ -> "CHANNEL_WIDTH_160MHZ"
        ScanResult.CHANNEL_WIDTH_80MHZ -> "CHANNEL_WIDTH_80MHZ"
        ScanResult.CHANNEL_WIDTH_40MHZ -> "CHANNEL_WIDTH_40MHZ"
        ScanResult.CHANNEL_WIDTH_20MHZ -> "CHANNEL_WIDTH_20MHZ"
        else -> "CHANNEL_WIDTH_UNKNOWN"
    }

    private fun securityTypeToName(type: Int): String = when (type) {
        WifiInfo.SECURITY_TYPE_OPEN -> "Open"
        WifiInfo.SECURITY_TYPE_WEP -> "WEP"
        WifiInfo.SECURITY_TYPE_PSK -> "WPA/WPA2-PSK"
        WifiInfo.SECURITY_TYPE_EAP -> "WPA/WPA2-EAP"
        WifiInfo.SECURITY_TYPE_SAE -> "WPA3-SAE"
        WifiInfo.SECURITY_TYPE_EAP_WPA3_ENTERPRISE_192_BIT -> "WPA3-Enterprise 192-bit"
        WifiInfo.SECURITY_TYPE_OWE -> "OWE"
        WifiInfo.SECURITY_TYPE_WAPI_PSK -> "WAPI-PSK"
        WifiInfo.SECURITY_TYPE_WAPI_CERT -> "WAPI-CERT"
        WifiInfo.SECURITY_TYPE_EAP_WPA3_ENTERPRISE -> "WPA3-Enterprise"
        WifiInfo.SECURITY_TYPE_PASSPOINT_R1_R2 -> "Passpoint R1/R2"
        WifiInfo.SECURITY_TYPE_PASSPOINT_R3 -> "Passpoint R3"
        WifiInfo.SECURITY_TYPE_DPP -> "DPP (Easy Connect)"
        else -> "Unknown($type)"
    }
}
