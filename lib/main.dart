import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'dart:typed_data'; // ✅ Needed for Uint8List



void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: ImageTo3DPage(),
    );
  }
}

class ImageTo3DPage extends StatefulWidget {
  const ImageTo3DPage({super.key});
  @override
  State<ImageTo3DPage> createState() => _ImageTo3DPageState();
}

class _ImageTo3DPageState extends State<ImageTo3DPage> {
  String? modelUrl;
  bool isLoading = false;

  Future<void> pickAndUploadImage() async {
    setState(() {
      isLoading = true;
      modelUrl = null;
    });

    final result = await FilePicker.platform.pickFiles();
    if (result == null) {
      setState(() => isLoading = false);
      return;
    }

    final file = result.files.first;

    Uint8List fileBytes;
    if (file.bytes != null) {
      fileBytes = file.bytes!;
    } else if (file.path != null) {
      fileBytes = await File(file.path!).readAsBytes();
    } else {
      _showError('Could not read file bytes.');
      setState(() => isLoading = false);
      return;
    }

    var request = http.MultipartRequest(
      'POST',
      Uri.parse('http://192.168.8.15:8000/upload-image/'),
    );
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        fileBytes,
        filename: file.name,
      ),
    );

    try {
      final response = await request.send();

      if (response.statusCode == 200) {
        final respStr = await response.stream.bytesToString();
        final backendResp = jsonDecode(respStr);
        final returnedUrl = backendResp['url'];

        final fullUrl = 'http://192.168.8.15:8000$returnedUrl';

        setState(() {
          modelUrl = fullUrl;
          isLoading = false;
        });
      } else {
        setState(() => isLoading = false);
        _showError('Upload failed with status: ${response.statusCode}');
      }
    } catch (e) {
      setState(() => isLoading = false);
      _showError('Upload error: $e');
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Image to 3D Model')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            ElevatedButton(
              onPressed: isLoading ? null : pickAndUploadImage,
              child: Text(isLoading ? 'Processing...' : 'Pick & Upload Image'),
            ),
            const SizedBox(height: 20),
            if (modelUrl != null)
              Expanded(
                child: ModelViewer(
                      src: modelUrl!,
                      alt: 'Generated 3D Model',
                      autoRotate: true,
                      cameraControls: true,
                      backgroundColor: Colors.grey.shade200,

                      // ✅ Lock vertical orbit angle to 90deg
                      cameraOrbit: "0deg 90deg auto",
                      minCameraOrbit: "auto 90deg auto",
                      maxCameraOrbit: "auto 90deg auto",

                      disableZoom: false, // Optional: allow zoom
                    ),

              ),
          ],
        ),
      ),
    );
  }
}
