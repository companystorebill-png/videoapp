import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

String friendly(Object e) {
  if (e is SocketException || e is http.ClientException) {
    return 'Server se connect nahi ho saka. Check karein ke server chal raha hai.';
  }
  if (e is TimeoutException) return 'Server ne der kar di. Dobara koshish karein.';
  return '$e'.replaceFirst('Exception: ', '');
}

class Api {
  static String base = 'http://127.0.0.1:8000';
  static String? token;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    base = prefs.getString('base') ?? base;
    token = prefs.getString('token');
  }

  static Future<void> logout() async {
    token = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('token');
  }

  static Map<String, String> get _auth =>
      {if (token != null) 'Authorization': 'Token $token'};

  static Future<dynamic> _read(http.Response r) async {
    if (r.statusCode == 401) await logout();
    final text = utf8.decode(r.bodyBytes);
    if (r.statusCode >= 300) {
      var message = 'Server error (${r.statusCode})';
      try {
        message = (jsonDecode(text) as Map)
            .values
            .map((v) => v is List ? v.join(' ') : '$v')
            .join('\n');
      } catch (_) {}
      throw Exception(message);
    }
    return text.isEmpty ? null : jsonDecode(text);
  }

  static Future<dynamic> _send(String method, String path, Map body) async {
    final request = http.Request(method, Uri.parse('$base$path'))
      ..headers.addAll({..._auth, 'Content-Type': 'application/json'})
      ..body = jsonEncode(body);
    final response = await request.send().timeout(const Duration(seconds: 20));
    return _read(await http.Response.fromStream(response));
  }

  static Future<void> login(
      String server, String username, String password, bool register) async {
    base = server.trim().replaceAll(RegExp(r'/+$'), '');
    token = null;
    final body = {'username': username.trim(), 'password': password};
    if (register) await _send('POST', '/api/register/', body);
    final data = await _send('POST', '/api/login/', body);
    token = data['token'] as String;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('base', base);
    await prefs.setString('token', token!);
  }

  static Future<List<dynamic>> captions(int videoId, String language) async {
    final r = await http.post(Uri.parse('$base/api/videos/$videoId/captions/'),
        headers: _auth, body: {'language': language}).timeout(const Duration(minutes: 10));
    return (await _read(r))['captions'] as List<dynamic>;
  }

  static Future<List<dynamic>> projects() async => await _read(await http
      .get(Uri.parse('$base/api/projects/'), headers: _auth)
      .timeout(const Duration(seconds: 20))) as List<dynamic>;

  static Future<void> deleteProject(int id) async => _read(await http
      .delete(Uri.parse('$base/api/projects/$id/'), headers: _auth)
      .timeout(const Duration(seconds: 20)));

  static Future<void> downloadVideo(int id, String path) async {
    final r = await http.get(Uri.parse('$base/api/videos/$id/download/'),
        headers: _auth);
    if (r.statusCode != 200) await _read(r);
    await File(path).writeAsBytes(r.bodyBytes);
  }

  static Future<List<dynamic>> musicList() async {
    final r = await http
        .get(Uri.parse('$base/api/music/'), headers: _auth)
        .timeout(const Duration(seconds: 20));
    return await _read(r) as List<dynamic>;
  }

  static Future<void> downloadMusic(int id, String path) async {
    final r = await http.get(Uri.parse('$base/api/music/$id/download/'),
        headers: _auth);
    if (r.statusCode != 200) throw Exception('Music download: ${r.statusCode}');
    await File(path).writeAsBytes(r.bodyBytes);
  }

  static Future<List<dynamic>> videoTemplates() async {
    final r = await http
        .get(Uri.parse('$base/api/templates/'), headers: _auth)
        .timeout(const Duration(seconds: 20));
    return await _read(r) as List<dynamic>;
  }

  static Future<void> downloadTemplate(int id, String path) async {
    final r = await http.get(Uri.parse('$base/api/templates/$id/download/'), headers: _auth);
    if (r.statusCode != 200) throw Exception('Template download: ${r.statusCode}');
    await File(path).writeAsBytes(r.bodyBytes);
  }

  static Future<int> upload(String path) async {
    final request = http.MultipartRequest('POST', Uri.parse('$base/api/videos/'))
      ..headers.addAll(_auth)
      ..files.add(await http.MultipartFile.fromPath('file', path));
    final response = await request.send();
    final data = await _read(await http.Response.fromStream(response));
    return data['id'] as int;
  }

  static Future<int> saveProject(int? id, String title, Map editData) async {
    final data = await _send(
      id == null ? 'POST' : 'PATCH',
      id == null ? '/api/projects/' : '/api/projects/$id/',
      {'title': title, 'edit_data': editData},
    );
    return data['id'] as int;
  }
}
