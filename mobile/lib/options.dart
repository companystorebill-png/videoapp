import 'package:flutter/material.dart';

Map<String, dynamic> defaultFx() => {
      'ratio': 0.0, 'rotate': 0, 'speed': 1.0,
      'bright': 0.0, 'gray': false, 'quality': 0, 'crop': 1.0,
      'contrast': 0.0, 'saturation': 0.0, 'fade': false, 'zoom': false,
      'textX': 0.0, 'nastaliq': false, 'shadow': false, 'sticker': '',
      'stickerX': 0.0, 'stickerY': 0.5, 'stickerSize': 120.0,
      'musicStart': 0.0, 'pitch': 1.0, 'voice': '',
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
              pick('Quality', 'quality', {'Original': 0, '720p': 720, '1080p': 1080}),
              pick('Urdu Nastaliq', 'nastaliq', {'Band': false, 'Chalu': true}),
              pick('Text shadow', 'shadow', {'Band': false, 'Chalu': true}),
              pick('Sticker', 'sticker', {'Koi nahi': '', '😀': '😀', '❤️': '❤️', '🔥': '🔥', '⭐': '⭐', '🌙': '🌙'}),
              const Text('Sticker size'),
              Slider(
                  value: (fx['stickerSize'] as num).toDouble(),
                  min: 60,
                  max: 300,
                  onChanged: (v) => update(() => fx['stickerSize'] = v)),
              pick('Awaaz badlein', 'pitch', {'Asli': 1.0, 'Bhari': 0.75, 'Bareek': 1.4}),
              const Text('Music kahan se shuru ho (seconds)'),
              Slider(
                  value: (fx['musicStart'] as num).toDouble(),
                  max: 180,
                  divisions: 180,
                  label: '${(fx['musicStart'] as num).round()}s',
                  onChanged: (v) => update(() => fx['musicStart'] = v)),
              pick('Fade in/out', 'fade', {'Band': false, 'Chalu': true}),
              pick('Dheere zoom', 'zoom', {'Band': false, 'Chalu': true}),
              for (final s in const [
                ['Crop zoom', 'crop', 1.0, 2.0],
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
