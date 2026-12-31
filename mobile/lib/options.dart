import 'package:flutter/material.dart';
import 'templates.dart';

Map<String, dynamic> defaultFx() => {
      'ratio': 0.0, 'rotate': 0, 'speed': 1.0,
      'bright': 0.0, 'gray': false, 'quality': 0, 'crop': 1.0,
      'contrast': 0.0, 'saturation': 0.0, 'fade': false, 'zoom': false,
      'textX': 0.0, 'texts': <dynamic>[], 'audios': <dynamic>[], 'videos': <dynamic>[], 'captions': <dynamic>[], 'captionStyle': 'plain', 'keys': <String, dynamic>{}, 'textKeys': <String, dynamic>{}, 'nastaliq': false, 'shadow': false, 'sticker': '',
      'stickerX': 0.0, 'stickerY': 0.5, 'stickerSize': 120.0,
      'musicStart': 0.0, 'pip': '', 'pipCorner': 'tr', 'mask': 'none', 'chroma': 'none', 'chromaImage': '', 'chromaTrack': false, 'audioFade': false, 'denoise': false, 'sfx': '', 'sfxList': [], 'zoomFrom': 1.0, 'zoomTo': 1.0, 'transition': 'none', 'effect': 'none',
      'panFromX': 0.0, 'panFromY': 0.0, 'panToX': 0.0, 'panToY': 0.0, 'textAnim': 'none', 'stickerFrom': 0.0, 'stickerTo': 1.0, 'stickerTurn': 0.0, 'fps': 0, 'cropX': 0.0, 'cropY': 0.0, 'pitch': 1.0, 'voice': '',
    };

Future<void> showOptions(BuildContext context, Map<String, dynamic> fx) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(builder: (context, update) {
        Widget pick(String title, String key, Map<String, Object> options) =>
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(title),
              for (final o in options.entries)
                ChoiceChip(
                    label: Text(o.key),
                    selected: fx[key] == o.value,
                    onSelected: (_) => update(() => fx[key] = o.value)),
            ]);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              pick('Size', 'ratio', {'Original': 0.0, '9:16': 9 / 16, '1:1': 1.0, '16:9': 16 / 9}),
              pick('Ghumayein', 'rotate', {'0°': 0, '90°': 90, '180°': 180, '270°': 270}),
              pick('Speed', 'speed', {'0.25x': 0.25, '0.5x': 0.5, '1x': 1.0, '1.5x': 1.5, '2x': 2.0, '4x': 4.0}),
              pick('Filter', 'gray', {'Rangeen': false, 'Black & white': true}),
              pick('Quality', 'quality', {'Original': 0, '720p': 720, '1080p': 1080, '4K': 2160}),
              pick('Urdu Nastaliq', 'nastaliq', {'Band': false, 'Chalu': true}),
              pick('Text shadow', 'shadow', {'Band': false, 'Chalu': true}),
              pick('Sticker', 'sticker', {'Koi nahi': '', for (final e in stickerEmojis) e: e}),
              const Text('Sticker size'),
              Slider(
                  value: (fx['stickerSize'] as num).toDouble(),
                  min: 60,
                  max: 300,
                  onChanged: (v) => update(() => fx['stickerSize'] = v)),
              pick('Awaaz fade', 'audioFade', {'Band': false, 'Chalu': true}),
              pick('Shor kam karein', 'denoise', {'Band': false, 'Chalu': true}),
              pick('Awaaz badlein', 'pitch', {'Asli': 1.0, 'Bhari': 0.75, 'Bareek': 1.4}),
              const Text('Music kahan se shuru ho (seconds)'),
              Slider(
                  value: (fx['musicStart'] as num).toDouble(),
                  max: 180,
                  divisions: 180,
                  label: '${(fx['musicStart'] as num).round()}s',
                  onChanged: (v) => update(() => fx['musicStart'] = v)),
              pick('FPS', 'fps', {'Original': 0, '24': 24, '30': 30}),
              pick('Text animation', 'textAnim', {'Koi nahi': 'none', 'Fade': 'fade', 'Upar aaye': 'slide'}),
              const Text('Sticker kab dikhe'),
              RangeSlider(
                  values: RangeValues((fx['stickerFrom'] as num).toDouble(), (fx['stickerTo'] as num).toDouble()),
                  onChanged: (v) => update(() {
                        fx['stickerFrom'] = v.start;
                        fx['stickerTo'] = v.end;
                      })),
              const Text('Sticker ghumayein'),
              Slider(
                  value: (fx['stickerTurn'] as num).toDouble(),
                  min: -180,
                  max: 180,
                  onChanged: (v) => update(() => fx['stickerTurn'] = v)),
              pick('Mask', 'mask', {'Koi nahi': 'none', 'Gol': 'circle', 'Gol kinare': 'round'}),
              pick('Green screen', 'chroma', {'Band': 'none', 'Kala': 'black', 'Safed': 'white', 'Neela': 'blue', 'Meri tasveer': 'image'}),
              pick('Chhoti video ki jagah', 'pipCorner', {'Upar baen': 'tl', 'Upar daen': 'tr', 'Neeche baen': 'bl', 'Neeche daen': 'br'}),
              pick('Fade in/out', 'fade', {'Band': false, 'Chalu': true}),
              pick('Transition', 'transition', {'Koi nahi': 'none', 'Kala fade': 'black', 'Safed flash': 'white', 'Zoom': 'zoom', 'Daen slide': 'slide', 'Upar slide': 'up', 'Palatna': 'flip', 'Sikurna': 'shrink'}),
              pick('Effect', 'effect', {'Koi nahi': 'none', 'Sepia': 'sepia', 'Ulte rang': 'invert', 'Garam': 'warm', 'Thanda': 'cool', 'Aaina': 'mirror', 'Vintage': 'vintage', 'Chamakdar': 'vivid', 'Noir': 'noir', 'Gulabi': 'pink', 'Cinema': 'cinema', 'Dhundla naram': 'soft', 'Sabz': 'forest', 'Raat': 'night'}),
              for (final k in const [
                ['Shuru ki jagah: baen / daen', 'panFromX'],
                ['Shuru ki jagah: neeche / upar', 'panFromY'],
                ['Aakhir ki jagah: baen / daen', 'panToX'],
                ['Aakhir ki jagah: neeche / upar', 'panToY'],
              ]) ...[
                Text(k[0]),
                Slider(
                    value: (fx[k[1]] as num).toDouble(),
                    min: -1,
                    max: 1,
                    onChanged: (v) => update(() => fx[k[1]] = v)),
              ],
              for (final k in const [['Keyframe: shuru ka zoom', 'zoomFrom'], ['Keyframe: aakhir ka zoom', 'zoomTo']]) ...[
                Text(k[0]),
                Slider(
                    value: (fx[k[1]] as num).toDouble(),
                    min: 1,
                    max: 2,
                    onChanged: (v) => update(() => fx[k[1]] = v)),
              ],
              for (final s in const [
                ['Crop zoom', 'crop', 1.0, 2.0],
                ['Crop: baen / daen', 'cropX', -1.0, 1.0],
                ['Crop: neeche / upar', 'cropY', -1.0, 1.0],
                ['Contrast', 'contrast', -0.5, 0.5],
                ['Saturation', 'saturation', -100.0, 100.0],
              ]) ...[
                Text(s[0] as String),
                Slider(
                    value: (fx[s[1]] as num).toDouble(),
                    min: s[2] as double,
                    max: s[3] as double,
                    onChanged: (v) => update(() => fx[s[1] as String] = v)),
              ],
              const Text('Brightness'),
              Slider(
                  value: (fx['bright'] as num).toDouble(),
                  min: -0.5,
                  max: 0.5,
                  onChanged: (v) => update(() => fx['bright'] = v)),
            ]),
          ),
        );
      }),
    );
