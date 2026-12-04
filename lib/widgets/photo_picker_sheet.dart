import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../core/app_colors.dart';

class PickedPhotoResult {
  final Uint8List bytes;
  final String fileName;
  const PickedPhotoResult(this.bytes, this.fileName);
}

Future<PickedPhotoResult?> showPhotoPickerSheet(BuildContext context) async {
  return showModalBottomSheet<PickedPhotoResult>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            ListTile(
              leading: Icon(Icons.camera_alt_rounded, color: AppColors.tersier),
              title: const Text('Take Photo / Ambil Foto'),
              onTap: () async {
                final res = await _takePhoto(ctx);
                if (ctx.mounted) Navigator.pop(ctx, res);
              },
            ),
            ListTile(
              leading: Icon(Icons.photo_library_rounded, color: AppColors.tersier),
              title: const Text('Pick Photo / Pilih dari Galeri'),
              onTap: () async {
                final res = await _pickFromGallery(ctx);
                if (ctx.mounted) Navigator.pop(ctx, res);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

Future<PickedPhotoResult?> _pickFromGallery(BuildContext context) async {
  try {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (res == null || res.files.isEmpty) return null;
    final f = res.files.single;
    if (f.bytes == null) return null;
    return PickedPhotoResult(f.bytes!, f.name);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memilih foto: $e')),
      );
    }
    return null;
  }
}

Future<PickedPhotoResult?> _takePhoto(BuildContext context) async {
  try {
    final cameras = await availableCameras();
    if (!context.mounted) return null;
    if (cameras.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Kamera tidak tersedia di perangkat ini')),
      );
      return null;
    }
    return await Navigator.of(context).push<PickedPhotoResult>(
      MaterialPageRoute(
        builder: (_) => _TakePhotoScreen(camera: cameras.first),
      ),
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal membuka kamera: $e')),
      );
    }
    return null;
  }
}

class _TakePhotoScreen extends StatefulWidget {
  final CameraDescription camera;
  const _TakePhotoScreen({required this.camera});

  @override
  State<_TakePhotoScreen> createState() => _TakePhotoScreenState();
}

class _TakePhotoScreenState extends State<_TakePhotoScreen> {
  late final CameraController _controller;
  bool _ready = false;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    _controller = CameraController(widget.camera, ResolutionPreset.medium, enableAudio: false);
    _controller.initialize().then((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _capture() async {
    if (!_ready || _capturing) return;
    setState(() => _capturing = true);
    try {
      final file = await _controller.takePicture();
      final bytes = await file.readAsBytes();
      if (mounted) {
        Navigator.of(context).pop(PickedPhotoResult(bytes, file.name));
      }
    } catch (_) {
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Ambil Foto Profil'),
      ),
      body: _ready
          ? Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Center(child: CameraPreview(_controller)),
                Padding(
                  padding: const EdgeInsets.only(bottom: 32),
                  child: FloatingActionButton(
                    backgroundColor: Colors.white,
                    onPressed: _capture,
                    child: _capturing
                        ? const CircularProgressIndicator()
                        : const Icon(Icons.camera_alt_rounded, color: Colors.black),
                  ),
                ),
              ],
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
