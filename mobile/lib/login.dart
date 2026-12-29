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
  bool hidden = true;

  Future<void> submit(bool register) async {
    setState(() => busy = true);
    try {
      await Api.login(server.text, user.text, password.text, register);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const Editor()));
    } catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(friendly(e))));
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
            controller: user,
            decoration: const InputDecoration(labelText: 'Username')),
        TextField(
            controller: password,
            obscureText: hidden,
            decoration: InputDecoration(
                labelText: 'Password',
                suffixIcon: IconButton(
                    onPressed: () => setState(() => hidden = !hidden),
                    icon: Icon(hidden ? Icons.visibility : Icons.visibility_off)))),
        const SizedBox(height: 24),
        FilledButton(
            onPressed: busy ? null : () => submit(false),
            child: const Text('Login')),
        TextButton(
            onPressed: busy ? null : () => submit(true),
            child: const Text('Naya account banayein')),
        ExpansionTile(
            title: const Text('Server settings'),
            initiallyExpanded: Api.base.contains('127.0.0.1'),
            maintainState: true,
            children: [
              TextField(
                  controller: server,
                  decoration: const InputDecoration(labelText: 'Server address')),
            ]),
      ]),
    );
  }
}
