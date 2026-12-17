package com.cashewteam.goxrealm

import go.Seq
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.UsedByGodot
import org.json.JSONObject
import questbridge.Questbridge

class QuestBridge(godot: Godot) : GodotPlugin(godot) {
    private var running = false

    override fun getPluginName() = "QuestBridge"

    @UsedByGodot
    @Suppress("DEPRECATION")
    fun getEyePanelSize(): IntArray {
        // The Android surface can be a mirror. Use the physical stereo mode.
        val mode = activity?.windowManager?.defaultDisplay?.mode ?: return intArrayOf()
        return intArrayOf(mode.physicalWidth / 2, mode.physicalHeight)
    }

    @UsedByGodot
    @Synchronized
    fun startBridge(dataDir: String): String {
        return try {
            Seq.setContext(requireNotNull(activity).applicationContext)
            val handshake = Questbridge.start(dataDir)
            running = true
            handshake
        } catch (error: Exception) {
            JSONObject().put("error", error.toString()).toString()
        } catch (error: LinkageError) {
            JSONObject().put("error", error.toString()).toString()
        }
    }

    @UsedByGodot
    @Synchronized
    fun stopBridge() {
        if (running) {
            Questbridge.stop()
            running = false
        }
    }

    override fun onGodotTerminating() {
        stopBridge()
        super.onGodotTerminating()
    }
}
