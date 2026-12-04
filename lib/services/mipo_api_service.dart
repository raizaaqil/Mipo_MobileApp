import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class MipoApiService {
  // Gunakan 10.0.2.2 untuk Android Emulator, atau localhost untuk Web/Windows/Desktop.
  // Jika pakai HP fisik, ganti dengan IP Wi-Fi laptop kamu (mis. http://192.168.1.10/mipo_backend).
  static String get baseUrl {
    if (!kIsWeb && Platform.isAndroid) {
      return 'http://10.0.2.2/mipo_backend';
    }
    return 'http://localhost/mipo_backend';
  }

  static Future<Map<String, dynamic>> authPost(Map<String, dynamic> payload) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api_auth.php'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(payload),
    );
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> getSchedulesAndPet(int userId) async {
    final response = await http.get(
      Uri.parse('$baseUrl/api_schedules.php?user_id=$userId'),
    );
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> manageSchedule(Map<String, dynamic> payload) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api_schedules.php'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(payload),
    );
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static Future<List<dynamic>> getUserFiles(int userId) async {
    final response = await http.get(
      Uri.parse('$baseUrl/api_files.php?user_id=$userId'),
    );
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (data['files'] as List<dynamic>?) ?? [];
  }

  static Future<Map<String, dynamic>> uploadFile({
    required int userId,
    required Uint8List bytes,
    required String fileName,
    required String kategoriFolder,
    required String deskripsiKonten,
    bool isPhoto = false,
  }) async {
    var request = http.MultipartRequest('POST', Uri.parse('$baseUrl/api_files.php'));
    request.fields['action'] = 'upload';
    request.fields['user_id'] = userId.toString();
    request.fields['kategori_folder'] = kategoriFolder;
    request.fields['deskripsi_konten'] = deskripsiKonten;
    request.fields['is_photo'] = isPhoto ? '1' : '0';
    request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: fileName));

    var streamedResponse = await request.send();
    var response = await http.Response.fromStream(streamedResponse);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> askSmartAi({
    required int userId,
    required String message,
    required String history,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api_smart_ai.php'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'action': 'chat',
        'user_id': userId,
        'message': message,
        'history': history,
      }),
    );
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> approveAiSchedules({
    required int userId,
    required List<dynamic> schedules,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api_smart_ai.php'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'action': 'approve_schedule',
        'user_id': userId,
        'schedules': schedules,
      }),
    );
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  static Future<Map<String, dynamic>> uploadProfilePhoto({
    required int userId,
    required Uint8List bytes,
    required String fileName,
  }) async {
    var request = http.MultipartRequest('POST', Uri.parse('$baseUrl/api_auth.php'));
    request.fields['action'] = 'upload_photo';
    request.fields['user_id'] = userId.toString();
    request.files.add(http.MultipartFile.fromBytes('photo', bytes, filename: fileName));

    var streamedResponse = await request.send();
    var response = await http.Response.fromStream(streamedResponse);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }


  static Future<Map<String, dynamic>> deleteFile({
    required int userId,
    required int fileId,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api_files.php'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'action': 'delete',
        'user_id': userId,
        'id': fileId,
      }),
    );
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

}
