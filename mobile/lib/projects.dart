import 'package:flutter/material.dart';
import 'api.dart';

class Projects extends StatefulWidget {
  const Projects({super.key});
  @override
  State<Projects> createState() => _ProjectsState();
}

class _ProjectsState extends State<Projects> {
  late Future<List<dynamic>> items = Api.projects();

  Future<void> remove(int id) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(title: const Text('Project delete karein?'), actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('Nahi')),
        TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('Delete')),
      ]),
    );
    if (yes != true) return;
    try {
      await Api.deleteProject(id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendly(e))));
      }
    }
    if (mounted) {
      setState(() {
        items = Api.projects();
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Saved projects')),
        body: FutureBuilder<List<dynamic>>(
          future: items,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) return Center(child: Text(friendly(snap.error!)));
            if (snap.data!.isEmpty) {
              return const Center(child: Text('Abhi koi project nahi'));
            }
            return ListView(children: [
              for (final p in snap.data!)
                ListTile(
                  title: Text('${p['title']}'),
                  subtitle: Text('${p['updated_at']}'.split('T').first),
                  onTap: () => Navigator.pop(context, p as Map),
                  trailing: IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () => remove(p['id'] as int)),
                ),
            ]);
          },
        ),
      );
}
