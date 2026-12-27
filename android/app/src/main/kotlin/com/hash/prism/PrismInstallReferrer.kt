package com.hash.prism

import android.content.Context
import com.android.installreferrer.api.InstallReferrerClient
import com.android.installreferrer.api.InstallReferrerClient.InstallReferrerResponse
import com.android.installreferrer.api.InstallReferrerStateListener
import io.flutter.plugin.common.MethodChannel

/** Reads the `referrer` text of the Play Store link this install came from. */
internal class PrismInstallReferrer(private val context: Context) {
    /** Answers null when there is no referrer to use. An error means Play did not answer, so Dart can ask again. */
    fun read(result: MethodChannel.Result) {
        // An update keeps the referrer of the first install. That link is old by now.
        val info = runCatching { context.packageManager.getPackageInfo(context.packageName, 0) }
            .getOrElse { return result.error("REFERRER_UNAVAILABLE", it.message, null) }
        if (info.firstInstallTime != info.lastUpdateTime) return result.success(null)

        val client = InstallReferrerClient.newBuilder(context).build()
        var answered = false
        fun answer(send: () -> Unit) {
            if (answered) return
            answered = true
            try {
                send()
            } finally {
                runCatching { client.endConnection() }
            }
        }
        val listener = object : InstallReferrerStateListener {
            override fun onInstallReferrerSetupFinished(responseCode: Int) = answer {
                when (responseCode) {
                    InstallReferrerResponse.OK -> runCatching { client.installReferrer.installReferrer }
                        .onSuccess(result::success)
                        .onFailure { result.error("REFERRER_UNAVAILABLE", it.message, null) }
                    InstallReferrerResponse.SERVICE_UNAVAILABLE,
                    InstallReferrerResponse.SERVICE_DISCONNECTED ->
                        result.error("REFERRER_UNAVAILABLE", "Play did not answer", null)
                    else -> result.success(null)
                }
            }

            override fun onInstallReferrerServiceDisconnected() = answer {
                result.error("REFERRER_UNAVAILABLE", "Play disconnected", null)
            }
        }
        runCatching { client.startConnection(listener) }
            .onFailure { error ->
                answer {
                    if (error is SecurityException) result.success(null)
                    else result.error("REFERRER_UNAVAILABLE", error.message, null)
                }
            }
    }
}
