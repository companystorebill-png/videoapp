package com.example.video_editor_app

import android.text.style.AbsoluteSizeSpan
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.ChannelMixingAudioProcessor
import androidx.media3.common.audio.ChannelMixingMatrix
import android.graphics.Color
import android.net.Uri
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import java.io.ByteArrayOutputStream
import androidx.media3.effect.BitmapOverlay
import android.os.Handler
import android.os.Looper
import androidx.media3.common.audio.SonicAudioProcessor
import androidx.media3.effect.Brightness
import androidx.media3.effect.Presentation
import androidx.media3.effect.RgbFilter
import androidx.media3.effect.ScaleAndRotateTransformation
import androidx.media3.effect.SpeedChangeEffect
import androidx.media3.transformer.ProgressHolder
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
    private var running: Transformer? = null
    private var pending: MethodChannel.Result? = null
    private val handler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "video/trim")
        channel.setMethodCallHandler { call, result ->
                if (call.method == "cancel") {
                    running?.cancel()
                    running = null
                    pending?.error("cancelled", null, null)
                    pending = null
                    return@setMethodCallHandler result.success(null)
                }
                if (call.method == "thumbs") {
                    val input = call.argument<String>("input")!!
                    Thread {
                        val list = mutableListOf<ByteArray>()
                        val reader = MediaMetadataRetriever()
                        try {
                            reader.setDataSource(input)
                            val ms = reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)!!.toLong()
                            for (i in 0 until 10) {
                                val frame = reader.getFrameAtTime(ms * 1000 * i / 10) ?: continue
                                val small = Bitmap.createScaledBitmap(frame, (96 * frame.width / frame.height).coerceAtLeast(1), 96, true)
                                val bytes = ByteArrayOutputStream()
                                small.compress(Bitmap.CompressFormat.JPEG, 70, bytes)
                                list.add(bytes.toByteArray())
                            }
                        } catch (_: Exception) {
                        } finally {
                            reader.release()
                        }
                        handler.post { result.success(list) }
                    }.start()
                    return@setMethodCallHandler
                }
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
                val rotate = call.argument<Number>("rotate")!!.toFloat()
                if (rotate != 0f) {
                    videoEffects.add(ScaleAndRotateTransformation.Builder().setRotationDegrees(rotate).build())
                }
                val bright = call.argument<Number>("bright")!!.toFloat()
                if (bright != 0f) videoEffects.add(Brightness(bright))
                if (call.argument<Boolean>("gray") == true) videoEffects.add(RgbFilter.createGrayscaleFilter())
                val width = call.argument<Number>("width")!!.toInt()
                val height = call.argument<Number>("height")!!.toInt()
                if (width > 0) {
                    videoEffects.add(Presentation.createForWidthAndHeight(width, height, Presentation.LAYOUT_SCALE_TO_FIT_WITH_CROP))
                }
                val speed = call.argument<Number>("speed")!!.toFloat()
                val audio = volume(call.argument<Number>("videoVolume")!!.toFloat()).toMutableList()
                if (speed != 1f) {
                    audio.add(SonicAudioProcessor().apply { setSpeed(speed) })
                    videoEffects.add(SpeedChangeEffect(speed))
                }
                var textEffect: Effect? = null
                val text = call.argument<String>("text").orEmpty()
                if (text.isNotEmpty()) {
                    val styled = SpannableString(text)
                    val flag = Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                    styled.setSpan(ForegroundColorSpan(call.argument<Number>("color")!!.toInt()), 0, text.length, flag)
                    styled.setSpan(BackgroundColorSpan(Color.argb(160, 0, 0, 0)), 0, text.length, flag)
                    styled.setSpan(AbsoluteSizeSpan(call.argument<Number>("size")!!.toInt()), 0, text.length, flag)
                    val position = StaticOverlaySettings.Builder()
                        .setBackgroundFrameAnchor(0f, call.argument<Number>("position")!!.toFloat())
                        .build()
                    val start = call.argument<Number>("textStart")!!.toLong() * 1000
                    val end = call.argument<Number>("textEnd")!!.toLong() * 1000
                    val timed = call.argument<Boolean>("timed") == true
                    val overlay = object : TextOverlay() {
                        override fun getText(presentationTimeUs: Long) =
                            if (!timed || presentationTimeUs in start..end) styled else SpannableString(" ")
                        override fun getOverlaySettings(presentationTimeUs: Long) = position
                    }
                    textEffect = OverlayEffect(listOf(overlay))
                    videoEffects.add(textEffect!!)
                }
                call.argument<String>("logo")?.let { path ->
                    BitmapFactory.decodeFile(path)?.let { full ->
                        val small = Bitmap.createScaledBitmap(full, 160, (160 * full.height / full.width).coerceAtLeast(1), true)
                        val corner = StaticOverlaySettings.Builder().setBackgroundFrameAnchor(0.7f, 0.8f).build()
                        videoEffects.add(OverlayEffect(listOf(BitmapOverlay.createStaticBitmapOverlay(small, corner))))
                    }
                }
                val joinEffects = if (call.argument<Boolean>("timed") == true) videoEffects.filter { it !== textEffect } else videoEffects
                val joined = call.argument<List<Map<String, Any>>>("joins").orEmpty().map { clip ->
                    val source = MediaItem.Builder().setUri(Uri.fromFile(File(clip["path"] as String)))
                    val from = (clip["start"] as Number).toLong()
                    val to = (clip["end"] as Number).toLong()
                    if (to > 0) {
                        source.setClippingConfiguration(
                            MediaItem.ClippingConfiguration.Builder().setStartPositionMs(from).setEndPositionMs(to).build())
                    }
                    val sound = volume(call.argument<Number>("videoVolume")!!.toFloat()).toMutableList()
                    if (speed != 1f) sound.add(SonicAudioProcessor().apply { setSpeed(speed) })
                    EditedMediaItem.Builder(source.build())
                        .setEffects(Effects(sound, joinEffects))
                        .build()
                }
                val video = EditedMediaItem.Builder(item)
                    .setEffects(Effects(audio, videoEffects))
                    .build()
                val sequences = mutableListOf(EditedMediaItemSequence.withAudioAndVideoFrom(listOf(video) + joined))
                call.argument<String>("music")?.let { path ->
                    val music = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(File(path))))
                        .setEffects(Effects(volume(call.argument<Number>("musicVolume")!!.toFloat()), emptyList()))
                        .build()
                    sequences.add(
                        EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_AUDIO))
                            .addItems(listOf(music))
                            .setIsLooping(true)
                            .build()
                    )
                }

                val transformer = Transformer.Builder(this)
                    .addListener(object : Transformer.Listener {
                        override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                            running = null
                            pending = null
                            result.success(null)
                        }
                        override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                            running = null
                            pending = null
                            result.error("trim_failed", exportException.message, null)
                        }
                    })
                    .build()
                running = transformer
                pending = result
                transformer.start(Composition.Builder(sequences).build(), call.argument<String>("output")!!)
                val holder = ProgressHolder()
                handler.post(object : Runnable {
                    override fun run() {
                        if (running !== transformer) return
                        if (transformer.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                            channel.invokeMethod("progress", holder.progress)
                        }
                        handler.postDelayed(this, 300)
                    }
                })
            }
    }

    private fun volume(level: Float): List<AudioProcessor> {
        val mixer = ChannelMixingAudioProcessor()
        mixer.putChannelMixingMatrix(ChannelMixingMatrix(1, 1, floatArrayOf(level)))
        mixer.putChannelMixingMatrix(ChannelMixingMatrix(2, 2, floatArrayOf(level, 0f, 0f, level)))
        return listOf(mixer)
    }
}
