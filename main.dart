import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const SiteCameraApp());
}

class SiteCameraApp extends StatelessWidget {
  const SiteCameraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '현장 보드판 카메라',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1B5E20),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ImagePicker _picker = ImagePicker();

  final TextEditingController _prefixController = TextEditingController(text: '현장사진');
  int _currentNumber = 1;
  int _digits = 3;
  bool _includeDate = false;

  bool _useBoard = true;
  bool _boardAlignRight = false;
  final TextEditingController _projectController = TextEditingController(text: 'OO안전점검 용역');
  final TextEditingController _locationController = TextEditingController(text: '지상 1층');
  final TextEditingController _workController = TextEditingController(text: '균열');
  final TextEditingController _dateController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();

  bool _isProcessing = false;
  File? _lastSavedFile;
  String? _lastSavedName;

  @override
  void initState() {
    super.initState();
    _dateController.text = _todayString();
    _loadSettings();
  }

  @override
  void dispose() {
    _prefixController.dispose();
    _projectController.dispose();
    _locationController.dispose();
    _workController.dispose();
    _dateController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  String _todayString() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _prefixController.text = prefs.getString('prefix') ?? '현장사진';
      _currentNumber = prefs.getInt('currentNumber') ?? 1;
      _digits = prefs.getInt('digits') ?? 3;
      _includeDate = prefs.getBool('includeDate') ?? false;
      _useBoard = prefs.getBool('useBoard') ?? true;
      _boardAlignRight = prefs.getBool('boardAlignRight') ?? false;
      _projectController.text = prefs.getString('project') ?? 'OO안전점검 용역';
      _locationController.text = prefs.getString('location') ?? '지상 1층';
      _workController.text = prefs.getString('work') ?? '균열';
      _noteController.text = prefs.getString('note') ?? '';
    });
  }

  Future<void> _saveSettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('prefix', _prefixController.text);
    await prefs.setInt('currentNumber', _currentNumber);
    await prefs.setInt('digits', _digits);
    await prefs.setBool('includeDate', _includeDate);
    await prefs.setBool('useBoard', _useBoard);
    await prefs.setBool('boardAlignRight', _boardAlignRight);
    await prefs.setString('project', _projectController.text);
    await prefs.setString('location', _locationController.text);
    await prefs.setString('work', _workController.text);
    await prefs.setString('note', _noteController.text);
  }

  String _buildNextFileName() {
    String prefix = _prefixController.text.trim();
    if (prefix.isEmpty) prefix = '현장사진';
    prefix = prefix.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final numStr = _currentNumber.toString().padLeft(_digits, '0');

    if (_includeDate) {
      final now = DateTime.now();
      final dateStr =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      return '${dateStr}_${prefix}_$numStr.jpg';
    }
    return '${prefix}_$numStr.jpg';
  }

  Future<void> _takePictureAndSave() async {
    if (_isProcessing) return;

    await _saveSettings();

    final XFile? picked = await _picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 2560,
      maxHeight: 2560,
      imageQuality: 95,
    );

    if (picked == null) return;

    setState(() => _isProcessing = true);

    try {
      final hasPermission = await Gal.hasPermission(toAlbum: true);
      if (!hasPermission) {
        final granted = await Gal.requestPermission(toAlbum: true);
        if (!granted) {
          throw Exception('갤러리 저장 권한이 거부되었습니다.');
        }
      }

      final fileName = _buildNextFileName();
      final tempDir = await getTemporaryDirectory();
      final targetPath = '${tempDir.path}/$fileName';
      final targetFile = File(targetPath);

      if (_useBoard) {
        final Uint8List originalBytes = await picked.readAsBytes();
        final Uint8List composedBytes = await _drawWorksiteBoard(originalBytes);
        await targetFile.writeAsBytes(composedBytes, flush: true);
      } else {
        await File(picked.path).copy(targetPath);
      }

      await Gal.putImage(targetPath, album: '현장사진');

      setState(() {
        _lastSavedFile = targetFile;
        _lastSavedName = fileName;
        _currentNumber += 1;
      });
      await _saveSettings();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('저장 완료: $fileName (앨범: 현장사진)'),
            backgroundColor: const Color(0xFF1B5E20),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('저장 실패: $e'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
      }
    }
  }

  Future<Uint8List> _drawWorksiteBoard(Uint8List imageBytes) async {
    final ui.Codec codec = await ui.instantiateImageCodec(imageBytes);
    final ui.FrameInfo frame = await codec.getNextFrame();
    final ui.Image original = frame.image;

    final int w = original.width;
    final int h = original.height;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    canvas.drawImage(original, Offset.zero, Paint());

    final double minSide = math.min(w, h).toDouble();
    final double boardW = minSide * 0.45;
    final double margin = minSide * 0.03;
    final double fontSize = (boardW * 0.052).clamp(14.0, 64.0);
    final double hPad = fontSize * 0.55;
    final double vPad = fontSize * 0.42;
    final double strokeW = math.max(2.0, minSide * 0.0025);

    final double labelW = boardW * 0.28;
    final double valueW = boardW - labelW;

    final rows = <_BoardRow>[
      _BoardRow('용역명', _projectController.text.trim()),
      _BoardRow('위  치', _locationController.text.trim()),
      _BoardRow('손상명', _workController.text.trim()),
      _BoardRow('일  자', _dateController.text.trim()),
      if (_noteController.text.trim().isNotEmpty)
        _BoardRow('비  고', _noteController.text.trim()),
    ];

    final List<_MeasuredRow> measuredRows = [];
    double totalH = 0;

    for (final row in rows) {
      final labelPainter = TextPainter(
        text: TextSpan(
          text: row.label,
          style: TextStyle(
            color: const Color(0xFF1B5E20),
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: labelW - hPad);

      final valuePainter = TextPainter(
        text: TextSpan(
          text: row.value.isEmpty ? '-' : row.value,
          style: TextStyle(
            color: Colors.black,
            fontSize: fontSize,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 3,
        ellipsis: '...',
      )..layout(maxWidth: valueW - hPad * 2);

      final double rowH = math.max(labelPainter.height, valuePainter.height) + vPad * 2;
      measuredRows.add(_MeasuredRow(labelPainter, valuePainter, rowH));
      totalH += rowH;
    }

    final double startX = _boardAlignRight ? (w - margin - boardW) : margin;
    final double startY = h - margin - totalH;

    final bgPaint = Paint()..color = const Color(0xEBFFFFFF);
    final labelBgPaint = Paint()..color = const Color(0xEBE8F5E9);
    final borderPaint = Paint()
      ..color = const Color(0xFF1B5E20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW;

    final boardRect = Rect.fromLTWH(startX, startY, boardW, totalH);
    canvas.drawRect(boardRect, bgPaint);

    final labelColRect = Rect.fromLTWH(startX, startY, labelW, totalH);
    canvas.drawRect(labelColRect, labelBgPaint);

    double currentY = startY;
    for (int i = 0; i < measuredRows.length; i++) {
      final m = measuredRows[i];

      m.labelPainter.paint(
        canvas,
        Offset(
          startX + (labelW - m.labelPainter.width) / 2,
          currentY + (m.height - m.labelPainter.height) / 2,
        ),
      );

      m.valuePainter.paint(
        canvas,
        Offset(
          startX + labelW + hPad,
          currentY + (m.height - m.valuePainter.height) / 2,
        ),
      );

      currentY += m.height;

      if (i < measuredRows.length - 1) {
        canvas.drawLine(
          Offset(startX, currentY),
          Offset(startX + boardW, currentY),
          borderPaint,
        );
      }
    }

    canvas.drawLine(
      Offset(startX + labelW, startY),
      Offset(startX + labelW, startY + totalH),
      borderPaint,
    );
    canvas.drawRect(boardRect, borderPaint);

    final ui.Picture picture = recorder.endRecording();
    final ui.Image composed = await picture.toImage(w, h);
    final ByteData? pngData = await composed.toByteData(format: ui.ImageByteFormat.png);

    original.dispose();
    composed.dispose();
    codec.dispose();

    if (pngData == null) return imageBytes;

    return FlutterImageCompress.compressWithList(
      pngData.buffer.asUint8List(),
      minWidth: w,
      minHeight: h,
      quality: 92,
      format: CompressFormat.jpeg,
    );
  }

  @override
  Widget build(BuildContext context) {
    final nextFileName = _buildNextFileName();

    return Scaffold(
      appBar: AppBar(
        title: const Text('현장 보드판 카메라'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: '갤러리 열기',
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: () => Gal.open(),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 84),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              color: const Color(0xFFE8F5E9),
              elevation: 0,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '다음 저장 파일명',
                      style: TextStyle(fontSize: 12, color: Color(0xFF2E7D32)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      nextFileName,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1B5E20),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '1. 파일명 및 넘버링 설정',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _prefixController,
                      decoration: const InputDecoration(
                        labelText: '파일명(접두사)',
                        hintText: '예: A동_외벽균열',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Text('현재 번호: ', style: TextStyle(fontWeight: FontWeight.w500)),
                        IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          onPressed: _currentNumber > 1
                              ? () => setState(() => _currentNumber--)
                              : null,
                        ),
                        Text(
                          '$_currentNumber',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add_circle_outline),
                          onPressed: () => setState(() => _currentNumber++),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => setState(() => _currentNumber = 1),
                          child: const Text('1번으로 초기화'),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        const Text('번호 자릿수: '),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('3자리 (001)'),
                          selected: _digits == 3,
                          onSelected: (_) => setState(() => _digits = 3),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('4자리 (0001)'),
                          selected: _digits == 4,
                          onSelected: (_) => setState(() => _digits = 4),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('파일명 앞에 오늘 날짜 포함'),
                      subtitle: const Text('예: 20261207_현장사진_001.jpg'),
                      value: _includeDate,
                      onChanged: (val) => setState(() => _includeDate = val),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        '2. 작업현장 보드판 표시',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      subtitle: Text(_useBoard ? '사진 하단에 보드판이 합성됩니다.' : '보드판 없이 원본 그대로 저장됩니다.'),
                      value: _useBoard,
                      onChanged: (val) => setState(() => _useBoard = val),
                    ),
                    if (_useBoard) ...[
                      const Divider(),
                      Row(
                        children: [
                          const Text('보드판 위치: '),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('좌측 하단'),
                            selected: !_boardAlignRight,
                            onSelected: (_) => setState(() => _boardAlignRight = false),
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('우측 하단'),
                            selected: _boardAlignRight,
                            onSelected: (_) => setState(() => _boardAlignRight = true),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _buildBoardField(_projectController, '용역명'),
                      const SizedBox(height: 10),
                      _buildBoardField(_locationController, '위치'),
                      const SizedBox(height: 10),
                      _buildBoardField(_workController, '손상명'),
                      const SizedBox(height: 10),
                      _buildBoardField(_dateController, '촬영 일자'),
                      const SizedBox(height: 10),
                      _buildBoardField(_noteController, '비고 (미입력 시 생략)'),
                    ],
                  ],
                ),
              ),
            ),
            if (_lastSavedFile != null) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '최근 저장: $_lastSavedName',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          _lastSavedFile!,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: ElevatedButton.icon(
        onPressed: _isProcessing ? null : _takePictureAndSave,
        style: ElevatedButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
          elevation: 4,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          minimumSize: const Size(0, 42),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        icon: _isProcessing
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.camera_alt, size: 18),
        label: Text(
          _isProcessing ? '저장 처리 중...' : '기본 카메라로 촬영하기',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildBoardField(TextEditingController controller, String label) {
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }
}

class _BoardRow {
  final String label;
  final String value;
  _BoardRow(this.label, this.value);
}

class _MeasuredRow {
  final TextPainter labelPainter;
  final TextPainter valuePainter;
  final double height;
  _MeasuredRow(this.labelPainter, this.valuePainter, this.height);
}
