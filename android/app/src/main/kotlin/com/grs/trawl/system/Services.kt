package com.grs.trawl.system

import android.app.Notification
import android.app.Service
import android.app.job.JobParameters
import android.app.job.JobService
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder

/** A user-initiated data transfer job (Android 14+), one per download. It only keeps the process alive. */
class TransferJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        Hosting.jobStarted(this, params)
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean = Hosting.jobStopped(params)
}

/** One `dataSync` service for all downloads: Android 10 to 13, a refused job, and scheduled starts. */
class TransferService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (!show(Hosting.placeholder())) {
            Hosting.hold("E-46")
            stopSelf()
            return START_NOT_STICKY
        }
        Hosting.serviceStarted(this)
        return START_STICKY // Comes back after a process kill, and the downloads with it.
    }

    fun show(n: Notification): Boolean = try {
        startForeground(Notifier.SUMMARY, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        true
    } catch (e: Exception) {
        false
    }

    fun end() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    /** Android 15+: the daily time for background transfers is used up. A few seconds remain. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        Hosting.serviceGone(this)
        Hosting.hold("E-45")
        end()
    }

    override fun onDestroy() {
        Hosting.serviceGone(this)
    }
}
