import 'package:flutter/material.dart';
import 'api.dart';
import 'main.dart';

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final server = TextEditingController(text: Api.base);
  final user = TextEditingController();
  final password = TextEditingController();
  bool busy = false;

  Future<void> submit() async {
    setState(() => busy = true);
    try {
      await Api.login(server.text, user.text, password.text);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const Editor()));
    } catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  void dispose() {
    server.dispose();
    user.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Login')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
            controller: server,
            decoration: const InputDecoration(labelText: 'Server address')),
        TextField(
            controller: user,
            decoration: const InputDecoration(labelText: 'Username')),
        TextField(
            controller: password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password')),
        const SizedBox(height: 24),
        FilledButton(
            onPressed: busy ? null : submit,
            child: const Text('Login')),
      ]),
    );
  }
}
