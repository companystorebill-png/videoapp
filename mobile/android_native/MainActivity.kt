package com.example.video_editor_app

import android.text.style.AbsoluteSizeSpan
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.ChannelMixingAudioProcessor
import androidx.media3.common.audio.ChannelMixingMatrix
import android.graphics.Color
import android.net.Uri
import androidx.media3.common.OverlaySettings
import androidx.media3.common.VideoCompositorSettings
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.opengl.GLES20
import android.opengl.GLUtils
import androidx.media3.common.VideoFrameProcessingException
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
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
        val image = File(cacheDir, "freeze_${path.hashCode()}_$atMs.jpg")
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

    private fun keyed(keys: Map<String, Any>, timeUs: Long, x: Float, y: Float): StaticOverlaySettings {
        val t = timeUs / 1000.0
        val scale = keyValue(keys, "scale", t, 1f)
        return StaticOverlaySettings.Builder()
            .setBackgroundFrameAnchor(
                keyValue(keys, "x", t, x).coerceIn(-1f, 1f), keyValue(keys, "y", t, y).coerceIn(-1f, 1f))
            .setScale(scale, scale)
            .setRotationDegrees(-keyValue(keys, "turn", t, 0f))
            .setAlphaScale(keyValue(keys, "alpha", t, 1f))
            .build()
    }

    private fun keyValue(keys: Map<String, Any>, prop: String, t: Double, fallback: Float): Float {
        val list = (keys[prop] as? List<*>)?.map { item ->
            val pair = item as List<*>
            Pair((pair[0] as Number).toDouble(), (pair[1] as Number).toFloat())
        }.orEmpty()
        if (list.isEmpty()) return fallback
        if (t <= list.first().first) return list.first().second
        for (i in 1 until list.size) {
            val (a, from) = list[i - 1]
            val (b, to) = list[i]
            if (t <= b) return if (b == a) to else from + (to - from) * ((t - a) / (b - a)).toFloat()
        }
        return list.last().second
    }

    private fun hasSound(path: String): Boolean {
        val reader = MediaMetadataRetriever()
        return try {
            reader.setDataSource(path)
            reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO) != null
        } catch (_: Exception) {
            false
        } finally {
            reader.release()
        }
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
                if (call.method == "slideshow") {
                    val each = call.argument<Number>("ms")!!.toLong()
                    val shape = Presentation.createForWidthAndHeight(720, 1280, Presentation.LAYOUT_SCALE_TO_FIT)
                    // har picture par dheere dheere 12% zoom
                    val zoom = MatrixTransformation { us ->
                        val step = (us % (each * 1000)).toFloat() / (each * 1000)
                        android.graphics.Matrix().apply { postScale(1f + 0.12f * step, 1f + 0.12f * step) }
                    }
                    val looks = if (call.argument<Boolean>("zoom") == true) listOf<Effect>(shape, zoom) else listOf<Effect>(shape)
                    val items = call.argument<List<String>>("paths")!!.mapIndexed { i, path ->
                        val image = MediaItem.Builder().setUri(Uri.fromFile(File(path))).setImageDurationMs(each).build()
                        // har nayi picture: fade, phir slide, phir chhoti se bari (pehle 0.5 second)
                        fun enter(us: Long) = ((us % (each * 1000)) / 500_000f).coerceIn(0f, 1f)
                        val change: Effect = when (i % 3) {
                            0 -> RgbMatrix { us, _ ->
                                val a = enter(us)
                                floatArrayOf(a, 0f, 0f, 0f, 0f, a, 0f, 0f, 0f, 0f, a, 0f, 0f, 0f, 0f, 1f)
                            }
                            1 -> MatrixTransformation { us ->
                                android.graphics.Matrix().apply { postTranslate((1f - enter(us)) * 2f, 0f) }
                            }
                            else -> MatrixTransformation { us ->
                                val size = 0.6f + 0.4f * enter(us)
                                android.graphics.Matrix().apply { postScale(size, size) }
                            }
                        }
                        EditedMediaItem.Builder(image).setFrameRate(30)
                            .setEffects(Effects(emptyList(), looks + change)).build()
                    }
                    val maker = Transformer.Builder(this)
                        .addListener(object : Transformer.Listener {
                            override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                                running = null
                                pending = null
                                result.success(null)
                            }
                            override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                                running = null
                                pending = null
                                result.error("slideshow_failed", exportException.message, null)
                            }
                        })
                        .build()
                    running = maker
                    pending = result
                    // khamosh audio track bhi banti hai taake baad mein music lag sake
                    val pictures = EditedMediaItemSequence.withAudioAndVideoFrom(items)
                    maker.start(Composition.Builder(listOf(pictures)).build(), call.argument<String>("output")!!)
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
                val filterKeys = call.argument<Map<String, Any>>("videoKeys").orEmpty()
                val colors = when (call.argument<String>("effect")) {
                    "sepia" -> floatArrayOf(.393f, .349f, .272f, 0f, .769f, .686f, .534f, 0f, .189f, .168f, .131f, 0f, 0f, 0f, 0f, 1f)
                    "invert" -> floatArrayOf(-1f, 0f, 0f, 0f, 0f, -1f, 0f, 0f, 0f, 0f, -1f, 0f, 1f, 1f, 1f, 1f)
                    "warm" -> floatArrayOf(1.15f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, .85f, 0f, 0f, 0f, 0f, 1f)
                    "cool" -> floatArrayOf(.85f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1.15f, 0f, 0f, 0f, 0f, 1f)
                    "vintage" -> floatArrayOf(0.9f, 0.1f, 0.05f, 0.0f, 0.2f, 0.85f, 0.1f, 0.0f, 0.0f, 0.05f, 0.75f, 0.0f, 0.06f, 0.03f, 0.0f, 1.0f)
                    "vivid" -> floatArrayOf(1.3f, -0.1f, -0.1f, 0.0f, -0.2f, 1.2f, -0.2f, 0.0f, -0.1f, -0.1f, 1.3f, 0.0f, 0.0f, 0.0f, 0.0f, 1.0f)
                    "noir" -> floatArrayOf(0.32f, 0.32f, 0.32f, 0.0f, 1.07f, 1.07f, 1.07f, 0.0f, 0.11f, 0.11f, 0.11f, 0.0f, -0.25f, -0.25f, -0.25f, 1.0f)
                    "pink" -> floatArrayOf(1.1f, 0.0f, 0.0f, 0.0f, 0.0f, 0.95f, 0.0f, 0.0f, 0.0f, 0.0f, 1.05f, 0.0f, 0.06f, 0.0f, 0.04f, 1.0f)
                    "cinema" -> floatArrayOf(1.15f, 0.0f, 0.0f, 0.0f, 0.0f, 1.02f, 0.0f, 0.0f, 0.0f, 0.0f, 0.85f, 0.0f, 0.02f, 0.0f, 0.08f, 1.0f)
                    "soft" -> floatArrayOf(0.85f, 0.0f, 0.0f, 0.0f, 0.0f, 0.85f, 0.0f, 0.0f, 0.0f, 0.0f, 0.85f, 0.0f, 0.1f, 0.1f, 0.1f, 1.0f)
                    "forest" -> floatArrayOf(0.9f, 0.0f, 0.0f, 0.0f, 0.0f, 1.15f, 0.0f, 0.0f, 0.0f, 0.0f, 0.9f, 0.0f, 0.0f, 0.02f, 0.0f, 1.0f)
                    "night" -> floatArrayOf(0.7f, 0.0f, 0.0f, 0.0f, 0.0f, 0.8f, 0.0f, 0.0f, 0.0f, 0.0f, 1.1f, 0.0f, 0.0f, 0.0f, 0.04f, 1.0f)
                    else -> null
                }
                if (colors != null) {
                    videoEffects.add(object : RgbMatrix {
                        override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray {
                            val s = keyValue(filterKeys, "strength", presentationTimeUs / 1000.0, 1f)
                            return FloatArray(16) { (if (it % 5 == 0) 1f else 0f) * (1f - s) + colors[it] * s }
                        }
                    })
                }
                if ((filterKeys["bright"] as? List<*>)?.isNotEmpty() == true) {
                    videoEffects.add(object : RgbMatrix {
                        override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray {
                            val b = keyValue(filterKeys, "bright", presentationTimeUs / 1000.0, 0f)
                            return floatArrayOf(1f, 0f, 0f, 0f, 0f, 1f, 0f, 0f, 0f, 0f, 1f, 0f, b, b, b, 1f)
                        }
                    })
                }
                if (call.argument<String>("effect") == "mirror") {
                    videoEffects.add(ScaleAndRotateTransformation.Builder().setScale(-1f, 1f).build())
                }
                when (call.argument<String>("chroma")) {
                    "black" -> videoEffects.add(GreenScreen(0f, 0f, 0f))
                    "white" -> videoEffects.add(GreenScreen(1f, 1f, 1f))
                    "blue" -> videoEffects.add(GreenScreen(0f, 0.2f, 0.8f))
                    "image" -> {
                        val photo = call.argument<String>("chromaImage").orEmpty()
                        if (photo.isNotEmpty() && File(photo).exists()) videoEffects.add(
                            if (call.argument<Boolean>("chromaTrack") == true) TrackedGreen(photo)
                            else GreenScreen(0f, 0f, 0f, photo))
                    }
                }
                // khud set ki hui picture: poore frame jitni transparent tasveer video ke upar
                val framePhoto = call.argument<String>("framePhoto").orEmpty()
                if (framePhoto.isNotEmpty() && File(framePhoto).exists()) {
                    val cover = BitmapFactory.decodeFile(framePhoto)
                    videoEffects.add(OverlayEffect(listOf(BitmapOverlay.createStaticBitmapOverlay(cover))))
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
                    if (kind == "slide" || kind == "up" || kind == "flip" || kind == "shrink") {
                        videoEffects.add(object : MatrixTransformation {
                            override fun getMatrix(presentationTimeUs: Long): Matrix {
                                val a = away(presentationTimeUs)
                                return Matrix().apply {
                                    when (kind) {
                                        "slide" -> setTranslate(2f * (1f - a), 0f)
                                        "up" -> setTranslate(0f, -2f * (1f - a))
                                        "flip" -> setScale(a.coerceAtLeast(0.02f), 1f)
                                        else -> setScale(0.4f + 0.6f * a, 0.4f + 0.6f * a)
                                    }
                                }
                            }
                        })
                    } else if (kind == "zoom") {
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
                            val keys = call.argument<Map<String, Any>>("textKeys").orEmpty()
                            if (keys.values.any { (it as List<*>).isNotEmpty() }) {
                                return keyed(keys, presentationTimeUs,
                                    call.argument<Number>("textX")!!.toFloat(), call.argument<Number>("position")!!.toFloat())
                            }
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
                // Text 2, 3...: waqt wali layer sirf main video par, poore waqt wali jore hue clips par bhi
                val timedLayers = mutableListOf<Effect>()
                call.argument<List<Map<String, Any>>>("texts").orEmpty().forEach { layer ->
                    val words = layer["text"] as String
                    val styled = SpannableString(words)
                    val flag = Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                    styled.setSpan(ForegroundColorSpan((layer["color"] as Number).toInt()), 0, words.length, flag)
                    if (layer["sticker"] != true) styled.setSpan(BackgroundColorSpan(Color.argb(160, 0, 0, 0)), 0, words.length, flag)
                    styled.setSpan(AbsoluteSizeSpan((layer["size"] as Number).toInt()), 0, words.length, flag)
                    if (call.argument<Boolean>("nastaliq") == true && Build.VERSION.SDK_INT >= 28) {
                        styled.setSpan(TypefaceSpan(Typeface.createFromAsset(assets, "flutter_assets/assets/urdu.ttf")), 0, words.length, flag)
                    }
                    if (call.argument<Boolean>("shadow") == true) {
                        styled.setSpan(object : CharacterStyle() {
                            override fun updateDrawState(paint: TextPaint) {
                                paint.setShadowLayer(6f, 3f, 3f, Color.BLACK)
                            }
                        }, 0, words.length, flag)
                    }
                    val place = StaticOverlaySettings.Builder()
                        .setBackgroundFrameAnchor((layer["x"] as Number).toFloat(), (layer["y"] as Number).toFloat())
                        .build()
                    val length = call.argument<Number>("duration")!!.toLong() * 1000
                    val from = (layer["from"] as Number).toDouble()
                    val to = (layer["to"] as Number).toDouble()
                    val limited = from > 0.0 || to < 1.0
                    val effect = OverlayEffect(listOf(object : TextOverlay() {
                        override fun getText(presentationTimeUs: Long) =
                            if (!limited || presentationTimeUs in (from * length).toLong()..(to * length).toLong()) styled else SpannableString(" ")
                        override fun getOverlaySettings(presentationTimeUs: Long): StaticOverlaySettings {
                            val keys = layer["keys"] as? Map<String, Any> ?: return place
                            if (keys.values.all { (it as List<*>).isEmpty() }) return place
                            return keyed(keys, presentationTimeUs, (layer["x"] as Number).toFloat(), (layer["y"] as Number).toFloat())
                        }
                    }))
                    if (limited) timedLayers.add(effect)
                    videoEffects.add(effect)
                }
                val mask = call.argument<String>("mask")
                if (mask != "none") {
                    val w = call.argument<Number>("frameW")!!.toInt()
                    val h = call.argument<Number>("frameH")!!.toInt()
                    val cover = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                    val canvas = Canvas(cover)
                    canvas.drawColor(Color.BLACK)
                    val clear = Paint(Paint.ANTI_ALIAS_FLAG)
                    clear.xfermode = PorterDuffXfermode(PorterDuff.Mode.CLEAR)
                    val side = minOf(w, h).toFloat()
                    if (mask == "circle") canvas.drawCircle(w / 2f, h / 2f, side / 2f, clear)
                    else canvas.drawRoundRect(0f, 0f, w.toFloat(), h.toFloat(), side * 0.12f, side * 0.12f, clear)
                    videoEffects.add(OverlayEffect(listOf(BitmapOverlay.createStaticBitmapOverlay(cover))))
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
                val captions = call.argument<List<Map<String, Any>>>("captionTimes").orEmpty()
                if (captions.isNotEmpty()) {
                    val urduFont = if (call.argument<Boolean>("nastaliq") == true && Build.VERSION.SDK_INT >= 28)
                        Typeface.createFromAsset(assets, "flutter_assets/assets/urdu.ttf") else null
                    val kind = call.argument<String>("captionStyle") ?: "plain"
                    val yellow = Color.rgb(255, 213, 79)
                    val flag = Spanned.SPAN_EXCLUSIVE_EXCLUSIVE
                    fun styled(words: String, from: Int, to: Int): SpannableString {
                        val text = SpannableString(words)
                        val base = if (kind == "yellow" || kind == "word") yellow else Color.WHITE
                        text.setSpan(ForegroundColorSpan(base), 0, words.length, flag)
                        text.setSpan(BackgroundColorSpan(Color.argb(160, 0, 0, 0)), 0, words.length, flag)
                        text.setSpan(AbsoluteSizeSpan(if (kind == "word") 64 else 40), 0, words.length, flag)
                        if (urduFont != null && Build.VERSION.SDK_INT >= 28) text.setSpan(TypefaceSpan(urduFont), 0, words.length, flag)
                        if (kind == "highlight") text.setSpan(ForegroundColorSpan(yellow), from, to, flag)
                        if (kind == "box") {
                            text.setSpan(ForegroundColorSpan(Color.BLACK), from, to, flag)
                            text.setSpan(BackgroundColorSpan(yellow), from, to, flag)
                        }
                        return text
                    }
                    // har lafz ke liye ek tayar tasveer: (shuru, khatam, text)
                    val ready = captions.flatMap { c ->
                        val words = c["t"] as String
                        val parts = Regex("\\S+").findAll(words).toList()
                        val starts = (c["w"] as List<*>).map { (it as Number).toLong() * 1000 }
                        val begin = (c["s"] as Number).toLong() * 1000
                        val end = (c["e"] as Number).toLong() * 1000
                        parts.mapIndexed { i, part ->
                            val from = if (i == 0) begin else starts[i].coerceIn(begin, end)
                            val to = if (i == parts.lastIndex) end else starts[i + 1].coerceIn(begin, end)
                            val shown = if (kind == "word") styled(part.value, 0, part.value.length)
                                else styled(words, part.range.first, part.range.last + 1)
                            Triple(from, to, shown)
                        }
                    }
                    val bottom = StaticOverlaySettings.Builder().setBackgroundFrameAnchor(0f, -0.82f).build()
                    videoEffects.add(OverlayEffect(listOf(object : TextOverlay() {
                        override fun getText(presentationTimeUs: Long) =
                            ready.firstOrNull { presentationTimeUs >= it.first && presentationTimeUs < it.second }?.third
                                ?: SpannableString(" ")
                        override fun getOverlaySettings(presentationTimeUs: Long) = bottom
                    })))
                }
                val videoKeys = call.argument<Map<String, Any>>("videoKeys").orEmpty()
                val mainOnly = mutableListOf<Effect>()
                if (videoKeys.values.any { (it as List<*>).isNotEmpty() }) {
                    val aspect = call.argument<Number>("frameW")!!.toFloat() / call.argument<Number>("frameH")!!.toFloat()
                    mainOnly.add(object : MatrixTransformation {
                        override fun getMatrix(presentationTimeUs: Long): Matrix {
                            val t = presentationTimeUs / 1000.0
                            val zoom = keyValue(videoKeys, "zoom", t, 1f)
                            return Matrix().apply {
                                setScale(zoom * aspect, zoom)
                                postRotate(-keyValue(videoKeys, "turn", t, 0f))
                                postScale(1f / aspect, 1f)
                                postTranslate(keyValue(videoKeys, "x", t, 0f), keyValue(videoKeys, "y", t, 0f))
                            }
                        }
                    })
                    mainOnly.add(object : RgbMatrix {
                        override fun getMatrix(presentationTimeUs: Long, useHdr: Boolean): FloatArray {
                            val a = keyValue(videoKeys, "alpha", presentationTimeUs / 1000.0, 1f)
                            return floatArrayOf(a, 0f, 0f, 0f, 0f, a, 0f, 0f, 0f, 0f, a, 0f, 0f, 0f, 0f, 1f)
                        }
                    })
                }
                val mainTimed = call.argument<Boolean>("timed") == true
                val joinEffects = videoEffects.filter { it !in timedLayers && !(mainTimed && it === textEffect) }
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
                    val rate = (clip["rate"] as? Number)?.toFloat() ?: 1f
                    if (speed * rate != 1f || pitch != 1f) sound.add(SonicAudioProcessor().apply { setSpeed(speed * rate); setPitch(pitch) })
                    val picture = if (rate != 1f) joinEffects + SpeedChangeEffect(rate) else joinEffects
                    if (denoise) sound.add(CleanAudio(true, false, 0L))
                    val still = (clip["freeze"] as? Number)?.toLong() ?: 0L
                    if (still > 0) {
                        freezeItem(clip["path"] as String, from, still, joinEffects)
                    } else {
                        EditedMediaItem.Builder(source.build())
                            .setEffects(Effects(sound, picture))
                            .build()
                    }
                }
                val video = EditedMediaItem.Builder(item)
                    .setEffects(Effects(audio, videoEffects.toMutableList().apply { addAll(indexOfFirst { it is OverlayEffect }.let { if (it < 0) size else it }, mainOnly) }))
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
                call.argument<List<Map<String, Any>>>("audios").orEmpty().forEach { layer ->
                    val path = layer["path"] as String
                    val at = (layer["at"] as Number).toLong()
                    val outMs = call.argument<Number>("totalMs")!!.toLong()
                    val begin = (layer["in"] as? Number)?.toLong() ?: 0L
                    val vol = (layer["vol"] as? Number)?.toFloat() ?: 1f
                    if (File(path).length() > 0 && at < outMs && vol > 0f && hasSound(path)) {
                        val len = minOf((layer["len"] as Number).toLong(), outMs - at, lengthMs(path) - begin)
                        if (len > 0) {
                            val sound = MediaItem.Builder().setUri(Uri.fromFile(File(path)))
                                .setClippingConfiguration(MediaItem.ClippingConfiguration.Builder()
                                    .setStartPositionMs(begin).setEndPositionMs(begin + len).build())
                            val fader = LayerFade(vol,
                                (layer["fin"] as? Number)?.toFloat() ?: 0f,
                                (layer["fout"] as? Number)?.toFloat() ?: 0f, len) { ms ->
                                    keyValue((layer["keys"] as? Map<String, Any>).orEmpty(), "vol", (at + ms).toDouble(), 1f)
                                }
                            val track = EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_AUDIO))
                            if (at > 0) track.addGap(at * 1000)
                            track.addItem(EditedMediaItem.Builder(sound.build())
                                .setRemoveVideo(true)
                                .setEffects(Effects(listOf(fader), emptyList()))
                                .build())
                            sequences.add(track.build())
                        }
                    }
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
                                var compositor: VideoCompositorSettings? = null
                val insets = mutableListOf<Map<String, Any>>()
                val small = call.argument<String>("pip").orEmpty()
                if (small.isNotEmpty()) {
                    insets.add(mapOf("path" to small, "corner" to (call.argument<String>("pipCorner") ?: "tr")))
                }
                insets.addAll(call.argument<List<Map<String, Any>>>("videos").orEmpty())
                val whole = call.argument<Number>("totalMs")!!.toLong()
                insets.removeAll { File(it["path"] as String).length() == 0L || ((it["at"] as? Number)?.toLong() ?: 0L) >= whole }
                if (insets.isNotEmpty()) {
                    // pehle wale video sequence sab se upar bante hain, main video aakhir mein
                    insets.forEachIndexed { i, layer ->
                        val path = layer["path"] as String
                        val source = MediaItem.Builder().setUri(Uri.fromFile(File(path)))
                        val track = EditedMediaItemSequence.Builder(setOf(C.TRACK_TYPE_VIDEO))
                        if (!layer.containsKey("len")) {
                            // purani chhoti video: baar baar
                            track.addItem(EditedMediaItem.Builder(source.build()).setRemoveAudio(true).build())
                            track.setIsLooping(true)
                        } else {
                            val at = (layer["at"] as Number).toLong()
                            val begin = (layer["in"] as Number).toLong()
                            val full = lengthMs(path)
                            val len = minOf((layer["len"] as Number).toLong(), whole - at, full - begin).coerceAtLeast(100L)
                            // pehle aur baad mein ruki tasveer, jo nazar nahi aati
                            if (at > 0) track.addItem(freezeItem(path, begin, at, emptyList()))
                            source.setClippingConfiguration(MediaItem.ClippingConfiguration.Builder()
                                .setStartPositionMs(begin).setEndPositionMs(begin + len).build())
                            track.addItem(EditedMediaItem.Builder(source.build()).setRemoveAudio(true).build())
                            val rest = whole - at - len
                            if (rest > 50) track.addItem(freezeItem(path, (begin + len - 100).coerceAtLeast(0L), rest, emptyList()))
                        }
                        sequences.add(i, track.build())
                    }
                    compositor = (object : VideoCompositorSettings {
                        private val scales = FloatArray(insets.size) { 0.35f }

                        override fun getOutputSize(inputSizes: List<Size>): Size {
                            val main = inputSizes[insets.size]
                            for (i in insets.indices) {
                                scales[i] = 0.35f * minOf(
                                    main.width.toFloat() / inputSizes[i].width, main.height.toFloat() / inputSizes[i].height)
                            }
                            return main
                        }

                        override fun getOverlaySettings(inputId: Int, presentationTimeUs: Long): OverlaySettings {
                            if (inputId >= insets.size) return StaticOverlaySettings.Builder().build()
                            val layer = insets[inputId]
                            val corner = layer["corner"] as String
                            val keys = (layer["keys"] as? Map<String, Any>).orEmpty()
                            val t = presentationTimeUs / 1000.0
                            val from = ((layer["at"] as? Number)?.toLong() ?: 0L) * 1000
                            val len = (layer["len"] as? Number)?.toLong()
                            val visible = len == null || presentationTimeUs in from..(from + len * 1000)
                            return StaticOverlaySettings.Builder()
                                .setScale(scales[inputId] * keyValue(keys, "scale", t, 1f), scales[inputId] * keyValue(keys, "scale", t, 1f))
                                .setBackgroundFrameAnchor(
                                    keyValue(keys, "x", t, if (corner.endsWith("l")) -0.6f else 0.6f).coerceIn(-1f, 1f),
                                    keyValue(keys, "y", t, if (corner.startsWith("t")) 0.6f else -0.6f).coerceIn(-1f, 1f))
                                .setRotationDegrees(-keyValue(keys, "turn", t, 0f))
                                .setAlphaScale(if (visible) keyValue(keys, "alpha", t, 1f) else 0f)
                                .build()
                        }
                    })
                }
                val composition = Composition.Builder(sequences)
                compositor?.let { composition.setVideoCompositorSettings(it) }
                transformer.start(composition.build(), call.argument<String>("output")!!)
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

/** Layer ka volume aur fade. 16-bit PCM par chalta hai. */
private class LayerFade(private val volume: Float, private val inSec: Float, private val outSec: Float, private val totalMs: Long,
    private val curve: (Float) -> Float) :
    BaseAudioProcessor() {
    private var frames = 0L

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT) {
            throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        }
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val channels = inputAudioFormat.channelCount
        val output = replaceOutputBuffer(inputBuffer.remaining())
        while (inputBuffer.remaining() >= channels * 2) {
            val ms = frames * 1000f / inputAudioFormat.sampleRate
            var level = volume * curve(ms)
            if (inSec > 0f) level *= (ms / (inSec * 1000f)).coerceIn(0f, 1f)
            if (outSec > 0f) level *= ((totalMs - ms) / (outSec * 1000f)).coerceIn(0f, 1f)
            for (c in 0 until channels) output.putShort((inputBuffer.short * level).toInt().coerceIn(-32768, 32767).toShort())
            frames++
        }
        output.flip()
    }

    override fun onFlush() {
        frames = 0L
    }
}

/** Saada noise gate aur 1 second ka fade. 16-bit PCM par chalta hai. */
private class CleanAudio(private val gate: Boolean, private val fade: Boolean, private val totalMs: Long) :
    BaseAudioProcessor() {
    private var frames = 0L
    private var level = 0f
    private var gain = 1f
    private var floor = 0.02f
    private var lastIn = FloatArray(8)
    private var lastOut = FloatArray(8)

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
            val values = FloatArray(channels) { samples[it].toFloat() }
            var factor = 1f
            if (gate) {
                // 100 Hz se neeche ki gunj (pankha, hawa) kaatein
                val a = rate / (rate + 2f * 3.14159f * 100f)
                for (c in 0 until minOf(channels, 8)) {
                    val out = a * (lastOut[c] + values[c] - lastIn[c])
                    lastIn[c] = values[c]
                    lastOut[c] = out
                    values[c] = out
                }
                val peak = values.maxOf { kotlin.math.abs(it) } / 32768f
                level = maxOf(peak, level * 0.999f)
                // shor ki satah: khamoshi mein foran neeche, awaaz mein bohot dheere upar
                floor = if (level < floor) maxOf(level, 0.002f) else minOf(floor * 1.000005f, 0.05f)
                val target = if (level < floor * 2.5f) 0.12f else 1f
                // awaaz aate hi foran kholein, band aahista karein
                gain += (target - gain) * (if (target > gain) 0.01f else 0.0005f)
                factor = gain
            }
            if (fade) {
                val ms = frames * 1000f / rate
                factor *= (ms / 1000f).coerceIn(0f, 1f)
                if (totalMs > 0) factor *= ((totalMs - ms) / 1000f).coerceIn(0f, 1f)
            }
            for (v in values) output.putShort((v * factor).coerceIn(-32768f, 32767f).toInt().toShort())
            frames++
        }
        output.flip()
    }
}

/** Hare rang wale pixels ko diye gaye rang se badalta hai. */
private class GreenScreen(
    private val r: Float,
    private val g: Float,
    private val b: Float,
    private val imagePath: String? = null,
) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        object : BaseGlShaderProgram(useHdr, 1) {
            private val program = GlProgram(
                """
                attribute vec4 aFramePosition;
                varying vec2 vTex;
                void main() {
                  gl_Position = aFramePosition;
                  vTex = aFramePosition.xy * 0.5 + 0.5;
                }
                """,
                """
                precision mediump float;
                uniform sampler2D uTex;
                uniform vec3 uBack;
                uniform sampler2D uImage;
                uniform float uUseImage;
                varying vec2 vTex;
                void main() {
                  vec4 c = texture2D(uTex, vTex);
                  float green = c.g - max(c.r, c.b);
                  vec3 photo = texture2D(uImage, vec2(vTex.x, 1.0 - vTex.y)).rgb;
                  vec3 back = mix(uBack, photo, uUseImage);
                  gl_FragColor = vec4(mix(c.rgb, back, smoothstep(0.08, 0.2, green)), c.a);
                }
                """
            )

            init {
                program.setBufferAttribute(
                    "aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
            }

            private var imageTex = 0

            override fun configure(inputWidth: Int, inputHeight: Int): Size {
                val photo = imagePath?.let { BitmapFactory.decodeFile(it) }
                if (photo != null && imageTex == 0) {
                    // beech se kaat kar video ke size par fit karein
                    val scale = maxOf(inputWidth.toFloat() / photo.width, inputHeight.toFloat() / photo.height)
                    val w = (inputWidth / scale).toInt().coerceIn(1, photo.width)
                    val h = (inputHeight / scale).toInt().coerceIn(1, photo.height)
                    val cut = Bitmap.createBitmap(photo, (photo.width - w) / 2, (photo.height - h) / 2, w, h)
                    val ids = IntArray(1)
                    GLES20.glGenTextures(1, ids, 0)
                    GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, ids[0])
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
                    GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
                    GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, cut, 0)
                    imageTex = ids[0]
                }
                return Size(inputWidth, inputHeight)
            }

            override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
                try {
                    program.use()
                    program.setSamplerTexIdUniform("uTex", inputTexId, 0)
                    program.setFloatsUniform("uBack", floatArrayOf(r, g, b))
                    program.setSamplerTexIdUniform("uImage", if (imageTex != 0) imageTex else inputTexId, 1)
                    program.setFloatUniform("uUseImage", if (imageTex != 0) 1f else 0f)
                    program.bindAttributesAndUniforms()
                    GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
                } catch (e: GlUtil.GlException) {
                    throw VideoFrameProcessingException(e, presentationTimeUs)
                }
            }

            override fun release() {
                super.release()
                if (imageTex != 0) GLES20.glDeleteTextures(1, intArrayOf(imageTex), 0)
                try {
                    program.delete()
                } catch (e: GlUtil.GlException) {
                    throw VideoFrameProcessingException(e)
                }
            }
        }
}

/** Har frame mein hare hisse ke char kone dhoond kar picture unhi mein bithata hai,
 *  taake picture template ke saath khiske, chhoti bari ho, ghoome aur tirchi ho. */
private class TrackedGreen(private val imagePath: String) : GlEffect {
    override fun toGlShaderProgram(context: Context, useHdr: Boolean): GlShaderProgram =
        object : BaseGlShaderProgram(useHdr, 1) {
            private val vertex = """
                attribute vec4 aFramePosition;
                varying vec2 vTex;
                void main() {
                  gl_Position = aFramePosition;
                  vTex = aFramePosition.xy * 0.5 + 0.5;
                }
                """
            private val copy = GlProgram(vertex, """
                precision mediump float;
                uniform sampler2D uTex;
                varying vec2 vTex;
                void main() { gl_FragColor = texture2D(uTex, vTex); }
                """)
            private val program = GlProgram(vertex, """
                #ifdef GL_FRAGMENT_PRECISION_HIGH
                precision highp float;
                #else
                precision mediump float;
                #endif
                uniform sampler2D uTex;
                uniform sampler2D uImage;
                uniform vec3 uH0;
                uniform vec3 uH1;
                uniform vec3 uH2;
                uniform vec2 uCrop;
                uniform float uAspect;
                uniform float uFound;
                varying vec2 vTex;
                void main() {
                  vec4 c = texture2D(uTex, vTex);
                  vec3 q = vec3(vTex.x * uAspect, vTex.y, 1.0);
                  float z = dot(uH2, q);
                  vec2 uv = vec2(dot(uH0, q), dot(uH1, q)) / z;
                  uv = clamp(0.5 + (uv - 0.5) * uCrop, 0.0, 1.0);
                  vec3 photo = texture2D(uImage, uv).rgb;
                  float green = c.g - max(c.r, c.b);
                  gl_FragColor = vec4(mix(c.rgb, photo, uFound * smoothstep(0.08, 0.2, green)), c.a);
                }
                """)

            private var imageTex = 0
            private var smallTex = 0
            private var smallFbo = 0
            private var photoRatio = 1f
            private var boxRatio = 0f
            private var aspect = 1f
            private var w = 1
            private var h = 1
            private lateinit var pixels: ByteBuffer
            private var last: List<Pair<Float, Float>>? = null

            init {
                for (p in listOf(copy, program)) p.setBufferAttribute(
                    "aFramePosition", GlUtil.getNormalizedCoordinateBounds(), GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE)
            }

            private fun texture(): Int {
                val ids = IntArray(1)
                GLES20.glGenTextures(1, ids, 0)
                GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, ids[0])
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
                GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
                return ids[0]
            }

            override fun configure(inputWidth: Int, inputHeight: Int): Size {
                aspect = inputWidth.toFloat() / inputHeight
                // konay dhoondne ke liye frame ki chhoti copy (lambi taraf 256)
                val shrink = 256f / maxOf(inputWidth, inputHeight)
                w = (inputWidth * shrink).toInt().coerceAtLeast(2)
                h = (inputHeight * shrink).toInt().coerceAtLeast(2)
                pixels = ByteBuffer.allocateDirect(w * h * 4)
                if (imageTex == 0) {
                    val photo = BitmapFactory.decodeFile(imagePath)
                        ?: throw VideoFrameProcessingException("Picture nahi khuli")
                    photoRatio = photo.width.toFloat() / photo.height
                    imageTex = texture()
                    GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, photo, 0)
                }
                if (smallTex == 0) smallTex = texture() else GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, smallTex)
                GLES20.glTexImage2D(GLES20.GL_TEXTURE_2D, 0, GLES20.GL_RGBA, w, h, 0,
                    GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, null)
                if (smallFbo == 0) {
                    val ids = IntArray(1)
                    GLES20.glGenFramebuffers(1, ids, 0)
                    smallFbo = ids[0]
                }
                return Size(inputWidth, inputHeight)
            }

            /** Hare hisse ke char kone: upar-baen, upar-daen, neeche-daen, neeche-baen. */
            private fun corners(): List<Pair<Float, Float>>? {
                val xs = FloatArray(w * h)
                val ys = FloatArray(w * h)
                var n = 0
                var sx = 0f
                var sy = 0f
                for (y in 0 until h) for (x in 0 until w) {
                    val at = (y * w + x) * 4
                    val r = pixels.get(at).toInt() and 255
                    val g = pixels.get(at + 1).toInt() and 255
                    val b = pixels.get(at + 2).toInt() and 255
                    if (g - maxOf(r, b) > 35) {
                        xs[n] = (x + 0.5f) / w * aspect
                        ys[n] = (y + 0.5f) / h
                        sx += xs[n]
                        sy += ys[n]
                        n++
                    }
                }
                if (n < w * h / 200) return null
                fun far(score: (Float, Float) -> Float): Pair<Float, Float> {
                    var best = 0
                    var top = -Float.MAX_VALUE
                    for (i in 0 until n) {
                        val s = score(xs[i], ys[i])
                        if (s > top) { top = s; best = i }
                    }
                    return xs[best] to ys[best]
                }
                fun dist(x: Float, y: Float, p: Pair<Float, Float>) =
                    (x - p.first) * (x - p.first) + (y - p.second) * (y - p.second)
                val cx = sx / n
                val cy = sy / n
                // do aamne saamne ke kone, phir un ki lakeer ke dono taraf sab se door
                val a = far { x, y -> dist(x, y, cx to cy) }
                val c = far { x, y -> dist(x, y, a) }
                fun side(x: Float, y: Float) =
                    (c.first - a.first) * (y - a.second) - (c.second - a.second) * (x - a.first)
                val b = far { x, y -> side(x, y) }
                val d = far { x, y -> -side(x, y) }
                // screen par ghari ki taraf
                val round = listOf(a, b, c, d).sortedByDescending {
                    kotlin.math.atan2(it.second - cy, it.first - cx)
                }
                val before = last
                val start = (0..3).minByOrNull { s ->
                    if (before == null) round[s].first - round[s].second
                    else (0..3).sumOf { i ->
                        val p = round[(s + i) % 4]
                        dist(p.first, p.second, before[i]).toDouble()
                    }.toFloat()
                }!!
                var found = List(4) { round[(start + it) % 4] }
                // ruki hui jagah par halki kampan kam karein
                if (before != null && (0..3).all { dist(found[it].first, found[it].second, before[it]) < 0.0001f }) {
                    found = List(4) {
                        (found[it].first + before[it].first) / 2 to (found[it].second + before[it].second) / 2
                    }
                }
                last = found
                return found
            }

            /** Frame ke nuqte se picture ke nuqte (0 se 1) tak ka matrix, 3 qataron mein. */
            private fun homography(p: List<Pair<Float, Float>>): Array<FloatArray>? {
                val (x0, y0) = p[0]
                val (x1, y1) = p[1]
                val (x2, y2) = p[2]
                val (x3, y3) = p[3]
                val dx1 = x1 - x2
                val dx2 = x3 - x2
                val dx3 = x0 - x1 + x2 - x3
                val dy1 = y1 - y2
                val dy2 = y3 - y2
                val dy3 = y0 - y1 + y2 - y3
                val den = dx1 * dy2 - dx2 * dy1
                if (kotlin.math.abs(den) < 1e-6f) return null
                val g = (dx3 * dy2 - dx2 * dy3) / den
                val k = (dx1 * dy3 - dx3 * dy1) / den
                val a = x1 - x0 + g * x1
                val b = x3 - x0 + k * x3
                val c = x0
                val d = y1 - y0 + g * y1
                val e = y3 - y0 + k * y3
                val f = y0
                // ulta matrix (adjugate)
                return arrayOf(
                    floatArrayOf(e - f * k, c * k - b, b * f - c * e),
                    floatArrayOf(f * g - d, a - c * g, c * d - a * f),
                    floatArrayOf(d * k - e * g, b * g - a * k, a * e - b * d),
                )
            }

            private fun length(a: Pair<Float, Float>, b: Pair<Float, Float>) =
                kotlin.math.hypot(a.first - b.first, a.second - b.second)

            override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
                try {
                    val output = IntArray(1)
                    val view = IntArray(4)
                    GLES20.glGetIntegerv(GLES20.GL_FRAMEBUFFER_BINDING, output, 0)
                    GLES20.glGetIntegerv(GLES20.GL_VIEWPORT, view, 0)

                    GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, smallFbo)
                    GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0,
                        GLES20.GL_TEXTURE_2D, smallTex, 0)
                    GLES20.glViewport(0, 0, w, h)
                    copy.use()
                    copy.setSamplerTexIdUniform("uTex", inputTexId, 0)
                    copy.bindAttributesAndUniforms()
                    GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
                    pixels.position(0)
                    GLES20.glReadPixels(0, 0, w, h, GLES20.GL_RGBA, GLES20.GL_UNSIGNED_BYTE, pixels)

                    GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, output[0])
                    GLES20.glViewport(view[0], view[1], view[2], view[3])

                    val quad = corners()
                    val matrix = quad?.let { homography(it) }
                    var cropX = 1f
                    var cropY = 1f
                    if (quad != null && matrix != null) {
                        // shakal pehli dafa tay hoti hai taake picture phailti sukarti na lage
                        if (boxRatio == 0f) boxRatio = (length(quad[0], quad[1]) + length(quad[3], quad[2])) /
                            (length(quad[0], quad[3]) + length(quad[1], quad[2]))
                        if (photoRatio > boxRatio) cropX = boxRatio / photoRatio else cropY = photoRatio / boxRatio
                    }
                    program.use()
                    program.setSamplerTexIdUniform("uTex", inputTexId, 0)
                    program.setSamplerTexIdUniform("uImage", imageTex, 1)
                    program.setFloatsUniform("uH0", matrix?.get(0) ?: floatArrayOf(1f, 0f, 0f))
                    program.setFloatsUniform("uH1", matrix?.get(1) ?: floatArrayOf(0f, 1f, 0f))
                    program.setFloatsUniform("uH2", matrix?.get(2) ?: floatArrayOf(0f, 0f, 1f))
                    program.setFloatsUniform("uCrop", floatArrayOf(cropX, cropY))
                    program.setFloatUniform("uAspect", aspect)
                    program.setFloatUniform("uFound", if (matrix != null) 1f else 0f)
                    program.bindAttributesAndUniforms()
                    GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
                } catch (e: GlUtil.GlException) {
                    throw VideoFrameProcessingException(e, presentationTimeUs)
                }
            }

            override fun release() {
                super.release()
                if (smallFbo != 0) GLES20.glDeleteFramebuffers(1, intArrayOf(smallFbo), 0)
                if (smallTex != 0) GLES20.glDeleteTextures(1, intArrayOf(smallTex), 0)
                if (imageTex != 0) GLES20.glDeleteTextures(1, intArrayOf(imageTex), 0)
                try {
                    copy.delete()
                    program.delete()
                } catch (e: GlUtil.GlException) {
                    throw VideoFrameProcessingException(e)
                }
            }
        }
}
