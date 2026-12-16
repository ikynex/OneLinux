package com.ikynex.onelinux

import android.graphics.Typeface
import android.os.Build
import android.os.Bundle
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.appcompat.app.AppCompatActivity
import java.io.File
import java.util.concurrent.Executors

class MainActivity : AppCompatActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    private lateinit var logView: TextView
    private lateinit var statusView: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(36, 48, 36, 36)
        }

        val title = TextView(this).apply {
            text = "OneLinux • Gentoo ARM64"
            textSize = 22f
            setTypeface(null, Typeface.BOLD)
        }

        statusView = TextView(this).apply {
            text = "Cihaz: ${Build.MANUFACTURER} ${Build.MODEL} (${Build.DEVICE}) | ABI: ${Build.SUPPORTED_ABIS.firstOrNull()}"
            textSize = 13f
            setPadding(0, 8, 0, 24)
        }

        val btnCheck = Button(this).apply { text = "1. Sistem, KSU ve Donanım Kontrolü" }
        val btnDeploy = Button(this).apply { text = "2. Betiği Kur & Gentoo Stage3 Hazırla" }
        val btnLaunch = Button(this).apply { text = "3. Gentoo Rootfs Bağla (Launch)" }
        val btnRecover = Button(this).apply { text = "4. Oturumu Ayır / Temizle (Recover)" }

        val scroll = ScrollView(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                0,
                1f
            )
        }

        logView = TextView(this).apply {
            text = "Hazır. KernelSU aktif olduğundan emin olun.\n"
            textSize = 12f
            typeface = Typeface.MONOSPACE
            setPadding(0, 24, 0, 24)
        }
        scroll.addView(logView)

        root.addView(title)
        root.addView(statusView)
        root.addView(btnCheck)
        root.addView(btnDeploy)
        root.addView(btnLaunch)
        root.addView(btnRecover)
        root.addView(scroll)
        setContentView(root)

        btnCheck.setOnClickListener {
            runRootCmd(
                "id && getenforce && ls -l /dev/dri/card0 /dev/input/event11 && df -h /data | tail -n 1"
            )
        }

        btnDeploy.setOnClickListener {
            deployAndStage()
        }

        btnLaunch.setOnClickListener {
            runRootCmd(
                ". /data/local/tmp/oneos/oneos_root.sh && gentoo_mount_guest"
            )
        }

        btnRecover.setOnClickListener {
            runRootCmd(
                "for m in /data/local/tmp/oneos_guest/dev/pts /data/local/tmp/oneos_guest/dev /data/local/tmp/oneos_guest/sys /data/local/tmp/oneos_guest/proc /data/local/tmp/oneos_guest; do umount -l \$m 2>/dev/null; done; echo 'Recover tamamlandı.'"
            )
        }
    }

    private fun deployAndStage() {
        executor.execute {
            try {
                val outFile = File(cacheDir, "oneos_root.sh")
                assets.open("oneos_root.sh").use { input ->
                    outFile.outputStream().use { output -> input.copyTo(output) }
                }
                val cmd = """
                    mkdir -p /data/local/tmp/oneos/stage /data/local/tmp/oneos/state /data/local/tmp/oneos_guest
                    cp "${outFile.absolutePath}" /data/local/tmp/oneos/oneos_root.sh
                    chmod 0755 /data/local/tmp/oneos/oneos_root.sh
                    echo "oneos_root.sh kuruldu."
                    ls -lh /data/local/tmp/oneos/gentoo_stage3.tar.xz /data/local/tmp/oneos/stage/gentoo.img 2>/dev/null || echo "Uyarı: /data/local/tmp/oneos/gentoo_stage3.tar.xz henüz açılmamış."
                """.trimIndent()
                execSu(cmd)
            } catch (e: Exception) {
                appendLog("HATA: ${e.message}")
            }
        }
    }

    private fun runRootCmd(cmd: String) {
        executor.execute { execSu(cmd) }
    }

    private fun execSu(cmd: String) {
        appendLog("\n$ su -c ...")
        try {
            val proc = ProcessBuilder("su", "-c", cmd)
                .redirectErrorStream(true)
                .start()
            proc.inputStream.bufferedReader().forEachLine { line ->
                appendLog(line)
            }
            val code = proc.waitFor()
            appendLog("[çıkış kodu: $code]")
        } catch (e: Exception) {
            appendLog("SU HATASI: ${e.message}")
        }
    }

    private fun appendLog(line: String) {
        runOnUiThread {
            logView.append("$line\n")
        }
    }
}
