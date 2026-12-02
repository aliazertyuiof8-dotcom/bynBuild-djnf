import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AiVideoStudioApp());
}

class AiVideoStudioApp extends StatelessWidget {
  const AiVideoStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF0F766E),
      brightness: Brightness.light,
    );

    return MaterialApp(
      title: 'صانع الفيديو بالذكاء الاصطناعي',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: colorScheme,
        scaffoldBackgroundColor: const Color(0xFFF4F7F6),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide(color: Colors.grey.shade300),
          ),
        ),
      ),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const VideoGeneratorScreen(),
    );
  }
}

class VideoGeneratorScreen extends StatefulWidget {
  const VideoGeneratorScreen({super.key});

  @override
  State<VideoGeneratorScreen> createState() => _VideoGeneratorScreenState();
}

class _VideoGeneratorScreenState extends State<VideoGeneratorScreen> {
  final TextEditingController _promptController = TextEditingController();
  final TextEditingController _endpointController = TextEditingController();
  final TextEditingController _apiKeyController = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  int _durationSeconds = 5;
  final List<int> _durations = [3, 5, 8, 10];
  File? _selectedImage;
  bool _isGenerating = false;
  String? _errorMessage;
  String? _statusMessage;
  String? _downloadedVideoPath;

  @override
  void dispose() {
    _promptController.dispose();
    _endpointController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  Future<bool> _hasInternetConnection() async {
    try {
      final result = await InternetAddress.lookup('example.com').timeout(
        const Duration(seconds: 5),
      );
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    setState(() {
      _errorMessage = null;
    });

    try {
      if (source == ImageSource.camera) {
        final status = await Permission.camera.request();
        if (!status.isGranted) {
          setState(() {
            _errorMessage = 'تم رفض إذن الكاميرا. يمكنك اختيار صورة من المعرض أو تفعيل الإذن من الإعدادات.';
          });
          return;
        }
      } else {
        if (Platform.isAndroid) {
          final photosStatus = await Permission.photos.request();
          final storageStatus = await Permission.storage.request();
          if (!photosStatus.isGranted && !storageStatus.isGranted) {
            setState(() {
              _errorMessage = 'يرجى السماح بالوصول إلى الصور لاختيار صورة لتحريكها.';
            });
            return;
          }
        }
      }

      final XFile? picked = await _picker.pickImage(
        source: source,
        imageQuality: 90,
      );
      if (picked != null) {
        setState(() {
          _selectedImage = File(picked.path);
          _downloadedVideoPath = null;
          _statusMessage = null;
        });
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'تعذر اختيار الصورة: $e';
      });
    }
  }

  Future<void> _generateVideo() async {
    final prompt = _promptController.text.trim();
    final endpoint = _endpointController.text.trim();
    final apiKey = _apiKeyController.text.trim();

    setState(() {
      _errorMessage = null;
      _statusMessage = null;
      _downloadedVideoPath = null;
    });

    if (prompt.isEmpty && _selectedImage == null) {
      setState(() {
        _errorMessage = 'اكتب وصفًا للفيديو أو اختر صورة لتحريكها أولًا.';
      });
      return;
    }

    if (endpoint.isEmpty) {
      setState(() {
        _errorMessage = 'أدخل رابط نقطة نهاية API الخاصة بخدمة توليد الفيديو.';
      });
      return;
    }

    final parsedUri = Uri.tryParse(endpoint);
    if (parsedUri == null || !parsedUri.hasScheme || parsedUri.host.isEmpty) {
      setState(() {
        _errorMessage = 'صيغة رابط API غير صحيحة.';
      });
      return;
    }

    if (apiKey.isEmpty) {
      setState(() {
        _errorMessage = 'أدخل مفتاح API الخاص بالخدمة للمتابعة.';
      });
      return;
    }

    final online = await _hasInternetConnection();
    if (!online) {
      setState(() {
        _errorMessage = 'لا يوجد اتصال بالإنترنت. تحقق من الشبكة وحاول مرة أخرى.';
      });
      return;
    }

    setState(() {
      _isGenerating = true;
      _statusMessage = 'جاري إرسال الطلب وتوليد الفيديو ($_durationSeconds ثوانٍ)...';
    });

    try {
      String? base64Image;
      if (_selectedImage != null) {
        final bytes = await _selectedImage!.readAsBytes();
        base64Image = base64Encode(bytes);
      }

      final payload = <String, dynamic>{
        'prompt': prompt,
        'duration_seconds': _durationSeconds,
        'mode': _selectedImage != null ? 'image_to_video' : 'text_to_video',
        if (base64Image != null) 'image_base64': base64Image,
      };

      final response = await http
          .post(
            parsedUri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $apiKey',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 120));

      if (response.statusCode < 200 || response.statusCode >= 300) {
        setState(() {
          _errorMessage = 'فشل الطلب من الخادم (رمز الحالة ${response.statusCode}): ${response.body}';
          _statusMessage = null;
        });
        return;
      }

      final dynamic decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        setState(() {
          _errorMessage = 'استجابة الخادم غير متوقعة.';
          _statusMessage = null;
        });
        return;
      }

      final String? videoUrl = decoded['video_url']?.toString() ?? decoded['url']?.toString();
      final String? videoBase64 = decoded['video_base64']?.toString();

      final dir = await getApplicationDocumentsDirectory();
      final outFile = File('${dir.path}/ai_video_${DateTime.now().millisecondsSinceEpoch}.mp4');

      if (videoBase64 != null && videoBase64.isNotEmpty) {
        final videoBytes = base64Decode(videoBase64);
        await outFile.writeAsBytes(videoBytes);
        setState(() {
          _downloadedVideoPath = outFile.path;
          _statusMessage = 'تم إنشاء الفيديو وحفظه بنجاح.';
        });
      } else if (videoUrl != null && videoUrl.isNotEmpty) {
        final videoResp = await http
            .get(Uri.parse(videoUrl))
            .timeout(const Duration(seconds: 120));
        if (videoResp.statusCode >= 200 && videoResp.statusCode < 300) {
          await outFile.writeAsBytes(videoResp.bodyBytes);
          setState(() {
            _downloadedVideoPath = outFile.path;
            _statusMessage = 'تم إنشاء الفيديو وتنزيله بنجاح.';
          });
        } else {
          setState(() {
            _errorMessage = 'تعذر تنزيل ملف الفيديو من الرابط (رمز ${videoResp.statusCode}).';
            _statusMessage = null;
          });
        }
      } else {
        setState(() {
          _errorMessage = 'لم تُرجع الخدمة رابط فيديو أو بيانات فيديو صالحة.';
          _statusMessage = null;
        });
      }
    } on TimeoutException {
      setState(() {
        _errorMessage = 'انتهت مهلة الانتظار أثناء توليد الفيديو. حاول مرة أخرى.';
        _statusMessage = null;
      });
    } on SocketException {
      setState(() {
        _errorMessage = 'تعذر الاتصال بالخادم. تحقق من الاتصال بالإنترنت أو صحة الرابط.';
        _statusMessage = null;
      });
    } catch (e) {
      setState(() {
        _errorMessage = 'حدث خطأ أثناء إنشاء الفيديو: $e';
        _statusMessage = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isGenerating = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'مولّد الفيديو بالذكاء الاصطناعي',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: theme.colorScheme.primary,
        foregroundColor: Colors.white,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: Colors.grey.shade200),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'وصف الفيديو',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: _promptController,
                        maxLines: 4,
                        enabled: !_isGenerating,
                        decoration: const InputDecoration(
                          hintText: 'اكتب وصف المشهد والحركة التي تريد إنشاءها في الفيديو...',
                        ),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'مدة الفيديو',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: _durations.map((sec) {
                          final selected = _durationSeconds == sec;
                          return ChoiceChip(
                            label: Text('$sec ثوانٍ'),
                            selected: selected,
                            onSelected: _isGenerating
                                ? null
                                : (val) {
                                    if (val) {
                                      setState(() => _durationSeconds = sec);
                                    }
                                  },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 18),
                      const Text(
                        'تحريك صورة (اختياري)',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _isGenerating ? null : () => _pickImage(ImageSource.gallery),
                              icon: const Icon(Icons.photo_library_outlined),
                              label: const Text('اختيار صورة'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _isGenerating ? null : () => _pickImage(ImageSource.camera),
                              icon: const Icon(Icons.camera_alt_outlined),
                              label: const Text('التقاط صورة'),
                            ),
                          ),
                        ],
                      ),
                      if (_selectedImage != null) ...[
                        const SizedBox(height: 12),
                        Stack(
                          alignment: Alignment.topLeft,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Image.file(
                                _selectedImage!,
                                height: 190,
                                width: double.infinity,
                                fit: BoxFit.cover,
                              ),
                            ),
                            IconButton(
                              onPressed: _isGenerating
                                  ? null
                                  : () => setState(() => _selectedImage = null),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.black54,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.close),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Card(
                elevation: 0,
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                  side: BorderSide(color: Colors.grey.shade200),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'إعدادات خدمة الذكاء الاصطناعي',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _endpointController,
                        enabled: !_isGenerating,
                        keyboardType: TextInputType.url,
                        textDirection: TextDirection.ltr,
                        decoration: const InputDecoration(
                          hintText: 'API Endpoint URL',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _apiKeyController,
                        enabled: !_isGenerating,
                        obscureText: true,
                        textDirection: TextDirection.ltr,
                        decoration: const InputDecoration(
                          hintText: 'API Key',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: _isGenerating ? null : _generateVideo,
                  icon: _isGenerating
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                        )
                      : const Icon(Icons.movie_creation_outlined),
                  label: Text(
                    _isGenerating ? 'جاري الإنشاء...' : 'إنشاء الفيديو',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE6F4F1),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF99D5C9)),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: const TextStyle(color: Color(0xFF0B4F4A), fontWeight: FontWeight.w600),
                  ),
                ),
              ],
              if (_downloadedVideoPath != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  child: SelectableText(
                    'مسار ملف الفيديو المحفوظ:\n$_downloadedVideoPath',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFDECEC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFF5B7B1)),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: const TextStyle(color: Color(0xFF922B21), fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
