import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  runApp(const Sam3DBodyApp());
}

class Sam3DBodyApp extends StatelessWidget {
  const Sam3DBodyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Virtual Closet Pro',
      theme: ThemeData(
        primarySwatch: Colors.indigo,
        useMaterial3: true,
        sliderTheme: const SliderThemeData(
          showValueIndicator: ShowValueIndicator.always,
        ),
      ),
      debugShowCheckedModeBanner: false,
      home: const VirtualClosetPage(),
    );
  }
}

// ============================================================================
// SERVICE LAYER
// ============================================================================

class ClosetService {
  // CONFIGURE YOUR BACKEND URL HERE
  final String baseUrl = 'https://YOUR_NGROK_URL_HERE.ngrok-free.app';
  
  static const Duration _timeout = Duration(minutes: 5);
  static const int _maxFileSizeBytes = 10 * 1024 * 1024; // 10MB

  Future<bool> healthCheck() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/'))
          .timeout(const Duration(seconds: 10));
      
      if (response.statusCode == 200) {
        var json = jsonDecode(response.body);
        print('✅ Server ready - Version: ${json['version']}');
        return true;
      }
      return false;
    } catch (e) {
      print('❌ Health check failed: $e');
      return false;
    }
  }

  Future<Map<String, dynamic>?> analyzeClothing(String clothingId) async {
    try {
      var request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/analyze_clothing'),
      );
      request.fields['clothing_id'] = clothingId;

      var streamedResponse = await request
          .send()
          .timeout(const Duration(seconds: 10));
      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
      return null;
    } catch (e) {
      print('❌ Analysis failed: $e');
      return null;
    }
  }

  Future<File?> generateTryOn({
    required File imageFile,
    required String clothingId,
    required String clothingType,
    required double fitScale,
    required double heightOffset,
    required bool usePCA,
    required bool useBinaryResponse,
    Function(String)? onProgress,
  }) async {
    // Validate file size
    final fileSize = await imageFile.length();
    if (fileSize > _maxFileSizeBytes) {
      onProgress?.call('❌ File too large. Max 10MB.');
      return null;
    }

    try {
      onProgress?.call('📤 Uploading image...');

      var request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/virtual_try_on'),
      );

      // Add image file
      request.files.add(
        await http.MultipartFile.fromPath(
          'file',
          imageFile.path,
          contentType: MediaType('image', 'jpeg'),
        ),
      );

      // Add parameters
      request.fields['clothing_id'] = clothingId;
      request.fields['clothing_type'] = clothingType;
      request.fields['fit_scale'] = fitScale.toString();
      request.fields['height_offset'] = heightOffset.toString();
      request.fields['use_pca'] = usePCA.toString();
      request.fields['response_format'] = useBinaryResponse ? 'binary' : 'base64';

      onProgress?.call('🤖 Running AI body reconstruction...');
      
      var streamedResponse = await request.send().timeout(_timeout);
      
      onProgress?.call('👕 Applying clothing with body measurements...');
      
      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        onProgress?.call('✅ Processing complete!');

        final tempDir = await getTemporaryDirectory();
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final outputFile = File('${tempDir.path}/tryon_$timestamp.glb');

        if (useBinaryResponse) {
          // Binary GLB response (research-compliant format)
          await outputFile.writeAsBytes(response.bodyBytes);
          
          // Parse headers for metadata
          final processingTime = response.headers['x-processing-time'];
          if (processingTime != null) {
            print('⏱️ Processing time: ${processingTime}s');
          }
        } else {
          // Base64 JSON response (enhanced format)
          var json = jsonDecode(response.body);
          String base64Glb = json['glb_base64'];
          
          // Decode and save
          final glbBytes = base64Decode(base64Glb);
          await outputFile.writeAsBytes(glbBytes);

          // Print metadata
          if (json['body_measurements'] != null) {
            print('📏 Body Measurements:');
            print('   Height: ${json['body_measurements']['body_height']?.toStringAsFixed(3)}m');
            print('   Shoulder: ${json['body_measurements']['shoulder_width']?.toStringAsFixed(3)}m');
          }
          print('⏱️ Processing: ${json['processing_time']?.toStringAsFixed(2)}s');
          print('📦 File size: ${json['file_size_kb']?.toStringAsFixed(1)}KB');
        }

        return outputFile;
      } else {
        // Parse error message
        try {
          var errorJson = jsonDecode(response.body);
          onProgress?.call('❌ ${errorJson['detail'] ?? 'Server error'}');
        } catch (_) {
          onProgress?.call('❌ Server error ${response.statusCode}');
        }
        return null;
      }
    } on TimeoutException {
      onProgress?.call('❌ Timeout - server took too long');
      return null;
    } catch (e) {
      onProgress?.call('❌ Error: ${e.toString()}');
      print('Full error: $e');
      return null;
    }
  }

  // Research-compliant endpoint (simple body reconstruction, no clothing)
  Future<File?> predictBodyMesh({
    required File imageFile,
    required bool useBinaryResponse,
    Function(String)? onProgress,
  }) async {
    try {
      onProgress?.call('📤 Uploading to /predict endpoint...');

      var request = http.MultipartRequest(
        'POST',
        Uri.parse('$baseUrl/predict?response_format=${useBinaryResponse ? 'binary' : 'base64'}'),
      );

      request.files.add(
        await http.MultipartFile.fromPath(
          'image', // Note: different field name for /predict
          imageFile.path,
          contentType: MediaType('image', 'jpeg'),
        ),
      );

      onProgress?.call('🤖 Running body reconstruction...');
      
      var streamedResponse = await request.send().timeout(_timeout);
      var response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        final tempDir = await getTemporaryDirectory();
        final outputFile = File('${tempDir.path}/body_${DateTime.now().millisecondsSinceEpoch}.glb');

        if (useBinaryResponse) {
          await outputFile.writeAsBytes(response.bodyBytes);
        } else {
          var json = jsonDecode(response.body);
          final glbBytes = base64Decode(json['glb_base64']);
          await outputFile.writeAsBytes(glbBytes);
        }

        onProgress?.call('✅ Body mesh generated!');
        return outputFile;
      } else {
        onProgress?.call('❌ Failed: ${response.statusCode}');
        return null;
      }
    } catch (e) {
      onProgress?.call('❌ Error: $e');
      return null;
    }
  }
}

// ============================================================================
// CLOTHING ITEM MODEL
// ============================================================================

class ClothingItem {
  final String id;
  final String name;
  final String type;
  final IconData icon;
  final Color color;

  const ClothingItem({
    required this.id,
    required this.name,
    required this.type,
    required this.icon,
    required this.color,
  });
}

// ============================================================================
// MAIN UI
// ============================================================================

class VirtualClosetPage extends StatefulWidget {
  const VirtualClosetPage({super.key});

  @override
  _VirtualClosetPageState createState() => _VirtualClosetPageState();
}

class _VirtualClosetPageState extends State<VirtualClosetPage> {
  final ClosetService _service = ClosetService();
  final ImagePicker _picker = ImagePicker();

  File? _selectedImage;
  File? _generatedModel;
  String _statusMessage = 'Connecting to server...';
  bool _isProcessing = false;
  bool _apiConnected = false;
  int _modelVersion = 0;

  // Wardrobe state
  String _selectedClothingId = 'none';
  String _selectedClothingType = 'tshirt';
  double _fitScale = 1.0;
  double _heightOffset = 0.0;

  // Advanced settings
  bool _usePCAAlignment = true;
  bool _useBinaryResponse = false;
  bool _useSimplePredict = false;

  final List<ClothingItem> _clothingItems = const [
    ClothingItem(id: 'none', name: 'No Clothes', type: 'none', icon: Icons.person, color: Colors.grey),
    ClothingItem(id: 'tshirt', name: 'Basic T-Shirt', type: 'tshirt', icon: Icons.checkroom, color: Colors.blue),
    ClothingItem(id: 'tshirt_red', name: 'Red T-Shirt', type: 'tshirt', icon: Icons.checkroom, color: Colors.red),
    ClothingItem(id: 'dress', name: 'Summer Dress', type: 'dress', icon: Icons.woman, color: Colors.pink),
    ClothingItem(id: 'jacket', name: 'Denim Jacket', type: 'jacket', icon: Icons.ac_unit, color: Colors.indigo),
    ClothingItem(id: 'hoodie', name: 'Casual Hoodie', type: 'tshirt', icon: Icons.accessibility_new, color: Colors.purple),
  ];

  ClothingItem get _selectedItem =>
      _clothingItems.firstWhere((item) => item.id == _selectedClothingId);

  @override
  void initState() {
    super.initState();
    _checkApiConnection();
  }

  @override
  void dispose() {
    _selectedImage?.delete().catchError((_) {});
    _generatedModel?.delete().catchError((_) {});
    super.dispose();
  }

  Future<void> _checkApiConnection() async {
    final isConnected = await _service.healthCheck();
    if (mounted) {
      setState(() {
        _apiConnected = isConnected;
        _statusMessage = isConnected
            ? '✅ Server Ready. Select an image to start.'
            : '❌ Server Offline. Check your backend URL in code.';
      });
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    final XFile? image = await _picker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1920,
      maxHeight: 1920,
    );
    
    if (image != null) {
      setState(() {
        _selectedImage = File(image.path);
        _generatedModel = null;
        _statusMessage = 'Image ready. Configure settings and tap Try On.';
      });
    }
  }

  Future<void> _analyzeClothing() async {
    if (_selectedClothingId == 'none') return;

    setState(() => _statusMessage = 'Analyzing ${_selectedItem.name}...');

    final info = await _service.analyzeClothing(_selectedClothingId);
    if (info != null && mounted) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('${_selectedItem.name} Analysis'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Vertices: ${info['vertices_count']}'),
                Text('Faces: ${info['faces_count']}'),
                const SizedBox(height: 8),
                const Text('Dimensions:', style: TextStyle(fontWeight: FontWeight.bold)),
                Text('  Width: ${info['dimensions'][0].toStringAsFixed(3)}m'),
                Text('  Height: ${info['dimensions'][1].toStringAsFixed(3)}m'),
                Text('  Depth: ${info['dimensions'][2].toStringAsFixed(3)}m'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }

    if (mounted) setState(() => _statusMessage = 'Analysis complete');
  }

  Future<void> _generate() async {
    if (_selectedImage == null) return;

    setState(() {
      _isProcessing = true;
      _statusMessage = 'Starting AI processing...';
    });

    File? modelFile;

    if (_useSimplePredict) {
      // Use research-compliant /predict endpoint
      modelFile = await _service.predictBodyMesh(
        imageFile: _selectedImage!,
        useBinaryResponse: _useBinaryResponse,
        onProgress: (msg) => setState(() => _statusMessage = msg),
      );
    } else {
      // Use enhanced /virtual_try_on endpoint
      modelFile = await _service.generateTryOn(
        imageFile: _selectedImage!,
        clothingId: _selectedClothingId,
        clothingType: _selectedClothingType,
        fitScale: _fitScale,
        heightOffset: _heightOffset,
        usePCA: _usePCAAlignment,
        useBinaryResponse: _useBinaryResponse,
        onProgress: (msg) => setState(() => _statusMessage = msg),
      );
    }

    if (mounted) {
      setState(() {
        _isProcessing = false;
        if (modelFile != null) {
          _generatedModel = modelFile;
          _modelVersion++;
          _statusMessage = '✅ Complete! Rotate model to view.';
        } else {
          _statusMessage = '❌ Failed. Check console for details.';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Virtual Closet Pro'),
        backgroundColor: Colors.indigo.shade50,
        elevation: 0,
        actions: [
          IconButton(
            icon: Icon(
              Icons.analytics_outlined,
              color: _selectedClothingId != 'none' ? Colors.indigo : Colors.grey,
            ),
            onPressed: _selectedClothingId != 'none' ? _analyzeClothing : null,
          ),
          IconButton(
            icon: Icon(Icons.refresh, color: _apiConnected ? Colors.green : Colors.red),
            onPressed: _checkApiConnection,
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: _showSettings,
          ),
        ],
      ),
      body: Column(
        children: [
          // Status bar
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            color: _isProcessing ? Colors.blue.shade50 : Colors.grey.shade100,
            child: Row(
              children: [
                if (_isProcessing) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                if (_isProcessing) const SizedBox(width: 12),
                Expanded(child: Text(_statusMessage, style: const TextStyle(fontSize: 13))),
              ],
            ),
          ),
          if (_isProcessing) const LinearProgressIndicator(),

          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  // Image preview
                  _buildImagePreview(),
                  const SizedBox(height: 16),

                  // Image source buttons
                  _buildImageSourceButtons(),
                  const Divider(height: 40),

                  // Wardrobe
                  if (!_useSimplePredict) ...[
                    _buildSectionHeader('Wardrobe', Icons.checkroom),
                    const SizedBox(height: 16),
                    _buildClothingGrid(),
                  ],

                  // Fit adjustments
                  if (_selectedClothingId != 'none' && !_useSimplePredict) ...[
                    const SizedBox(height: 24),
                    const Divider(),
                    const SizedBox(height: 16),
                    _buildSectionHeader('Fit Adjustment', Icons.tune),
                    const SizedBox(height: 16),
                    _buildFitControls(),
                  ],

                  const SizedBox(height: 24),

                  // Try on button
                  _buildTryOnButton(),
                  const SizedBox(height: 32),

                  // 3D viewer
                  if (_generatedModel != null) ...[
                    _buildSectionHeader('3D Result', Icons.view_in_ar),
                    const SizedBox(height: 16),
                    _build3DViewer(),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImagePreview() {
    return Center(
      child: GestureDetector(
        onTap: () => _pickImage(ImageSource.gallery),
        child: Container(
          height: 220,
          width: 220,
          decoration: BoxDecoration(
            color: Colors.grey.shade200,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade400, width: 2),
            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 10, offset: const Offset(0, 4))],
            image: _selectedImage != null ? DecorationImage(image: FileImage(_selectedImage!), fit: BoxFit.cover) : null,
          ),
          child: _selectedImage == null
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_a_photo, size: 50, color: Colors.grey.shade600),
                    const SizedBox(height: 8),
                    Text('Tap to select photo', style: TextStyle(color: Colors.grey.shade600)),
                  ],
                )
              : null,
        ),
      ),
    );
  }

  Widget _buildImageSourceButtons() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        OutlinedButton.icon(
          onPressed: _isProcessing ? null : () => _pickImage(ImageSource.gallery),
          icon: const Icon(Icons.photo_library),
          label: const Text('Gallery'),
        ),
        const SizedBox(width: 16),
        OutlinedButton.icon(
          onPressed: _isProcessing ? null : () => _pickImage(ImageSource.camera),
          icon: const Icon(Icons.camera_alt),
          label: const Text('Camera'),
        ),
      ],
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, color: Colors.indigo.shade700),
        const SizedBox(width: 8),
        Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.indigo.shade700)),
      ],
    );
  }

  Widget _buildClothingGrid() {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        childAspectRatio: 1,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: _clothingItems.length,
      itemBuilder: (context, index) {
        final item = _clothingItems[index];
        final isSelected = _selectedClothingId == item.id;
        return GestureDetector(
          onTap: () => setState(() {
            _selectedClothingId = item.id;
            _selectedClothingType = item.type;
          }),
          child: Container(
            decoration: BoxDecoration(
              color: isSelected ? item.color.withOpacity(0.2) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isSelected ? item.color : Colors.grey.shade300, width: isSelected ? 3 : 1),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(item.icon, size: 40, color: isSelected ? item.color : Colors.grey.shade600),
                const SizedBox(height: 8),
                Text(item.name, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildFitControls() {
    return Column(
      children: [
        _buildSlider('Size', _fitScale, 0.8, 1.3, (v) => setState(() => _fitScale = v), '${(_fitScale * 100).toInt()}%'),
        const SizedBox(height: 12),
        _buildSlider('Position', _heightOffset, -0.15, 0.15, (v) => setState(() => _heightOffset = v), _heightOffset.toStringAsFixed(2)),
      ],
    );
  }

  Widget _buildSlider(String label, double value, double min, double max, Function(double) onChanged, String display) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.grey.shade50, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(display, style: TextStyle(fontWeight: FontWeight.bold, color: Colors.indigo.shade700)),
            ],
          ),
          Slider(value: value, min: min, max: max, divisions: 25, activeColor: _selectedItem.color, onChanged: onChanged),
        ],
      ),
    );
  }

  Widget _buildTryOnButton() {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: _selectedItem.color,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.grey.shade300,
        ),
        onPressed: (_selectedImage != null && !_isProcessing) ? _generate : null,
        child: Text(_isProcessing ? 'PROCESSING...' : (_useSimplePredict ? 'GENERATE BODY' : 'TRY ON NOW'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ),
    );
  }

  Widget _build3DViewer() {
    return Container(
      height: 450,
      decoration: BoxDecoration(border: Border.all(color: Colors.indigo.shade200, width: 3), borderRadius: BorderRadius.circular(16)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: ModelViewer(
          key: ValueKey('model_$_modelVersion'),
          src: 'file://${_generatedModel!.path}',
          alt: 'Virtual Try-On Result',
          ar: true,
          autoRotate: false,
          cameraControls: true,
          backgroundColor: const Color(0xFFFAFAFA),
        ),
      ),
    );
  }

  void _showSettings() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Advanced Settings'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              title: const Text('PCA Auto-Straighten'),
              subtitle: const Text('Corrects tilted photos'),
              value: _usePCAAlignment,
              onChanged: (v) => setState(() => _usePCAAlignment = v),
            ),
            SwitchListTile(
              title: const Text('Binary GLB Response'),
              subtitle: const Text('Research-compliant format'),
              value: _useBinaryResponse,
              onChanged: (v) => setState(() => _useBinaryResponse = v),
            ),
            SwitchListTile(
              title: const Text('Use /predict Endpoint'),
              subtitle: const Text('Body only (no clothing)'),
              value: _useSimplePredict,
              onChanged: (v) => setState(() => _useSimplePredict = v),
            ),
          ],
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }
}