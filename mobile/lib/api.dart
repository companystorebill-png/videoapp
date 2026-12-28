import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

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
    if (r.statusCode >= 300) throw Exception('${r.statusCode}: $text');
    return jsonDecode(text);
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
