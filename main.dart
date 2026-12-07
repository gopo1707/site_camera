import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive_io.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart' hide XFile;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const SiteCameraApp());
}

class SiteCameraApp extends StatelessWidget {
  const SiteCameraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TG',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1B5E20),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class PhotoRecord {
  final String id;
  final String filePath;
  final String fileName;
  final String project;
  final String location;
  final String damage;
  final String date;
  final bool hasBoard;
  final int createdAtMs;

  PhotoRecord({
    required this.id,
    required this.filePath,
    required this.fileName,
    required this.project,
    required this.location,
    required this.damage,
    required this.date,
    required this.hasBoard,
    required this.createdAtMs,
  });

  PhotoRecord copyWith({String? fileName}) {
    return PhotoRecord(
      id: id,
      filePath: filePath,
      fileName: fileName ?? this.fileName,
      project: project,
      location: location,
      damage: damage,
      date: date,
      hasBoard: hasBoard,
      createdAtMs: createdAtMs,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'filePath': filePath,
        'fileName': fileName,
        'project': project,
        'location': location,
        'damage': damage,
        'date': date,
        'hasBoard': hasBoard,
        'createdAtMs': createdAtMs,
      };

  factory PhotoRecord.fromJson(Map<String, dynamic> json) {
    return PhotoRecord(
      id: json['id'] as String? ?? '',
      filePath: json['filePath'] as String? ?? '',
      fileName: json['fileName'] as String? ?? 'photo.jpg',
      project: json['project'] as String? ?? '',
      location: json['location'] as String? ?? '',
      damage: json['damage'] as String? ?? '',
      date: json['date'] as String? ?? '',
      hasBoard: json['hasBoard'] as bool? ?? true,
      createdAtMs: json['createdAtMs'] as int? ?? 0,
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

  int _tabIndex = 0;

  // 촬영 설정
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

  // 사진 정리 탭 상태
  List<PhotoRecord> _records = [];
  String _selectedProjectFilter = '전체';
  bool _isSelectionMode = false;
  final Set<String> _selectedIds = {};

  @override
  void initState() {
    super.initState();
    _dateController.text = _todayString();
    _loadSettings();
    _loadRecords();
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

  String _sanitizeName(String input, {String fallback = '미지정'}) {
    final cleaned = input.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return cleaned.isEmpty ? fallback : cleaned;
  }

  Future<Directory> _getPhotoDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/tg_photos');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> _loadRecords() async {
    try {
      final dir = await _getPhotoDir();
      final indexFile = File('${dir.path}/records.json');
      if (!await indexFile.exists()) return;

      final raw = await indexFile.readAsString();
      final decoded = jsonDecode(raw) as List<dynamic>;
      final loaded = <PhotoRecord>[];
      for (final item in decoded) {
        final rec = PhotoRecord.fromJson(Map<String, dynamic>.from(item as Map));
        if (rec.filePath.isNotEmpty && await File(rec.filePath).exists()) {
          loaded.add(rec);
        }
      }
      loaded.sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
      if (mounted) {
        setState(() => _records = loaded);
      }
    } catch (_) {
      // 손상된 인덱스 무시
    }
  }

  Future<void> _saveRecords() async {
    final dir = await _getPhotoDir();
    final indexFile = File('${dir.path}/records.json');
    final encoded = jsonEncode(_records.map((e) => e.toJson()).toList());
    await indexFile.writeAsString(encoded, flush: true);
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
    final prefix = _sanitizeName(_prefixController.text, fallback: '현장사진');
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

    final picked = await _picker.pickImage(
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
      final nowMs = DateTime.now().millisecondsSinceEpoch;

      // 1. 앱 전용 보관함(영구 저장소)에 저장
      final photoDir = await _getPhotoDir();
      final permanentPath = '${photoDir.path}/${nowMs}_$fileName';
      final permanentFile = File(permanentPath);

      if (_useBoard) {
        final Uint8List originalBytes = await picked.readAsBytes();
        final Uint8List composedBytes = await _drawWorksiteBoard(originalBytes);
        await permanentFile.writeAsBytes(composedBytes, flush: true);
      } else {
        await File(picked.path).copy(permanentPath);
      }

      // 2. 갤러리 'TG_현장사진' 앨범에 지정 파일명으로 별도 저장
      final tempDir = await getTemporaryDirectory();
      final galleryTempPath = '${tempDir.path}/$fileName';
      await permanentFile.copy(galleryTempPath);
      await Gal.putImage(galleryTempPath, album: 'TG_현장사진');
      try {
        await File(galleryTempPath).delete();
      } catch (_) {}

      // 3. 기록 추가
      final newRecord = PhotoRecord(
        id: '$nowMs',
        filePath: permanentPath,
        fileName: fileName,
        project: _projectController.text.trim(),
        location: _locationController.text.trim(),
        damage: _workController.text.trim(),
        date: _dateController.text.trim(),
        hasBoard: _useBoard,
        createdAtMs: nowMs,
      );

      setState(() {
        _records.insert(0, newRecord);
        _lastSavedFile = permanentFile;
        _lastSavedName = fileName;
        _currentNumber += 1;
      });
      await _saveRecords();
      await _saveSettings();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('저장 완료: $fileName (TG_현장사진)'),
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

  List<PhotoRecord> get _filteredRecords {
    if (_selectedProjectFilter == '전체') return _records;
    return _records.where((r) => _displayProject(r.project) == _selectedProjectFilter).toList();
  }

  String _displayProject(String p) => p.trim().isEmpty ? '용역명 미지정' : p.trim();

  List<String> get _projectFilters {
    final set = <String>{'전체'};
    for (final r in _records) {
      set.add(_displayProject(r.project));
    }
    return set.toList();
  }

  List<PhotoRecord> get _selectedRecords {
    return _records.where((r) => _selectedIds.contains(r.id)).toList();
  }

  Rect? _shareOrigin() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> _exportZip(List<PhotoRecord> targets) async {
    if (targets.isEmpty || _isProcessing) return;
    setState(() => _isProcessing = true);

    try {
      final tempDir = await getTemporaryDirectory();
      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
      final zipPath = '${tempDir.path}/TG_현장사진_$stamp.zip';

      final encoder = ZipFileEncoder();
      encoder.create(zipPath);

      final usedNames = <String>{};
      final sorted = [...targets]..sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));

      for (final rec in sorted) {
        final file = File(rec.filePath);
        if (!await file.exists()) continue;

        final folder = _sanitizeName(rec.project, fallback: '기타');
        var entryName = '$folder/${rec.fileName}';
        if (usedNames.contains(entryName)) {
          final dot = rec.fileName.lastIndexOf('.');
          final base = dot > 0 ? rec.fileName.substring(0, dot) : rec.fileName;
          final ext = dot > 0 ? rec.fileName.substring(dot) : '.jpg';
          int dup = 2;
          while (usedNames.contains('$folder/${base}_$dup$ext')) {
            dup++;
          }
          entryName = '$folder/${base}_$dup$ext';
        }
        usedNames.add(entryName);
        await encoder.addFile(file, entryName);
      }

      await encoder.close();

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(zipPath)],
          text: 'TG 현장사진 정리 (${sorted.length}장)',
          sharePositionOrigin: _shareOrigin(),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('ZIP 내보내기 실패: $e'), backgroundColor: Colors.red.shade700),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _shareImages(List<PhotoRecord> targets) async {
    if (targets.isEmpty || _isProcessing) return;
    setState(() => _isProcessing = true);

    try {
      final tempDir = await getTemporaryDirectory();
      final exportDir = Directory('${tempDir.path}/export_share');
      if (await exportDir.exists()) {
        await exportDir.delete(recursive: true);
      }
      await exportDir.create(recursive: true);

      final xfiles = <XFile>[];
      final usedNames = <String>{};
      final sorted = [...targets]..sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));

      for (final rec in sorted) {
        final file = File(rec.filePath);
        if (!await file.exists()) continue;

        var outName = rec.fileName;
        if (usedNames.contains(outName)) {
          final dot = rec.fileName.lastIndexOf('.');
          final base = dot > 0 ? rec.fileName.substring(0, dot) : rec.fileName;
          final ext = dot > 0 ? rec.fileName.substring(dot) : '.jpg';
          int dup = 2;
          while (usedNames.contains('${base}_$dup$ext')) {
            dup++;
          }
          outName = '${base}_$dup$ext';
        }
        usedNames.add(outName);
        final outPath = '${exportDir.path}/$outName';
        await file.copy(outPath);
        xfiles.add(XFile(outPath));
      }

      if (xfiles.isNotEmpty) {
        await SharePlus.instance.share(
          ShareParams(
            files: xfiles,
            text: 'TG 현장사진 ${xfiles.length}장',
            sharePositionOrigin: _shareOrigin(),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('공유 실패: $e'), backgroundColor: Colors.red.shade700),
        );
      }
    } finally {
      if (mounted) setState(() => _isProcessing = false);
    }
  }

  Future<void> _batchRenameDialog(List<PhotoRecord> targets) async {
    if (targets.isEmpty) return;
    final prefixCtrl = TextEditingController(
      text: _prefixController.text.trim().isEmpty ? '현장사진' : _prefixController.text.trim(),
    );
    final startCtrl = TextEditingController(text: '1');
    int digits = _digits;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('선택 ${targets.length}장 파일명 일괄 변경'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: prefixCtrl,
                decoration: const InputDecoration(
                  labelText: '새 파일명(접두사)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: startCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '시작 번호',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('자릿수: '),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('3자리'),
                    selected: digits == 3,
                    onSelected: (_) => setDialogState(() => digits = 3),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('4자리'),
                    selected: digits == 4,
                    onSelected: (_) => setDialogState(() => digits = 4),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('변경')),
          ],
        ),
      ),
    );

    if (confirmed != true) return;

    final newPrefix = _sanitizeName(prefixCtrl.text, fallback: '현장사진');
    int num = int.tryParse(startCtrl.text.trim()) ?? 1;
    if (num < 1) num = 1;

    // 촬영 순서대로 번호 부여
    final sorted = [...targets]..sort((a, b) => a.createdAtMs.compareTo(b.createdAtMs));
    final renameMap = <String, String>{};
    for (final rec in sorted) {
      final numStr = num.toString().padLeft(digits, '0');
      renameMap[rec.id] = '${newPrefix}_$numStr.jpg';
      num++;
    }

    setState(() {
      _records = _records.map((r) {
        final updated = renameMap[r.id];
        return updated != null ? r.copyWith(fileName: updated) : r;
      }).toList();
    });
    await _saveRecords();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${targets.length}장 파일명 일괄 변경 완료'),
          backgroundColor: const Color(0xFF1B5E20),
        ),
      );
    }
  }

  Future<void> _deleteRecords(List<PhotoRecord> targets) async {
    if (targets.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${targets.length}장 삭제'),
        content: const Text(
          'TG 앱 보관함에서 선택한 사진을 삭제합니다.\n(휴대폰 기본 갤러리의 TG_현장사진 앨범 사본은 유지됩니다.)',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('삭제'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final targetIds = targets.map((e) => e.id).toSet();
    for (final rec in targets) {
      try {
        final f = File(rec.filePath);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }

    setState(() {
      _records.removeWhere((r) => targetIds.contains(r.id));
      _selectedIds.removeAll(targetIds);
      if (_selectedIds.isEmpty) _isSelectionMode = false;
      if (_lastSavedFile != null && !(_lastSavedFile!.existsSync())) {
        _lastSavedFile = null;
        _lastSavedName = null;
      }
    });
    await _saveRecords();
  }

  void _openPhotoDetail(PhotoRecord rec) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppBar(
              automaticallyImplyLeading: false,
              title: Text(rec.fileName, style: const TextStyle(fontSize: 15)),
              actions: [
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
            Flexible(
              child: InteractiveViewer(
                child: Image.file(File(rec.filePath), fit: BoxFit.contain),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('용역명: ${_displayProject(rec.project)}'),
                  Text('위치: ${rec.location.isEmpty ? '-' : rec.location}'),
                  Text('손상명: ${rec.damage.isEmpty ? '-' : rec.damage}'),
                  Text('일자: ${rec.date.isEmpty ? '-' : rec.date}'),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.share, size: 18),
                        label: const Text('공유'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _shareImages([rec]);
                        },
                      ),
                      TextButton.icon(
                        icon: Icon(Icons.delete_outline, size: 18, color: Colors.red.shade700),
                        label: Text('삭제', style: TextStyle(color: Colors.red.shade700)),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _deleteRecords([rec]);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('TG'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: '갤러리 열기',
            icon: const Icon(Icons.photo_library_outlined),
            onPressed: () => Gal.open(),
          ),
        ],
      ),
      body: _tabIndex == 0 ? _buildCaptureTab() : _buildOrganizeTab(),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _tabIndex == 0
          ? ElevatedButton.icon(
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
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.camera_alt_outlined),
            selectedIcon: Icon(Icons.camera_alt),
            label: '촬영',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _records.isNotEmpty,
              label: Text('${_records.length}'),
              child: const Icon(Icons.folder_copy_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: _records.isNotEmpty,
              label: Text('${_records.length}'),
              child: const Icon(Icons.folder_copy),
            ),
            label: '사진 정리',
          ),
        ],
      ),
    );
  }

  Widget _buildCaptureTab() {
    final nextFileName = _buildNextFileName();

    return SingleChildScrollView(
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
                    '다음 저장 파일명 (TG_현장사진 앨범)',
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
    );
  }

  Widget _buildOrganizeTab() {
    final filtered = _filteredRecords;
    final filters = _projectFilters;
    if (!filters.contains(_selectedProjectFilter)) {
      _selectedProjectFilter = '전체';
    }

    if (_records.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            '아직 TG 앱으로 촬영한 사진이 없습니다.\n하단의 "촬영" 탭에서 사진을 찍으면 이곳에 자동 정리됩니다.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: Colors.black54, height: 1.5),
          ),
        ),
      );
    }

    return Column(
      children: [
        // 용역명 필터 칩
        SizedBox(
          height: 50,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            itemCount: filters.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (ctx, i) {
              final f = filters[i];
              return ChoiceChip(
                label: Text(f),
                selected: _selectedProjectFilter == f,
                onSelected: (_) {
                  setState(() {
                    _selectedProjectFilter = f;
                    _selectedIds.clear();
                  });
                },
              );
            },
          ),
        ),

        // 상단 선택 / 전체 ZIP 정리 바
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Text(
                _isSelectionMode
                    ? '${_selectedIds.length}장 선택됨'
                    : '총 ${filtered.length}장',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              if (_isSelectionMode) ...[
                TextButton(
                  onPressed: () {
                    setState(() {
                      if (_selectedIds.length == filtered.length) {
                        _selectedIds.clear();
                      } else {
                        _selectedIds
                          ..clear()
                          ..addAll(filtered.map((e) => e.id));
                      }
                    });
                  },
                  child: Text(_selectedIds.length == filtered.length ? '전체 해제' : '전체 선택'),
                ),
                TextButton(
                  onPressed: () {
                    setState(() {
                      _isSelectionMode = false;
                      _selectedIds.clear();
                    });
                  },
                  child: const Text('취소'),
                ),
              ] else ...[
                OutlinedButton.icon(
                  onPressed: () => setState(() => _isSelectionMode = true),
                  icon: const Icon(Icons.checklist, size: 18),
                  label: const Text('선택 정리'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _isProcessing ? null : () => _exportZip(filtered),
                  icon: const Icon(Icons.folder_zip_outlined, size: 18),
                  label: const Text('전체 ZIP'),
                ),
              ],
            ],
          ),
        ),

        // 사진 격자 목록
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(10),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 0.85,
            ),
            itemCount: filtered.length,
            itemBuilder: (ctx, i) {
              final rec = filtered[i];
              final selected = _selectedIds.contains(rec.id);

              return GestureDetector(
                onTap: () {
                  if (_isSelectionMode) {
                    setState(() {
                      if (selected) {
                        _selectedIds.remove(rec.id);
                      } else {
                        _selectedIds.add(rec.id);
                      }
                    });
                  } else {
                    _openPhotoDetail(rec);
                  }
                },
                onLongPress: () {
                  setState(() {
                    _isSelectionMode = true;
                    _selectedIds.add(rec.id);
                  });
                },
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selected ? const Color(0xFF1B5E20) : Colors.black12,
                      width: selected ? 3 : 1,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(File(rec.filePath), fit: BoxFit.cover),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          color: Colors.black.withOpacity(0.62),
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                rec.fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (rec.damage.isNotEmpty)
                                Text(
                                  rec.damage,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70, fontSize: 9),
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (_isSelectionMode)
                        Positioned(
                          top: 5,
                          right: 5,
                          child: CircleAvatar(
                            radius: 12,
                            backgroundColor:
                                selected ? const Color(0xFF1B5E20) : Colors.black45,
                            child: Icon(
                              selected ? Icons.check : Icons.circle_outlined,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        // 일괄 정리 하단 액션 바
        if (_isSelectionMode && _selectedIds.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: const BoxDecoration(
              color: Color(0xFFE8F5E9),
              border: Border(top: BorderSide(color: Colors.black12)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _BatchActionButton(
                  icon: Icons.folder_zip_outlined,
                  label: 'ZIP 보내기',
                  onTap: _isProcessing ? null : () => _exportZip(_selectedRecords),
                ),
                _BatchActionButton(
                  icon: Icons.share_outlined,
                  label: '사진 공유',
                  onTap: _isProcessing ? null : () => _shareImages(_selectedRecords),
                ),
                _BatchActionButton(
                  icon: Icons.drive_file_rename_outline,
                  label: '이름 변경',
                  onTap: () => _batchRenameDialog(_selectedRecords),
                ),
                _BatchActionButton(
                  icon: Icons.delete_outline,
                  label: '삭제',
                  color: Colors.red.shade700,
                  onTap: () => _deleteRecords(_selectedRecords),
                ),
              ],
            ),
          ),
      ],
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

class _BatchActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? color;

  const _BatchActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? const Color(0xFF1B5E20);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: c, size: 22),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w600)),
          ],
        ),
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
