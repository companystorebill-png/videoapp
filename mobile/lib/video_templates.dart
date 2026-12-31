import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'api.dart';

/// Server ke video templates. Wapas chuni hui video ka path deti hai.
class VideoTemplateGallery extends StatefulWidget {
  const VideoTemplateGallery({super.key});
  @override
  State<VideoTemplateGallery> createState() => _VideoTemplateGalleryState();
}

class _VideoTemplateGalleryState extends State<VideoTemplateGallery> {
  final list = Api.videoTemplates();
  bool busy = false;

  void show(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> preview(Map template) async {
    setState(() => busy = true);
    try {
      final dir = await getApplicationDocumentsDirectory();
      final path = '${dir.path}/template_${template['id']}.mp4';
      await Api.downloadTemplate(template['id'] as int, path);
      if (!mounted) return;
      final use = await Navigator.push<bool>(context,
          MaterialPageRoute(builder: (_) => TemplatePreview(path, '${template['title']}')));
      if (use == true && mounted) Navigator.pop(context, path);
    } catch (_) {
      if (mounted) show('Template download nahi hua');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> fromGallery() async {
    final file = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (file != null && mounted) Navigator.pop(context, file.path);
  }

  Widget card(IconData icon, String title, VoidCallback onTap) => Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
          onTap: busy ? null : onTap,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 48, color: const Color(0xFF69F0AE)),
            const SizedBox(height: 10),
            Padding(padding: const EdgeInsets.all(6), child: Text(title, textAlign: TextAlign.center)),
          ])));

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('Video templates')),
      body: FutureBuilder<List<dynamic>>(
          future: list,
          builder: (_, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final templates = snapshot.data ?? [];
            return Column(children: [
              if (busy) const LinearProgressIndicator(),
              if (snapshot.hasError || templates.isEmpty)
                Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(snapshot.hasError
                        ? 'Server se templates nahi mile'
                        : 'Abhi server par koi template nahi')),
              Expanded(
                  child: GridView.count(crossAxisCount: 2, padding: const EdgeInsets.all(8), children: [
                for (final t in templates)
                  card(Icons.play_circle_outline, '${(t as Map)['title']}', () => preview(t)),
                card(Icons.video_library_outlined, 'Gallery se video', fromGallery),
              ])),
            ]);
          }));
}

/// Template chala kar dikhati hai. "Istemal karein" par true deti hai.
class TemplatePreview extends StatefulWidget {
  const TemplatePreview(this.path, this.title, {super.key});
  final String path, title;
  @override
  State<TemplatePreview> createState() => _TemplatePreviewState();
}

class _TemplatePreviewState extends State<TemplatePreview> {
  late final player = VideoPlayerController.file(File(widget.path));

  @override
  void initState() {
    super.initState();
    player.initialize().then((_) {
      if (!mounted) return;
      player.setLooping(true);
      player.play();
      setState(() {});
    });
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
          child: player.value.isInitialized
              ? AspectRatio(aspectRatio: player.value.aspectRatio, child: VideoPlayer(player))
              : const CircularProgressIndicator()),
      bottomNavigationBar: SafeArea(
          child: Padding(
              padding: const EdgeInsets.all(12),
              child: FilledButton(
                  onPressed: () => Navigator.pop(context, true), child: const Text('Istemal karein')))));
}
