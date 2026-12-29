package com.example.video_editor_app

import android.text.style.AbsoluteSizeSpan
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.ChannelMixingAudioProcessor
import androidx.media3.common.audio.ChannelMixingMatrix
import android.graphics.Color
import android.net.Uri
import androidx.media3.common.C
import androidx.media3.common.audio.BaseAudioProcessor
import java.nio.ByteBuffer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.util.Locale
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.graphics.Typeface
import android.os.Build
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.text.style.TypefaceSpan
import androidx.media3.effect.Contrast
import androidx.media3.effect.Crop
import androidx.media3.effect.FrameDropEffect
import androidx.media3.effect.HslAdjustment
import androidx.media3.effect.MatrixTransformation
import androidx.media3.effect.RgbMatrix
import android.media.MediaMetadataRetriever
import android.media.MediaRecorder
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.Manifest
import android.content.pm.PackageManager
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
    private var recorder: MediaRecorder? = null
    private var tts: TextToSpeech? = null

    private fun freezeItem(path: String, atMs: Long, forMs: Long, effects: List<Effect>): EditedMediaItem {
        val reader = MediaMetadataRetriever()
        val frame = try {
            reader.setDataSource(path)
            reader.getFrameAtTime(atMs * 1000, MediaMetadataRetriever.OPTION_CLOSEST)!!
        } finally {
            reader.release()
        }
        val image = File(cacheDir, "freeze_$atMs.jpg")
        image.outputStream().use { frame.compress(Bitmap.CompressFormat.JPEG, 95, it) }
        val item = MediaItem.Builder().setUri(Uri.fromFile(image)).setImageDurationMs(forMs).build()
        return EditedMediaItem.Builder(item)
            .setFrameRate(30)
            .setEffects(Effects(emptyList(), effects))
            .build()
    }

    /** Har 100ms ki sab se unchi awaaz dekh kar bolne wale hisse [shuru, khatam] ms mein. */
    private fun voiced(path: String, from: Int, to: Int): List<List<Int>> {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        val peaks = FloatArray((to - from) / 100 + 1)
        try {
            extractor.setDataSource(path)
            val track = (0 until extractor.trackCount).first {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)!!.startsWith("audio/")
            }
            val format = extractor.getTrackFormat(track)
            extractor.selectTrack(track)
            extractor.seekTo(from * 1000L, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            val decoder = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec = decoder
            decoder.configure(format, null, null, 0)
            decoder.start()
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            var idle = 0
            while (idle < 200) {
                if (!inputDone) {
                    val i = decoder.dequeueInputBuffer(10_000)
                    if (i >= 0) {
                        val size = extractor.readSampleData(decoder.getInputBuffer(i)!!, 0)
                        if (size < 0 || extractor.sampleTime > to * 1000L) {
                            decoder.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            decoder.queueInputBuffer(i, 0, size, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val o = decoder.dequeueOutputBuffer(info, 10_000)
                if (o < 0) {
                    idle++
                    continue
                }
                idle = 0
                val buffer = decoder.getOutputBuffer(o)!!
                buffer.position(info.offset)
                buffer.limit(info.offset + info.size)
                val samples = buffer.order(java.nio.ByteOrder.nativeOrder()).asShortBuffer()
                val window = ((info.presentationTimeUs / 1000 - from) / 100).toInt()
                if (window >= 0 && window < peaks.size) {
                    while (samples.hasRemaining()) {
                        peaks[window] = maxOf(peaks[window], kotlin.math.abs(samples.get().toInt()) / 32768f)
                    }
                }
                decoder.releaseOutputBuffer(o, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
            }
        } finally {
            codec?.release()
            extractor.release()
        }
        val limit = maxOf(0.015f, (peaks.maxOrNull() ?: 0f) * 0.08f)
        val parts = mutableListOf<MutableList<Int>>()
        for (i in peaks.indices) {
            if (peaks[i] < limit) continue
            val start = maxOf(from, from + i * 100 - 150)
            val end = minOf(to, from + (i + 1) * 100 + 150)
            // 0.7 second se chhota waqfa rehne dein
            if (parts.isNotEmpty() && start - parts.last()[1] < 400) parts.last()[1] = end
            else parts.add(mutableListOf(start, end))
        }
        return parts
    }

    private fun lengthMs(path: String): Long {
        val reader = MediaMetadataRetriever()
        return try {
            reader.setDataSource(path)
            reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLong() ?: 0L
        } catch (_: Exception) {
            0L
        } finally {
            reader.release()
        }
    }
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
                if (call.method == "record_start") {
                    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 7)
                        return@setMethodCallHandler result.error("permission", null, null)
                    }
                    try {
                        recorder = MediaRecorder().apply {
                            setAudioSource(MediaRecorder.AudioSource.MIC)
                            setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
                            setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
                            setAudioSamplingRate(44100)
                            setAudioEncodingBitRate(128000)
                            setOutputFile(call.argument<String>("output")!!)
                            prepare()
                            start()
                        }
                        result.success(null)
                    } catch (e: Exception) {
                        recorder?.release()
                        recorder = null
                        result.error("record_failed", e.message, null)
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "record_stop") {
                    try {
                        recorder?.stop()
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("record_failed", e.message, null)
                    } finally {
                        recorder?.release()
                        recorder = null
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "speak") {
                    tts?.shutdown()
                    tts = TextToSpeech(this) { status ->
                        val engine = tts
                        val locale = if (call.argument<String>("lang") == "ur") Locale("ur", "PK") else Locale.US
                        if (status != TextToSpeech.SUCCESS || engine == null) {
                            result.error("tts", null, null)
                        } else if (engine.setLanguage(locale) < TextToSpeech.LANG_AVAILABLE) {
                            result.error("language", null, null)
                        } else {
                            engine.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                                override fun onStart(id: String?) {}
                                override fun onDone(id: String?) {
                                    handler.post { result.success(null) }
                                }
                                @Deprecated("Deprecated in Java")
                                override fun onError(id: String?) {
                                    handler.post { result.error("tts", null, null) }
                                }
                            })
                            val code = engine.synthesizeToFile(
                                call.argument<String>("words")!!, null, File(call.argument<String>("output")!!), "speech")
                            if (code != TextToSpeech.SUCCESS) result.error("tts", null, null)
                        }
                    }
                    return@setMethodCallHandler
                }
                if (call.method == "voiced") {
                    val input = call.argument<String>("input")!!
                    val from = call.argument<Number>("from")!!.toInt()
                    val to = call.argument<Number>("to")!!.toInt()
                    Thread {
                        try {
                            val parts = voiced(input, from, to)
                            handler.post { result.success(parts) }
                        } catch (e: Exception) {
                            handler.post { result.error("voiced", e.message, null) }
                        }
                    }.start()
                    return@setMethodCallHandler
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
                val crop = call.argument<Number>("crop")!!.toFloat()
                if (crop > 1f) {
                    val half = 1f / crop
                    val x = call.argument<Number>("cropX")!!.toFloat() * (1f - half)
                    val y = call.argument<Number>("cropY")!!.toFloat() * (1f - half)
                    videoEffects.add(Crop(x - half, x + half, y - half, y + half))
                }
                val contrast = call.argument<Number>("contrast")!!.toFloat()
                if (contrast != 0f) videoEffects.add(Contrast(contrast))
                val saturation = call.argument<Number>("saturation")!!.toFloat()
                if (saturation != 0f) videoEffects.add(HslAdjustment.Builder().adjustSaturation(saturation).build())
                val colors = when (call.argument<String>("effect")) {
                    "sepia" -> floatArrayOf(.393f, .349f, .272f, 0f, .769f, .686f, .534f, 0f, .189f, .168f, .131f, 0f, 0f, 0f, 0f, 1f)
                    "invert" -> floatArrayOf(-1f, 0f, 0f, 0f, 0f, -1f, 0f, 0f, 0f, 0f, -1f, 0f, 1f, 1f, 1f, 1f)
                    "warm" -> floatArrayOf(1.15f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, .85f, 0f, 0f, 0f, 0f, 1f)
                    "cool" -> floatArrayOf(.85f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1.15f, 0f, 0f, 0f, 0f, 1f)
                    else -> null
                }
                if (colors != null) {
                    videoEffects.add(object : RgbMatrix {
                        override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean) = colors
                    })
                }
                if (call.argument<String>("effect") == "mirror") {
                    videoEffects.add(ScaleAndRotateTransformation.Builder().setScale(-1f, 1f).build())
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
                val pitch = call.argument<Number>("pitch")!!.toFloat()
                if (speed != 1f || pitch != 1f) {
                    audio.add(SonicAudioProcessor().apply { setSpeed(speed); setPitch(pitch) })
                }
                if (speed != 1f) {
                    videoEffects.add(SpeedChangeEffect(speed))
                }
                // speed ke baad, taake waqt output video ke hisaab se ho
                val length = call.argument<Number>("duration")!!.toLong().coerceAtLeast(1) * 1000
                val zoomFrom = call.argument<Number>("zoomFrom")!!.toFloat()
                val zoomTo = call.argument<Number>("zoomTo")!!.toFloat()
                val panFromX = call.argument<Number>("panFromX")!!.toFloat()
                val panFromY = call.argument<Number>("panFromY")!!.toFloat()
                val panToX = call.argument<Number>("panToX")!!.toFloat()
                val panToY = call.argument<Number>("panToY")!!.toFloat()
                if (zoomFrom != 1f || zoomTo != 1f || panFromX != 0f || panFromY != 0f || panToX != 0f || panToY != 0f) {
                    videoEffects.add(object : MatrixTransformation {
                        override fun getMatrix(presentationTimeUs: Long): Matrix {
                            val p = (presentationTimeUs.toFloat() / length).coerceIn(0f, 1f)
                            val scale = zoomFrom + (zoomTo - zoomFrom) * p
                            return Matrix().apply {
                                setScale(scale, scale)
                                postTranslate(panFromX + (panToX - panFromX) * p, panFromY + (panToY - panFromY) * p)
                            }
                        }
                    })
                }
                val cuts = call.argument<List<Number>>("cuts").orEmpty().map { it.toLong() * 1000 }
                if (cuts.isNotEmpty()) {
                    val kind = call.argument<String>("transition")
                    // 0 = jor par, 1 = jor se door
                    fun away(timeUs: Long) = cuts.minOf { kotlin.math.abs(timeUs - it) / 300_000f }.coerceIn(0f, 1f)
                    if (kind == "zoom") {
                        videoEffects.add(object : MatrixTransformation {
                            override fun getMatrix(presentationTimeUs: Long): Matrix {
                                val scale = 1f + 0.4f * (1f - away(presentationTimeUs))
                                return Matrix().apply { setScale(scale, scale) }
                            }
                        })
                    } else {
                        videoEffects.add(object : RgbMatrix {
                            override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray {
                                val level = away(presentationTimeUs)
                                val white = if (kind == "white") 1f - level else 0f
                                return floatArrayOf(level, 0f, 0f, 0f, 0f, level, 0f, 0f, 0f, 0f, level, 0f, white, white, white, 1f)
                            }
                        })
                    }
                }
                if (call.argument<Boolean>("fade") == true) {
                    val alone = call.argument<List<Any>>("joins").isNullOrEmpty()
                    videoEffects.add(object : RgbMatrix {
                        override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray {
                            var level = (presentationTimeUs / 700_000f).coerceIn(0f, 1f)
                            if (alone) level = minOf(level, ((length - presentationTimeUs) / 700_000f).coerceIn(0f, 1f))
                            return floatArrayOf(level, 0f, 0f, 0f, 0f, level, 0f, 0f, 0f, 0f, level, 0f, 0f, 0f, 0f, 1f)
                        }
                    })
                }
                val fps = call.argument<Number>("fps")!!.toInt()
                if (fps > 0) videoEffects.add(FrameDropEffect.createDefaultFrameDropEffect(fps.toFloat()))
                var textEffect: Effect? = null
                val text = call.argument<String>("text").orEmpty()
                if (text.isNotEmpty()) {
                    val styled = SpannableString(text)
                    val flag = Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                    styled.setSpan(ForegroundColorSpan(call.argument<Number>("color")!!.toInt()), 0, text.length, flag)
                    styled.setSpan(BackgroundColorSpan(Color.argb(160, 0, 0, 0)), 0, text.length, flag)
                    styled.setSpan(AbsoluteSizeSpan(call.argument<Number>("size")!!.toInt()), 0, text.length, flag)
                    if (call.argument<Boolean>("nastaliq") == true && Build.VERSION.SDK_INT >= 28) {
                        val font = Typeface.createFromAsset(assets, "flutter_assets/assets/urdu.ttf")
                        styled.setSpan(TypefaceSpan(font), 0, text.length, flag)
                    }
                    if (call.argument<Boolean>("shadow") == true) {
                        styled.setSpan(object : CharacterStyle() {
                            override fun updateDrawState(paint: TextPaint) {
                                paint.setShadowLayer(6f, 3f, 3f, Color.BLACK)
                            }
                        }, 0, text.length, flag)
                    }
                    val position = StaticOverlaySettings.Builder()
                        .setBackgroundFrameAnchor(call.argument<Number>("textX")!!.toFloat(), call.argument<Number>("position")!!.toFloat())
                        .build()
                    val start = call.argument<Number>("textStart")!!.toLong() * 1000
                    val end = call.argument<Number>("textEnd")!!.toLong() * 1000
                    val timed = call.argument<Boolean>("timed") == true
                    val overlay = object : TextOverlay() {
                        override fun getText(presentationTimeUs: Long) =
                            if (!timed || presentationTimeUs in start..end) styled else SpannableString(" ")
                        override fun getOverlaySettings(presentationTimeUs: Long): StaticOverlaySettings {
                            val anim = call.argument<String>("textAnim")
                            if (anim == "none") return position
                            val p = ((presentationTimeUs - (if (timed) start else 0L)) / 600_000f).coerceIn(0f, 1f)
                            val x = call.argument<Number>("textX")!!.toFloat()
                            val y = call.argument<Number>("position")!!.toFloat()
                            return StaticOverlaySettings.Builder()
                                .setBackgroundFrameAnchor(x, if (anim == "slide") (y - (1f - p) * 0.3f).coerceAtLeast(-1f) else y)
                                .setAlphaScale(if (anim == "fade") p else 1f)
                                .build()
                        }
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
                val sticker = call.argument<String>("sticker").orEmpty()
                if (sticker.isNotEmpty()) {
                    val emoji = SpannableString(sticker)
                    emoji.setSpan(AbsoluteSizeSpan(call.argument<Number>("stickerSize")!!.toInt()), 0, sticker.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                    val place = StaticOverlaySettings.Builder()
                        .setBackgroundFrameAnchor(call.argument<Number>("stickerX")!!.toFloat(), call.argument<Number>("stickerY")!!.toFloat())
                        .setRotationDegrees(-call.argument<Number>("stickerTurn")!!.toFloat())
                        .build()
                    val length = call.argument<Number>("duration")!!.toLong() * 1000
                    val from = (call.argument<Number>("stickerFrom")!!.toDouble() * length).toLong()
                    val until = call.argument<Number>("stickerTo")!!.toDouble()
                    // poore time wala sticker jore hue clips par bhi rahe
                    val to = if (until >= 1.0) Long.MAX_VALUE else (until * length).toLong()
                    videoEffects.add(OverlayEffect(listOf(object : TextOverlay() {
                        override fun getText(presentationTimeUs: Long) =
                            if (presentationTimeUs in from..to) emoji else SpannableString(" ")
                        override fun getOverlaySettings(presentationTimeUs: Long) = place
                    })))
                }
                val denoise = call.argument<Boolean>("denoise") == true
                val fadeAudio = call.argument<Boolean>("audioFade") == true
                val outMs = call.argument<Number>("duration")!!.toLong()
                val noClips = call.argument<List<Any>>("joins").isNullOrEmpty()
                if (denoise || fadeAudio) {
                    audio.add(CleanAudio(denoise, fadeAudio, if (noClips) outMs else 0L))
                }
                val joinEffects = if (call.argument<Boolean>("timed") == true) videoEffects.filter { it !== textEffect } else videoEffects
                val joined = call.argument<List<Map<String, Any>>>("joins").orEmpty().map { clip ->
                    val source = MediaItem.Builder().setUri(Uri.fromFile(File(clip["path"] as String)))
                    val from = (clip["start"] as Number).toLong()
                    val to = (clip["end"] as Number).toLong()
                    if (from > 0 || to > 0) {
                        val cut = MediaItem.ClippingConfiguration.Builder().setStartPositionMs(from)
                        if (to > 0) cut.setEndPositionMs(to)
                        source.setClippingConfiguration(cut.build())
                    }
                    val sound = volume(call.argument<Number>("videoVolume")!!.toFloat()).toMutableList()
                    if (speed != 1f || pitch != 1f) sound.add(SonicAudioProcessor().apply { setSpeed(speed); setPitch(pitch) })
                    if (denoise) sound.add(CleanAudio(true, false, 0L))
                    val still = (clip["freeze"] as? Number)?.toLong() ?: 0L
                    if (still > 0) {
                        freezeItem(clip["path"] as String, from, still, joinEffects)
                    } else {
                        EditedMediaItem.Builder(source.build())
                            .setEffects(Effects(sound, joinEffects))
                            .build()
                    }
                }
                val video = EditedMediaItem.Builder(item)
                    .setEffects(Effects(audio, videoEffects))
                    .build()
                val sequences = mutableListOf(EditedMediaItemSequence.withAudioAndVideoFrom(listOf(video) + joined))
                call.argument<String>("music")?.let { path ->
                    val music = EditedMediaItem.Builder(MediaItem.Builder().setUri(Uri.fromFile(File(path)))
                        .setClippingConfiguration(MediaItem.ClippingConfiguration.Builder()
                            .setStartPositionMs(call.argument<Number>("musicStart")!!.toLong()
                                .let { if (it * 1000 < lengthMs(path)) it * 1000 else 0L })
                            .build())
                        .build())
                        .setEffects(Effects(volume(call.argument<Number>("musicVolume")!!.toFloat()) +
                            (if (fadeAudio) listOf(CleanAudio(false, true, if (noClips) outMs else 0L)) else emptyList()), emptyList()))
                        .build()
                    sequences.add(
                        EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_AUDIO))
                            .addItems(listOf(music))
                            .setIsLooping(true)
                            .build()
                    )
                }

                val voice = call.argument<String>("voice").orEmpty()
                if (voice.isNotEmpty() && File(voice).length() > 0) {
                    val spoken = MediaItem.Builder().setUri(Uri.fromFile(File(voice)))
                    // voice video se lambi ho to kaat dein
                    val total = call.argument<Number>("duration")!!.toLong()
                    if (lengthMs(voice) > total) {
                        spoken.setClippingConfiguration(MediaItem.ClippingConfiguration.Builder().setEndPositionMs(total).build())
                    }
                    sequences.add(EditedMediaItemSequence.withAudioFrom(listOf(EditedMediaItem.Builder(spoken.build()).build())))
                }
                val effect = call.argument<String>("sfx").orEmpty()
                if (effect.isNotEmpty() && File(effect).length() > 0 && lengthMs(effect) <= outMs) {
                    sequences.add(EditedMediaItemSequence.withAudioFrom(listOf(
                        EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(File(effect)))).build())))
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

/** Saada noise gate aur 1 second ka fade. 16-bit PCM par chalta hai. */
private class CleanAudio(private val gate: Boolean, private val fade: Boolean, private val totalMs: Long) :
    BaseAudioProcessor() {
    private var frames = 0L
    private var level = 0f
    private var gain = 1f

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT) {
            throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        }
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val channels = inputAudioFormat.channelCount
        val rate = inputAudioFormat.sampleRate
        val output = replaceOutputBuffer(inputBuffer.remaining())
        while (inputBuffer.remaining() >= channels * 2) {
            val samples = ShortArray(channels) { inputBuffer.short }
            var factor = 1f
            if (gate) {
                val peak = samples.maxOf { kotlin.math.abs(it.toInt()) } / 32768f
                level = maxOf(peak, level * 0.999f)
                val target = if (level < 0.02f) 0.15f else 1f
                gain += (target - gain) * 0.002f
                factor = gain
            }
            if (fade) {
                val ms = frames * 1000f / rate
                factor *= (ms / 1000f).coerceIn(0f, 1f)
                if (totalMs > 0) factor *= ((totalMs - ms) / 1000f).coerceIn(0f, 1f)
            }
            for (s in samples) output.putShort((s * factor).toInt().toShort())
            frames++
        }
        output.flip()
    }
}
