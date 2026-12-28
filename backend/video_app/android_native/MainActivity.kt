package com.example.video_editor_app

import android.graphics.Color
import android.net.Uri
import android.text.SpannableString
import android.text.Spanned
import android.text.style.BackgroundColorSpan
import android.text.style.ForegroundColorSpan
import androidx.media3.common.C
import androidx.media3.common.Effect
import androidx.media3.effect.OverlayEffect
import androidx.media3.effect.StaticOverlaySettings
import androidx.media3.effect.TextOverlay
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.Effects
import androidx.media3.common.MediaItem
import androidx.media3.transformer.Composition
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "video/trim")
            .setMethodCallHandler { call, result ->
                if (call.method != "trim") return@setMethodCallHandler result.notImplemented()
                val clip = MediaItem.ClippingConfiguration.Builder()
                    .setStartPositionMs(call.argument<Number>("start")!!.toLong())
                    .setEndPositionMs(call.argument<Number>("end")!!.toLong())
                    .build()
                val item = MediaItem.Builder()
                    .setUri(Uri.fromFile(File(call.argument<String>("input")!!)))
                    .setClippingConfiguration(clip)
                    .build()
                val videoEffects = mutableListOf<Effect>()
                val text = call.argument<String>("text").orEmpty()
                if (text.isNotEmpty()) {
                    val styled = SpannableString(text)
                    val flag = Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                    styled.setSpan(ForegroundColorSpan(Color.WHITE), 0, text.length, flag)
                    styled.setSpan(BackgroundColorSpan(Color.argb(160, 0, 0, 0)), 0, text.length, flag)
                    val position = StaticOverlaySettings.Builder()
                        .setBackgroundFrameAnchor(0f, -0.7f)
                        .build()
                    videoEffects.add(OverlayEffect(listOf(TextOverlay.createStaticTextOverlay(styled, position))))
                }
                val video = EditedMediaItem.Builder(item)
                    .setEffects(Effects(emptyList(), videoEffects))
                    .build()
                val sequences = mutableListOf(EditedMediaItemSequence.withAudioAndVideoFrom(listOf(video)))
                call.argument<String>("music")?.let { path ->
                    val music = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(File(path)))).build()
                    sequences.add(
                        EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_AUDIO))
                            .addItems(listOf(music))
                            .setIsLooping(true)
                            .build()
                    )
                }

                Transformer.Builder(this)
                    .addListener(object : Transformer.Listener {
                        override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                            result.success(null)
                        }
                        override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                            result.error("trim_failed", exportException.message, null)
                        }
                    })
                    .build()
                    .start(Composition.Builder(sequences).build(), call.argument<String>("output")!!)
            }
    }
}
