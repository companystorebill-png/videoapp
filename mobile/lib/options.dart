import 'package:flutter/material.dart';

Map<String, dynamic> defaultFx() => {
      'ratio': 0.0, 'rotate': 0, 'speed': 1.0,
      'bright': 0.0, 'gray': false, 'quality': 0,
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
              pick('Speed', 'speed', {'0.5x': 0.5, '1x': 1.0, '1.5x': 1.5, '2x': 2.0}),
              pick('Filter', 'gray', {'Rangeen': false, 'Black & white': true}),
              pick('Quality', 'quality', {'Original': 0, '720p': 720, '1080p': 1080}),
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
