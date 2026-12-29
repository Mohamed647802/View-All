import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';
import 'core.dart';
import 'file_thumbs.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'stylus_support.dart';
import 'viewers.dart';

// ───────────────────────── Media Viewer (Video + Audio) ─────────────────────────

class MediaViewerScreen extends StatefulWidget {
  final FInfo file;
  final bool isVideo;
  const MediaViewerScreen(this.file, {required this.isVideo, super.key});
  @override
  State<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends State<MediaViewerScreen> {
  static const _ch = MethodChannel('com.viewall/media');
  Timer? _poller;
  int _textureId = -1;
  int _posMs = 0;
  int _durMs = 0;
  double _aspect = 16 / 9;
  double _speed = 1.0;
  bool _playing = false;
  bool _loop = false;
  bool _loading = true;
  bool _showOverlay = true;
  String? _error;

  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  @override
  void initState() {
    super.initState();
    _ch.setMethodCallHandler(_onNativeCall);
    _open();
  }

  Future<dynamic> _onNativeCall(MethodCall call) async {
    if (!mounted) return;
    switch (call.method) {
      case 'onSize':
        final m = call.arguments as Map?;
        final w = (m?['width'] as num?)?.toDouble() ?? 0;
        final h = (m?['height'] as num?)?.toDouble() ?? 0;
        if (w > 0 && h > 0) setState(() => _aspect = w / h);
      case 'onComplete':
        if (!_loop) {
          setState(() {
            _playing = false;
            _posMs = _durMs;
          });
        }
      case 'onError':
        setState(() => _error = '${call.arguments}');
    }
  }

  Future<void> _open() async {
    try {
      final res = await _ch.invokeMethod<Map>('open', {
        'path': widget.file.path,
        'isVideo': widget.isVideo,
      });
      if (!mounted) return;
      final tid = (res?['textureId'] as num?)?.toInt() ?? -1;
      final dur = (res?['durationMs'] as num?)?.toInt() ?? 0;
      final w = (res?['width'] as num?)?.toDouble() ?? 0;
      final h = (res?['height'] as num?)?.toDouble() ?? 0;
      setState(() {
        _textureId = tid;
        _durMs = math.max(0, dur);
        if (w > 0 && h > 0) _aspect = w / h;
        _playing = true;
        _loading = false;
      });
      _poller = Timer.periodic(const Duration(milliseconds: 300), (_) => _syncPos());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _syncPos() async {
    try {
      final res = await _ch.invokeMethod<Map>('position');
      if (!mounted || res == null) return;
      final pos = (res['positionMs'] as num?)?.toInt() ?? 0;
      final dur = (res['durationMs'] as num?)?.toInt() ?? _durMs;
      final pl = res['playing'] == true;
      setState(() {
        _posMs = pos.clamp(0, math.max(1, dur));
        _durMs = math.max(0, dur);
        _playing = pl;
      });
    } catch (_) {}
  }

  Future<void> _togglePlay() async {
    if (_playing) {
      await _ch.invokeMethod('pause');
      setState(() => _playing = false);
    } else {
      if (_durMs > 0 && _posMs >= _durMs - 200) {
        await _ch.invokeMethod('seek', {'ms': 0});
      }
      await _ch.invokeMethod('play');
      setState(() => _playing = true);
    }
  }

  Future<void> _seekTo(int ms) async {
    final target = ms.clamp(0, math.max(0, _durMs)).toInt();
    setState(() => _posMs = target);
    await _ch.invokeMethod('seek', {'ms': target});
  }

  Future<void> _cycleSpeed() async {
    final idx = _speeds.indexOf(_speed);
    final next = _speeds[(idx + 1) % _speeds.length];
    setState(() => _speed = next);
    await _ch.invokeMethod('speed', {'rate': next});
  }

  Future<void> _toggleLoop() async {
    final next = !_loop;
    setState(() => _loop = next);
    await _ch.invokeMethod('loop', {'loop': next});
  }

  String _fmtMs(int ms) {
    final sec = (ms / 1000).floor();
    final h = sec ~/ 3600;
    final m = (sec % 3600) ~/ 60;
    final s = sec % 60;
    if (h > 0) return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _poller?.cancel();
    _ch.setMethodCallHandler(null);
    _ch.invokeMethod('dispose').catchError((_) {});
    super.dispose();
  }

  Widget _controls() {
    final maxDur = math.max(1, _durMs).toDouble();
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: widget.isVideo ? 0.72 : 0.35),
        borderRadius: widget.isVideo ? null : BorderRadius.circular(20),
      ),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text(_fmtMs(_posMs), style: const TextStyle(color: Colors.white, fontSize: 12)),
            Expanded(
              child: Slider(
                value: _posMs.clamp(0, math.max(1, _durMs)).toDouble(),
                max: maxDur,
                onChanged: (v) => _seekTo(v.round()),
              ),
            ),
            Text(_fmtMs(_durMs), style: const TextStyle(color: Colors.white, fontSize: 12)),
          ]),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            IconButton(
              color: _loop ? Colors.lightBlueAccent : Colors.white70,
              tooltip: tr('تكرار', 'Loop'),
              icon: Icon(_loop ? Icons.repeat_one : Icons.repeat),
              onPressed: _toggleLoop,
            ),
            IconButton(
              color: Colors.white,
              iconSize: 30,
              icon: const Icon(Icons.replay_10),
              onPressed: () => _seekTo(_posMs - 10000),
            ),
            FilledButton(
              style: FilledButton.styleFrom(shape: const CircleBorder(), padding: const EdgeInsets.all(14)),
              onPressed: _togglePlay,
              child: Icon(_playing ? Icons.pause : Icons.play_arrow, size: 32),
            ),
            IconButton(
              color: Colors.white,
              iconSize: 30,
              icon: const Icon(Icons.forward_10),
              onPressed: () => _seekTo(_posMs + 10000),
            ),
            ActionChip(
              backgroundColor: Colors.white24,
              side: BorderSide.none,
              label: Text('${_speed}x', style: const TextStyle(color: Colors.white, fontSize: 12)),
              onPressed: _cycleSpeed,
            ),
          ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: widget.isVideo ? Colors.black : Colors.blueGrey.shade900,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Text(widget.file.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(icon: const Icon(Icons.share), onPressed: () => shareFile(widget.file.path)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.error_outline, color: Colors.redAccent, size: 52),
                      const SizedBox(height: 12),
                      Text(
                        tr('تعذّر تشغيل هذا الملف على مشغّل النظام:\n$_error', 'Cannot play media:\n$_error'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        icon: const Icon(Icons.share),
                        label: Text(t('share')),
                        onPressed: () => shareFile(widget.file.path),
                      ),
                    ]),
                  ),
                )
              : widget.isVideo
                  ? GestureDetector(
                      onTap: () => setState(() => _showOverlay = !_showOverlay),
                      child: Stack(fit: StackFit.expand, children: [
                        Center(
                          child: _textureId >= 0
                              ? AspectRatio(
                                  aspectRatio: _aspect.isFinite && _aspect > 0 ? _aspect : 16 / 9,
                                  child: Texture(textureId: _textureId),
                                )
                              : const Icon(Icons.movie, color: Colors.white54, size: 64),
                        ),
                        if (_showOverlay)
                          Positioned(left: 0, right: 0, bottom: 0, child: _controls()),
                      ]),
                    )
                  : Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Container(
                          width: 170,
                          height: 170,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: RadialGradient(
                              colors: [Colors.blue.shade400, Colors.indigo.shade900],
                            ),
                            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 20)],
                          ),
                          child: Icon(_playing ? Icons.graphic_eq : Icons.music_note, color: Colors.white, size: 78),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          widget.file.name,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white, fontSize: 18),
                        ),
                        const SizedBox(height: 6),
                        Text(fmtSize(widget.file.size), style: const TextStyle(color: Colors.white70)),
                        const SizedBox(height: 28),
                        _controls(),
                      ]),
                    ),
    );
  }
}

// ───────────────────────── Code / Text / CSV / JSON Viewer ─────────────────────────

class CodeViewerScreen extends StatefulWidget {
  final FInfo file;
  final bool forceViewOnly;
  const CodeViewerScreen(this.file, {this.forceViewOnly = false, super.key});
  @override
  State<CodeViewerScreen> createState() => _CodeViewerScreenState();
}

class _CodeViewerScreenState extends State<CodeViewerScreen> {
  static const _kWindowBytes = 1536 * 1024; // 1.5 MB window per chunk for giant logs/CSVs
  String _raw = '';
  int _totalBytes = 0;
  int _windowOffset = 0;
  bool _loading = true;
  bool _editing = false;
  bool _lineNumbers = true;
  bool _prettyJson = false;
  bool _csvTable = false;
  bool _searching = false;
  bool _sPenActive = false;
  StylusMode _sPenMode = StylusMode.navigate;
  double _fontSize = 14;
  String _query = '';
  String? _error;
  late TextEditingController _editCtrl;
  final _searchCtrl = TextEditingController();

  String get _ext => p.extension(widget.file.path).replaceFirst('.', '').toLowerCase();
  bool get _isJson => _ext == 'json';
  bool get _isCsv => _ext == 'csv';
  bool get _isWindowed => _totalBytes > _kWindowBytes;
  bool get _isReadOnly => widget.forceViewOnly || widget.file.path.contains('/cache/incoming/');

  @override
  void initState() {
    super.initState();
    _editCtrl = TextEditingController();
    _load();
  }

  Future<void> _load({int offset = 0}) async {
    try {
      final f = File(widget.file.path);
      final total = await f.length();
      final safeOffset = total == 0 ? 0 : offset.clamp(0, math.max(0, total - 1)).toInt();
      final toRead = math.min(_kWindowBytes, math.max(0, total - safeOffset));
      Uint8List bytes;
      if (total <= _kWindowBytes && safeOffset == 0) {
        bytes = await f.readAsBytes();
      } else {
        final raf = await f.open(mode: FileMode.read);
        try {
          await raf.setPosition(safeOffset);
          bytes = await raf.read(toRead);
        } finally {
          await raf.close().catchError((_) {});
        }
      }
      String text;
      try {
        text = utf8.decode(bytes, allowMalformed: total > _kWindowBytes);
      } catch (_) {
        text = latin1.decode(bytes);
      }
      if (!mounted) return;
      setState(() {
        _totalBytes = total;
        _windowOffset = safeOffset;
        _raw = text;
        _editCtrl.text = text;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  String _displayText() {
    if (_isJson && _prettyJson && !_isWindowed) {
      try {
        return const JsonEncoder.withIndent('  ').convert(jsonDecode(_raw));
      } catch (_) {}
    }
    return _raw;
  }

  Future<void> _save() async {
    final text = _editCtrl.text;
    final saveAsCopy = _isReadOnly || _isWindowed;
    try {
      final res = await atomicWriteString(
        targetPath: widget.file.path,
        content: text,
        isReadOnly: saveAsCopy,
        fallbackName: _isWindowed
            ? '${p.basenameWithoutExtension(widget.file.path)}_part.${_ext.isEmpty ? 'txt' : _ext}'
            : widget.file.name,
      );
      if (!mounted) return;
      setState(() {
        _raw = text;
        _editing = false;
      });
      if (saveAsCopy || res.usedFallback) {
        savedSnack(context, res.path);
      } else {
        notifyCmd(context, tr('تم حفظ التعديلات بأمان', 'Saved changes safely'), icon: Icons.check_circle);
      }
    } catch (e) {
      if (mounted) {
        notifyCmd(context, '${tr('خطأ في الحفظ', 'Save error')}: $e', icon: Icons.error_outline);
      }
    }
  }

  Widget _buildCsvView() {
    final lines = const LineSplitter().convert(_raw).where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return Center(child: Text(t('empty')));
    final rows = lines.take(400).map((line) {
      final out = <String>[];
      final sb = StringBuffer();
      var inQ = false;
      for (var i = 0; i < line.length; i++) {
        final ch = line[i];
        if (ch == '"') {
          inQ = !inQ;
        } else if (ch == ',' && !inQ) {
          out.add(sb.toString().trim());
          sb.clear();
        } else {
          sb.write(ch);
        }
      }
      out.add(sb.toString().trim());
      return out;
    }).toList();
    final cols = rows.fold<int>(0, (m, r) => math.max(m, r.length));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SingleChildScrollView(
        child: DataTable(
          headingRowColor: WidgetStateProperty.all(Colors.blue.withValues(alpha: 0.14)),
          columns: [
            for (var c = 0; c < cols; c++)
              DataColumn(label: Text(c < rows.first.length ? rows.first[c] : 'C${c + 1}')),
          ],
          rows: [
            for (final r in rows.skip(1))
              DataRow(cells: [
                for (var c = 0; c < cols; c++)
                  DataCell(Text(c < r.length ? r[c] : '', style: TextStyle(fontSize: _fontSize - 1))),
              ]),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    _editCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _displayText();
    final lines = const LineSplitter().convert(text);
    final matchCount = _query.isEmpty
        ? 0
        : lines.where((l) => l.toLowerCase().contains(_query)).length;
    final selectTextMode = _sPenActive && _sPenMode == StylusMode.selectText;
    final endByte = math.min(_totalBytes, _windowOffset + _kWindowBytes);

    final readerContent = _isCsv && _csvTable
        ? _buildCsvView()
        : Directionality(
            textDirection: RegExp(r'[\u0600-\u06FF]').hasMatch(text.length > 200 ? text.substring(0, 200) : text)
                ? TextDirection.rtl
                : TextDirection.ltr,
            child: AppScrollbar(
              builder: (_, sc) => ListView.builder(
                controller: sc,
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                itemCount: lines.length,
                itemBuilder: (_, i) {
                  final line = lines[i];
                  final hit = _query.isNotEmpty && line.toLowerCase().contains(_query);
                  return Container(
                    color: hit ? Colors.amber.withValues(alpha: 0.35) : null,
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (_lineNumbers)
                        SizedBox(
                          width: 42,
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: _fontSize - 2,
                              color: Colors.grey,
                            ),
                          ),
                        ),
                      Expanded(
                        child: AdaptiveStylusText(
                          line.isEmpty ? ' ' : line,
                          selectTextMode: selectTextMode,
                          style: TextStyle(
                            fontFamily: _ext == 'txt' || _ext == 'md' ? 'Tajawal' : 'monospace',
                            fontSize: _fontSize,
                          ),
                        ),
                      ),
                    ]),
                  );
                },
              ),
            ),
          );

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: '${t('search')} ${matchCount > 0 ? '($matchCount)' : ''}',
                  border: InputBorder.none,
                ),
                onChanged: (v) => setState(() => _query = v.toLowerCase()),
              )
            : Text(widget.file.name, overflow: TextOverflow.ellipsis),
        leading: _searching
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() {
                  _searching = false;
                  _query = '';
                  _searchCtrl.clear();
                }),
              )
            : null,
        actions: [
          if (_editing)
            FilledButton.icon(
              icon: const Icon(Icons.save, size: 17),
              label: Text(_isWindowed ? tr('حفظ جزء كنسخة', 'Save chunk') : tr('حفظ', 'Save')),
              onPressed: _save,
            )
          else ...[
            IconButton(
              tooltip: tr('أداة القلم S Pen', 'S Pen tool'),
              icon: Icon(
                Icons.draw_rounded,
                color: _sPenActive ? const Color(0xFF0288D1) : null,
              ),
              onPressed: () {
                setState(() {
                  _sPenActive = !_sPenActive;
                  if (_sPenActive) _sPenMode = AppState.defaultStylusMode.value;
                });
                notifyCmd(
                  context,
                  _sPenActive ? stylusModeDesc(_sPenMode) : tr('تم إيقاف شريط S Pen', 'S Pen toolbar hidden'),
                  icon: Icons.draw_rounded,
                );
              },
            ),
            IconButton(
              tooltip: t('search'),
              icon: const Icon(Icons.search),
              onPressed: () => setState(() => _searching = !_searching),
            ),
            IconButton(
              tooltip: tr('تعديل', 'Edit'),
              icon: const Icon(Icons.edit),
              onPressed: () => setState(() {
                _editCtrl.text = _raw;
                _editing = true;
              }),
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                switch (v) {
                  case 'inc':
                    setState(() => _fontSize = (_fontSize + 2).clamp(10, 28));
                  case 'dec':
                    setState(() => _fontSize = (_fontSize - 2).clamp(10, 28));
                  case 'lines':
                    setState(() => _lineNumbers = !_lineNumbers);
                  case 'json':
                    setState(() => _prettyJson = !_prettyJson);
                  case 'csv':
                    setState(() => _csvTable = !_csvTable);
                  case 'copy':
                    Clipboard.setData(ClipboardData(text: text));
                    notifyCmd(context, tr('تم نسخ النص', 'Copied text'), icon: Icons.copy);
                  case 'share':
                    shareFile(widget.file.path);
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'inc', child: Text(tr('تكبير الخط +', 'Font +'))),
                PopupMenuItem(value: 'dec', child: Text(tr('تصغير الخط -', 'Font -'))),
                CheckedPopupMenuItem(value: 'lines', checked: _lineNumbers, child: Text(tr('أرقام الأسطر', 'Line numbers'))),
                if (_isJson && !_isWindowed) CheckedPopupMenuItem(value: 'json', checked: _prettyJson, child: Text(tr('تنسيق JSON', 'Pretty JSON'))),
                if (_isCsv) CheckedPopupMenuItem(value: 'csv', checked: _csvTable, child: Text(tr('عرض جدول CSV', 'CSV Table'))),
                PopupMenuItem(value: 'copy', child: Text(tr('نسخ الكل', 'Copy all'))),
                PopupMenuItem(value: 'share', child: Text(t('share'))),
              ],
            ),
          ],
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : _editing
                  ? Column(children: [
                      if (_isWindowed)
                        Container(
                          width: double.infinity,
                          color: Colors.amber.withValues(alpha: 0.2),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Text(
                            tr('ملف كبير جداً: سيُحفظ هذا الجزء كنسخة جديدة لحماية الملف الأصلي.',
                                'Large file: this chunk will be saved as a new copy to protect the original.'),
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: TextField(
                            controller: _editCtrl,
                            maxLines: null,
                            expands: true,
                            style: TextStyle(fontFamily: 'monospace', fontSize: _fontSize),
                            decoration: const InputDecoration(border: OutlineInputBorder()),
                          ),
                        ),
                      ),
                    ])
                  : Column(children: [
                      if (_isWindowed)
                        Container(
                          color: Theme.of(context).colorScheme.surfaceContainerHighest,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          child: Row(children: [
                            Expanded(
                              child: Text(
                                '${tr('ملف كبير', 'Large file')} (${fmtSize(_totalBytes)}) • ${fmtSize(_windowOffset)}–${fmtSize(endByte)}',
                                style: const TextStyle(fontSize: 11.5),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.chevron_right),
                              onPressed: _windowOffset > 0 ? () => _load(offset: math.max(0, _windowOffset - _kWindowBytes)) : null,
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.chevron_left),
                              onPressed: endByte < _totalBytes ? () => _load(offset: _windowOffset + _kWindowBytes) : null,
                            ),
                          ]),
                        ),
                      Expanded(
                        child: StylusSmartWorkspace(
                          filePath: widget.file.path,
                          sectionKey: 'code_$_windowOffset',
                          barVisible: _sPenActive,
                          mode: _sPenMode,
                          onModeChanged: (m) => setState(() => _sPenMode = m),
                          onCloseBar: () => setState(() => _sPenActive = false),
                          child: readerContent,
                        ),
                      ),
                    ]),
    );
  }
}

// ───────────────────────── Archive Viewer (ZIP / TAR / GZ) ─────────────────────────

class _ArcEntry {
  final String name;
  final int size;
  final bool isFile;
  _ArcEntry(this.name, this.size, this.isFile);
}

Future<List<_ArcEntry>> _readArchiveEntries(String path) async {
  final low = path.toLowerCase();
  final ext = p.extension(low);
  if (ext == '.zip' || ext == '.epub') {
    final inp = InputFileStream(path);
    try {
      final arc = ZipDecoder().decodeStream(inp);
      return [for (final f in arc.files) _ArcEntry(f.name, f.size, f.isFile)];
    } finally {
      await inp.close();
    }
  } else if (ext == '.tar') {
    final inp = InputFileStream(path);
    try {
      final arc = TarDecoder().decodeStream(inp);
      return [for (final f in arc.files) _ArcEntry(f.name, f.size, f.isFile)];
    } finally {
      await inp.close();
    }
  } else if (ext == '.gz' || ext == '.tgz') {
    if (low.endsWith('.tar.gz') || ext == '.tgz') {
      final tmp = File(p.join(Directory.systemTemp.path, 'va_arc_${DateTime.now().microsecondsSinceEpoch}.tar'));
      final inp = InputFileStream(path);
      final out = OutputFileStream(tmp.path);
      try {
        GZipDecoder().decodeStream(inp, out);
      } finally {
        await inp.close();
        await out.close();
      }
      final tInp = InputFileStream(tmp.path);
      try {
        final arc = TarDecoder().decodeStream(tInp);
        return [for (final f in arc.files) _ArcEntry(f.name, f.size, f.isFile)];
      } finally {
        await tInp.close();
        await tmp.delete().catchError((_) => tmp);
      }
    }
    return [_ArcEntry(p.basenameWithoutExtension(path), await File(path).length(), true)];
  }
  return [];
}

Future<String?> _extractSingleEntry(Map<String, String> args) async {
  final path = args['path']!;
  final entryName = args['entry']!;
  final outDir = args['outDir']!;
  final low = path.toLowerCase();
  final ext = p.extension(low);

  Future<String?> pickFromArchive(Archive arc) async {
    for (final f in arc.files) {
      if (f.name == entryName && f.isFile) {
        final target = File(p.join(outDir, p.basename(f.name)));
        await target.parent.create(recursive: true);
        final out = OutputFileStream(target.path);
        try {
          f.writeContent(out);
        } finally {
          await out.close();
        }
        return target.path;
      }
    }
    return null;
  }

  if (ext == '.zip') {
    final inp = InputFileStream(path);
    try {
      return await pickFromArchive(ZipDecoder().decodeStream(inp));
    } finally {
      await inp.close();
    }
  } else if (ext == '.tar') {
    final inp = InputFileStream(path);
    try {
      return await pickFromArchive(TarDecoder().decodeStream(inp));
    } finally {
      await inp.close();
    }
  } else if (ext == '.gz' || ext == '.tgz') {
    final isTarGz = low.endsWith('.tar.gz') || ext == '.tgz';
    final tmpPath = isTarGz
        ? p.join(Directory.systemTemp.path, 'va_arc_${DateTime.now().microsecondsSinceEpoch}.tar')
        : p.join(outDir, p.basenameWithoutExtension(path));
    await File(tmpPath).parent.create(recursive: true);
    final inp = InputFileStream(path);
    final out = OutputFileStream(tmpPath);
    try {
      GZipDecoder().decodeStream(inp, out);
    } finally {
      await inp.close();
      await out.close();
    }
    if (!isTarGz) return tmpPath;
    final tInp = InputFileStream(tmpPath);
    try {
      return await pickFromArchive(TarDecoder().decodeStream(tInp));
    } finally {
      await tInp.close();
      await File(tmpPath).delete().catchError((_) => File(tmpPath));
    }
  }
  return null;
}

Future<int> _extractAllArchive(Map<String, String> args) async {
  final path = args['path']!;
  final outDir = args['outDir']!;
  final low = path.toLowerCase();
  final ext = p.extension(low);

  Future<int> dump(Archive arc) async {
    var count = 0;
    for (final f in arc.files) {
      final safeRel = f.name.replaceAll('..', '_');
      final targetPath = p.join(outDir, safeRel);
      if (f.isFile) {
        final file = File(targetPath);
        await file.parent.create(recursive: true);
        final out = OutputFileStream(targetPath);
        try {
          f.writeContent(out);
        } finally {
          await out.close();
        }
        count++;
      } else {
        await Directory(targetPath).create(recursive: true);
      }
    }
    return count;
  }

  if (ext == '.zip') {
    final inp = InputFileStream(path);
    try {
      return await dump(ZipDecoder().decodeStream(inp));
    } finally {
      await inp.close();
    }
  } else if (ext == '.tar') {
    final inp = InputFileStream(path);
    try {
      return await dump(TarDecoder().decodeStream(inp));
    } finally {
      await inp.close();
    }
  } else if (ext == '.gz' || ext == '.tgz') {
    final isTarGz = low.endsWith('.tar.gz') || ext == '.tgz';
    final tmpPath = isTarGz
        ? p.join(outDir, '.va_tmp.tar')
        : p.join(outDir, p.basenameWithoutExtension(path));
    await File(tmpPath).parent.create(recursive: true);
    final inp = InputFileStream(path);
    final out = OutputFileStream(tmpPath);
    try {
      GZipDecoder().decodeStream(inp, out);
    } finally {
      await inp.close();
      await out.close();
    }
    if (!isTarGz) return 1;
    final tInp = InputFileStream(tmpPath);
    try {
      return await dump(TarDecoder().decodeStream(tInp));
    } finally {
      await tInp.close();
      await File(tmpPath).delete().catchError((_) => File(tmpPath));
    }
  }
  return 0;
}

class ArchiveViewerScreen extends StatefulWidget {
  final FInfo file;
  const ArchiveViewerScreen(this.file, {super.key});
  @override
  State<ArchiveViewerScreen> createState() => _ArchiveViewerScreenState();
}

class _ArchiveViewerScreenState extends State<ArchiveViewerScreen> {
  List<_ArcEntry> _entries = [];
  bool _loading = true;
  bool _unsupported = false;
  String? _error;

  String get _ext => p.extension(widget.file.path).toLowerCase();

  @override
  void initState() {
    super.initState();
    if (_ext == '.rar' || _ext == '.7z') {
      _loading = false;
      _unsupported = true;
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final list = await compute(_readArchiveEntries, widget.file.path);
      if (!mounted) return;
      setState(() {
        _entries = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _extractAll() async {
    final outRoot = p.join(await outDirPath(), 'Extracted', p.basenameWithoutExtension(widget.file.path));
    await Directory(outRoot).create(recursive: true);
    if (!mounted) return;
    final count = await busy<int>(context, (st) async {
      st(tr('جاري فك الضغط...', 'Extracting...'));
      return compute(_extractAllArchive, {'path': widget.file.path, 'outDir': outRoot});
    });
    if (count != null && mounted) {
      loadIndex();
      notifyCmd(context, tr('تم استخراج $count ملف إلى View All/Extracted', 'Extracted $count files'), icon: Icons.folder_open);
    }
  }

  Future<void> _openEntry(_ArcEntry e) async {
    if (!e.isFile) return;
    final tmpDir = p.join(Directory.systemTemp.path, 'va_arc_${DateTime.now().microsecondsSinceEpoch}');
    final extracted = await busy<String?>(context, (st) async {
      st(e.name);
      return compute(_extractSingleEntry, {'path': widget.file.path, 'entry': e.name, 'outDir': tmpDir});
    });
    if (extracted != null && mounted) {
      openFile(context, infoOf(extracted), forceViewOnly: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.file.name, overflow: TextOverflow.ellipsis),
        actions: [
          if (!_unsupported && _entries.isNotEmpty)
            FilledButton.tonalIcon(
              icon: const Icon(Icons.unarchive, size: 17),
              label: Text(tr('فك الكل', 'Extract all')),
              onPressed: _extractAll,
            ),
          IconButton(icon: const Icon(Icons.share), onPressed: () => shareFile(widget.file.path)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _unsupported
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.folder_zip, size: 64, color: Colors.brown),
                      const SizedBox(height: 12),
                      Text(
                        tr('ملفات $_ext غير مدعومة للفك الداخلي المباشر بعد.\nيمكنك مشاركتها أو فتحها ببرنامج خارجي.',
                            '$_ext archives are not extracted natively yet.\nShare or open with an external extractor.'),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        icon: const Icon(Icons.share),
                        label: Text(t('share')),
                        onPressed: () => shareFile(widget.file.path),
                      ),
                    ]),
                  ),
                )
              : _error != null
                  ? Center(child: Text(_error!))
                  : _entries.isEmpty
                      ? Center(child: Text(t('empty')))
                      : AppScrollbar(
                          builder: (_, sc) => ListView.builder(
                            controller: sc,
                            itemCount: _entries.length,
                            itemBuilder: (_, i) {
                              final e = _entries[i];
                              final ft = e.isFile ? typeOf(e.name) : FType.other;
                              return ListTile(
                                leading: e.isFile
                                    ? Icon(iconOf(ft), color: colorOf(ft))
                                    : const FolderThumbnail(size: 36, radius: 8),
                                title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: e.isFile ? Text(fmtSize(e.size)) : null,
                                onTap: e.isFile ? () => _openEntry(e) : null,
                              );
                            },
                          ),
                        ),
    );
  }
}

// ───────────────────────── Office Viewer (DOCX / XLSX / PPTX + Legacy) ─────────────────────────

class _DocxBlock {
  final bool isTable;
  final bool isHeading;
  final String text;
  final List<List<String>> rows;
  _DocxBlock({this.isTable = false, this.isHeading = false, this.text = '', this.rows = const []});
}

class _XlsxSheet {
  final String name;
  final List<List<String>> rows;
  _XlsxSheet(this.name, this.rows);
}

class _OfficeData {
  final String kind; // docx, xlsx, pptx, legacy
  final List<_DocxBlock> docBlocks;
  final List<_XlsxSheet> sheets;
  final List<List<String>> slides;
  final String legacyText;
  _OfficeData({
    required this.kind,
    this.docBlocks = const [],
    this.sheets = const [],
    this.slides = const [],
    this.legacyText = '',
  });
}

int _colIdx(String ref) {
  final letters = ref.replaceAll(RegExp(r'[^A-Za-z]'), '').toUpperCase();
  var idx = 0;
  for (var i = 0; i < letters.length; i++) {
    idx = idx * 26 + (letters.codeUnitAt(i) - 64);
  }
  return math.max(0, idx - 1);
}

Future<_OfficeData> _parseOfficeFile(String path) async {
  final ext = p.extension(path).toLowerCase();

  if (ext == '.docx') {
    final inp = InputFileStream(path);
    try {
      final arc = ZipDecoder().decodeStream(inp);
      final docXml = arc.findFile('word/document.xml');
      if (docXml == null) return _OfficeData(kind: 'docx');
      final xml = XmlDocument.parse(utf8.decode(docXml.content, allowMalformed: true));
      final body = xml.findAllElements('body', namespace: '*').firstOrNull;
      final blocks = <_DocxBlock>[];
      if (body != null) {
        for (final node in body.childElements) {
          if (node.name.local == 'p') {
            final txt = node.findAllElements('t', namespace: '*').map((e) => e.innerText).join();
            if (txt.trim().isEmpty) continue;
            final pStyle = node.findAllElements('pStyle', namespace: '*').firstOrNull?.getAttribute('w:val') ?? '';
            final isH = pStyle.toLowerCase().contains('head') || pStyle.toLowerCase().contains('title');
            blocks.add(_DocxBlock(isHeading: isH, text: txt));
          } else if (node.name.local == 'tbl') {
            final rows = <List<String>>[];
            for (final tr in node.findElements('tr', namespace: '*')) {
              final row = <String>[];
              for (final tc in tr.findElements('tc', namespace: '*')) {
                final ct = tc.findAllElements('t', namespace: '*').map((e) => e.innerText).join(' ');
                row.add(ct.trim());
              }
              if (row.isNotEmpty) rows.add(row);
            }
            if (rows.isNotEmpty) blocks.add(_DocxBlock(isTable: true, rows: rows));
          }
        }
      }
      return _OfficeData(kind: 'docx', docBlocks: blocks);
    } finally {
      await inp.close();
    }
  }

  if (ext == '.xlsx') {
    final inp = InputFileStream(path);
    try {
      final arc = ZipDecoder().decodeStream(inp);
      final shared = <String>[];
      final ssFile = arc.findFile('xl/sharedStrings.xml');
      if (ssFile != null) {
        final doc = XmlDocument.parse(utf8.decode(ssFile.content, allowMalformed: true));
        for (final si in doc.findAllElements('si', namespace: '*')) {
          shared.add(si.findAllElements('t', namespace: '*').map((e) => e.innerText).join());
        }
      }
      final names = <String>[];
      final wbFile = arc.findFile('xl/workbook.xml');
      if (wbFile != null) {
        final doc = XmlDocument.parse(utf8.decode(wbFile.content, allowMalformed: true));
        for (final sh in doc.findAllElements('sheet', namespace: '*')) {
          names.add(sh.getAttribute('name') ?? 'Sheet');
        }
      }
      final sheetFiles = arc.files
          .where((f) => f.isFile && RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(f.name))
          .toList()
        ..sort((a, b) => a.name.compareTo(b.name));
      final sheets = <_XlsxSheet>[];
      for (var i = 0; i < sheetFiles.length; i++) {
        final xml = XmlDocument.parse(utf8.decode(sheetFiles[i].content, allowMalformed: true));
        final rows = <List<String>>[];
        for (final rowEl in xml.findAllElements('row', namespace: '*').take(250)) {
          final cells = <int, String>{};
          var maxC = -1;
          for (final c in rowEl.findElements('c', namespace: '*')) {
            final r = c.getAttribute('r') ?? '';
            final idx = r.isNotEmpty ? _colIdx(r) : (maxC + 1);
            final ty = c.getAttribute('t');
            var val = '';
            if (ty == 's') {
              final sIdx = int.tryParse(c.findElements('v', namespace: '*').firstOrNull?.innerText ?? '');
              if (sIdx != null && sIdx >= 0 && sIdx < shared.length) val = shared[sIdx];
            } else if (ty == 'inlineStr') {
              val = c.findAllElements('t', namespace: '*').map((e) => e.innerText).join();
            } else {
              val = c.findElements('v', namespace: '*').firstOrNull?.innerText ?? '';
            }
            cells[idx] = val;
            if (idx > maxC) maxC = idx;
          }
          if (maxC >= 0) {
            rows.add([for (var k = 0; k <= math.min(maxC, 40); k++) cells[k] ?? '']);
          }
        }
        sheets.add(_XlsxSheet(i < names.length ? names[i] : 'Sheet ${i + 1}', rows));
      }
      return _OfficeData(kind: 'xlsx', sheets: sheets);
    } finally {
      await inp.close();
    }
  }

  if (ext == '.pptx') {
    final inp = InputFileStream(path);
    try {
      final arc = ZipDecoder().decodeStream(inp);
      final slideFiles = arc.files
          .where((f) => f.isFile && RegExp(r'^ppt/slides/slide\d+\.xml$').hasMatch(f.name))
          .toList()
        ..sort((a, b) {
          int n(String s) => int.tryParse(RegExp(r'slide(\d+)\.xml').firstMatch(s)?.group(1) ?? '0') ?? 0;
          return n(a.name).compareTo(n(b.name));
        });
      final slides = <List<String>>[];
      for (final sf in slideFiles) {
        final xml = XmlDocument.parse(utf8.decode(sf.content, allowMalformed: true));
        final paras = <String>[];
        for (final pEl in xml.findAllElements('p', namespace: '*')) {
          final t = pEl.findAllElements('t', namespace: '*').map((e) => e.innerText).join().trim();
          if (t.isNotEmpty) paras.add(t);
        }
        slides.add(paras);
      }
      return _OfficeData(kind: 'pptx', slides: slides);
    } finally {
      await inp.close();
    }
  }

  // Legacy .doc / .xls / .ppt / .rtf readable text extraction fallback (capped at 8 MB to prevent OOM)
  final f = File(path);
  final total = await f.length();
  final toRead = math.min(total, 8 * 1024 * 1024);
  final raf = await f.open(mode: FileMode.read);
  Uint8List bytes;
  try {
    bytes = await raf.read(toRead);
  } finally {
    await raf.close().catchError((_) {});
  }
  if (ext == '.rtf') {
    var txt = latin1.decode(bytes);
    txt = txt.replaceAll(RegExp(r'\\[a-zA-Z]+-?\d* ?'), '').replaceAll(RegExp(r'[{}]'), '');
    return _OfficeData(kind: 'legacy', legacyText: txt.trim());
  }
  final runs = <String>[];
  final sb = StringBuffer();
  for (final b in bytes) {
    if ((b >= 32 && b <= 126) || b == 10 || b == 13) {
      sb.writeCharCode(b);
    } else {
      if (sb.length >= 6) runs.add(sb.toString().trim());
      sb.clear();
    }
  }
  if (sb.length >= 6) runs.add(sb.toString().trim());
  return _OfficeData(kind: 'legacy', legacyText: runs.join('\n').trim());
}

class OfficeViewerScreen extends StatefulWidget {
  final FInfo file;
  const OfficeViewerScreen(this.file, {super.key});
  @override
  State<OfficeViewerScreen> createState() => _OfficeViewerScreenState();
}

class _OfficeViewerScreenState extends State<OfficeViewerScreen> {
  _OfficeData? _data;
  bool _loading = true;
  bool _pcLayout = false;
  bool _sPenActive = false;
  StylusMode _sPenMode = StylusMode.navigate;
  int _sheetIdx = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await compute(_parseOfficeFile, widget.file.path);
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Widget _renderDocx(_OfficeData d, bool selectTextMode) {
    if (d.docBlocks.isEmpty) return Center(child: Text(t('empty')));
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final b in d.docBlocks)
          if (b.isTable)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Table(
                  defaultColumnWidth: const IntrinsicColumnWidth(),
                  border: TableBorder.all(color: Colors.grey.shade400),
                  children: [
                    for (final r in b.rows)
                      TableRow(children: [
                        for (final c in r)
                          Padding(padding: const EdgeInsets.all(6), child: Text(c, style: const TextStyle(fontSize: 13))),
                      ]),
                  ],
                ),
              ),
            )
          else
            Padding(
              padding: EdgeInsets.only(bottom: b.isHeading ? 10 : 6, top: b.isHeading ? 10 : 0),
              child: AdaptiveStylusText(
                b.text,
                selectTextMode: selectTextMode,
                textDirection: RegExp(r'[\u0600-\u06FF]').hasMatch(b.text) ? TextDirection.rtl : TextDirection.ltr,
                style: TextStyle(
                  fontSize: b.isHeading ? 19 : 15,
                  fontWeight: b.isHeading ? FontWeight.w900 : FontWeight.w700,
                  height: 1.5,
                  color: _pcLayout ? Colors.black87 : null,
                ),
              ),
            ),
      ],
    );
    if (_pcLayout) {
      return AppScrollbar(
        builder: (_, sc) => SingleChildScrollView(
          controller: sc,
          padding: const EdgeInsets.all(14),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Container(
              width: 720,
              padding: const EdgeInsets.all(36),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 12)],
              ),
              child: content,
            ),
          ),
        ),
      );
    }
    return AppScrollbar(
      builder: (_, sc) => SingleChildScrollView(controller: sc, padding: const EdgeInsets.all(16), child: content),
    );
  }

  Widget _renderXlsx(_OfficeData d) {
    if (d.sheets.isEmpty) return Center(child: Text(t('empty')));
    return DefaultTabController(
      length: d.sheets.length,
      child: Column(children: [
        TabBar(
          isScrollable: true,
          onTap: (i) => setState(() => _sheetIdx = i),
          tabs: [for (final s in d.sheets) Tab(text: s.name)],
        ),
        Expanded(
          child: TabBarView(children: [
            for (final s in d.sheets)
              s.rows.isEmpty
                  ? Center(child: Text(t('empty')))
                  : AppScrollbar(
                      builder: (_, sc) => SingleChildScrollView(
                        controller: sc,
                        padding: const EdgeInsets.all(8),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Table(
                            defaultColumnWidth: const IntrinsicColumnWidth(),
                            border: TableBorder.all(color: Colors.grey.shade400),
                            children: [
                              for (var rIdx = 0; rIdx < s.rows.length; rIdx++)
                                TableRow(
                                  decoration: rIdx == 0
                                      ? BoxDecoration(color: Colors.blue.withValues(alpha: 0.16))
                                      : null,
                                  children: [
                                    for (final cell in s.rows[rIdx])
                                      Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        child: Text(cell, style: const TextStyle(fontSize: 13)),
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
          ]),
        ),
      ]),
    );
  }

  Widget _renderPptx(_OfficeData d, bool selectTextMode) {
    if (d.slides.isEmpty) return Center(child: Text(t('empty')));
    return AppScrollbar(
      builder: (_, sc) => ListView.builder(
        controller: sc,
        padding: const EdgeInsets.all(12),
        itemCount: d.slides.length,
        itemBuilder: (_, i) {
          final paras = d.slides[i];
          return Card(
            elevation: 3,
            margin: const EdgeInsets.only(bottom: 14),
            color: _pcLayout ? Colors.white : null,
            child: _pcLayout
                ? AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: SingleChildScrollView(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text('${tr('شريحة', 'Slide')} ${i + 1}', style: const TextStyle(color: Colors.blue, fontSize: 12)),
                          const SizedBox(height: 6),
                          for (final txt in paras)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: AdaptiveStylusText(
                                txt,
                                selectTextMode: selectTextMode,
                                style: const TextStyle(color: Colors.black87, fontSize: 15),
                              ),
                            ),
                        ]),
                      ),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('${tr('شريحة', 'Slide')} ${i + 1}', style: const TextStyle(color: Colors.blue, fontSize: 12)),
                      const Divider(),
                      if (paras.isEmpty)
                        Text(tr('(شريحة صور أو فارغة)', '(Image/empty slide)'), style: const TextStyle(color: Colors.grey))
                      else
                        for (final txt in paras)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: AdaptiveStylusText(
                              txt,
                              selectTextMode: selectTextMode,
                              style: const TextStyle(fontSize: 14.5, height: 1.45),
                            ),
                          ),
                    ]),
                  ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final selectTextMode = _sPenActive && _sPenMode == StylusMode.selectText;
    final sectionKey = d == null ? 'office' : (d.kind == 'xlsx' ? 'xlsx_$_sheetIdx' : d.kind);

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.file.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: tr('أداة القلم S Pen', 'S Pen tool'),
            icon: Icon(
              Icons.draw_rounded,
              color: _sPenActive ? const Color(0xFF0288D1) : null,
            ),
            onPressed: () {
              setState(() {
                _sPenActive = !_sPenActive;
                if (_sPenActive) _sPenMode = AppState.defaultStylusMode.value;
              });
              notifyCmd(
                context,
                _sPenActive ? stylusModeDesc(_sPenMode) : tr('تم إيقاف شريط S Pen', 'S Pen toolbar hidden'),
                icon: Icons.draw_rounded,
              );
            },
          ),
          if (d != null && (d.kind == 'docx' || d.kind == 'pptx'))
            IconButton(
              tooltip: _pcLayout ? tr('وضع الموبايل', 'Mobile view') : tr('وضع الكمبيوتر', 'PC layout'),
              icon: Icon(_pcLayout ? Icons.smartphone : Icons.desktop_windows),
              onPressed: () => setState(() => _pcLayout = !_pcLayout),
            ),
          IconButton(icon: const Icon(Icons.share), onPressed: () => shareFile(widget.file.path)),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('$_error', textAlign: TextAlign.center)))
              : d == null
                  ? Center(child: Text(t('empty')))
                  : StylusSmartWorkspace(
                      filePath: widget.file.path,
                      sectionKey: sectionKey,
                      barVisible: _sPenActive,
                      mode: _sPenMode,
                      onModeChanged: (m) => setState(() => _sPenMode = m),
                      onCloseBar: () => setState(() => _sPenActive = false),
                      child: switch (d.kind) {
                        'docx' => _renderDocx(d, selectTextMode),
                        'xlsx' => _renderXlsx(d),
                        'pptx' => _renderPptx(d, selectTextMode),
                        _ => d.legacyText.isEmpty
                            ? Center(child: Text(tr('تعذّر قراءة هذا التنسيق القديم، يمكنك مشاركته', 'Cannot parse legacy file')))
                            : AppScrollbar(
                                builder: (_, sc) => SingleChildScrollView(
                                  controller: sc,
                                  padding: const EdgeInsets.all(14),
                                  child: AdaptiveStylusText(
                                    d.legacyText,
                                    selectTextMode: selectTextMode,
                                    style: const TextStyle(fontSize: 14, height: 1.45),
                                  ),
                                ),
                              ),
                      },
                    ),
    );
  }
}

// ───────────────────────── EPUB Book Viewer ─────────────────────────

class _EpubChapter {
  final String title;
  final String text;
  _EpubChapter(this.title, this.text);
}

Future<List<_EpubChapter>> _parseEpub(String path) async {
  final inp = InputFileStream(path);
  try {
    final arc = ZipDecoder().decodeStream(inp);
    final container = arc.findFile('META-INF/container.xml');
    if (container == null) return [];
    final cXml = XmlDocument.parse(utf8.decode(container.content, allowMalformed: true));
    final opfPath = cXml.findAllElements('rootfile', namespace: '*').firstOrNull?.getAttribute('full-path');
    if (opfPath == null) return [];
    final opfFile = arc.findFile(opfPath);
    if (opfFile == null) return [];
    final opfDir = p.posix.dirname(opfPath);
    final opfXml = XmlDocument.parse(utf8.decode(opfFile.content, allowMalformed: true));
    final manifest = <String, String>{};
    for (final item in opfXml.findAllElements('item', namespace: '*')) {
      final id = item.getAttribute('id');
      final href = item.getAttribute('href');
      if (id != null && href != null) manifest[id] = Uri.decodeFull(href);
    }
    final chapters = <_EpubChapter>[];
    var idx = 1;
    for (final ref in opfXml.findAllElements('itemref', namespace: '*')) {
      final idref = ref.getAttribute('idref');
      final href = manifest[idref];
      if (href == null) continue;
      final full = opfDir == '.' ? href : p.posix.normalize(p.posix.join(opfDir, href));
      final entry = arc.findFile(full);
      if (entry == null) continue;
      final html = html_parser.parse(utf8.decode(entry.content, allowMalformed: true));
      final title = html.querySelector('title, h1, h2')?.text.trim();
      final body = html.body?.text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim() ?? '';
      if (body.isNotEmpty) {
        chapters.add(_EpubChapter((title?.isNotEmpty == true ? title! : 'Chapter $idx'), body));
        idx++;
      }
    }
    return chapters;
  } finally {
    await inp.close();
  }
}

class EpubViewerScreen extends StatefulWidget {
  final FInfo file;
  const EpubViewerScreen(this.file, {super.key});
  @override
  State<EpubViewerScreen> createState() => _EpubViewerScreenState();
}

class _EpubViewerScreenState extends State<EpubViewerScreen> {
  List<_EpubChapter> _chapters = [];
  int _cur = 0;
  int _themeMode = 0; // 0 light, 1 sepia, 2 night
  double _fontSize = 17;
  bool _loading = true;
  bool _sPenActive = false;
  StylusMode _sPenMode = StylusMode.navigate;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await compute(_parseEpub, widget.file.path);
      if (!mounted) return;
      setState(() {
        _chapters = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Color get _bg => switch (_themeMode) { 1 => const Color(0xFFF4ECD8), 2 => const Color(0xFF14171A), _ => Colors.white };
  Color get _fg => switch (_themeMode) { 1 => const Color(0xFF4A3B28), 2 => Colors.white70, _ => Colors.black87 };

  void _showChapters() {
    showModalBottomSheet(
      context: context,
      builder: (b) => SafeArea(
        child: ListView.builder(
          itemCount: _chapters.length,
          itemBuilder: (_, i) => ListTile(
            selected: i == _cur,
            title: Text(_chapters[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () {
              Navigator.pop(b);
              setState(() => _cur = i);
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ch = _chapters.isNotEmpty ? _chapters[_cur] : null;
    final rtl = ch != null && RegExp(r'[\u0600-\u06FF]').hasMatch(ch.text.length > 200 ? ch.text.substring(0, 200) : ch.text);
    final selectTextMode = _sPenActive && _sPenMode == StylusMode.selectText;
    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        title: Text(ch?.title ?? widget.file.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: tr('أداة القلم S Pen', 'S Pen tool'),
            icon: Icon(
              Icons.draw_rounded,
              color: _sPenActive ? const Color(0xFF0288D1) : null,
            ),
            onPressed: () {
              setState(() {
                _sPenActive = !_sPenActive;
                if (_sPenActive) _sPenMode = AppState.defaultStylusMode.value;
              });
              notifyCmd(
                context,
                _sPenActive ? stylusModeDesc(_sPenMode) : tr('تم إيقاف شريط S Pen', 'S Pen toolbar hidden'),
                icon: Icons.draw_rounded,
              );
            },
          ),
          if (_chapters.isNotEmpty)
            IconButton(tooltip: tr('الفصول', 'Chapters'), icon: const Icon(Icons.menu_book), onPressed: _showChapters),
          IconButton(icon: const Icon(Icons.text_decrease), onPressed: () => setState(() => _fontSize = (_fontSize - 2).clamp(12, 30))),
          IconButton(icon: const Icon(Icons.text_increase), onPressed: () => setState(() => _fontSize = (_fontSize + 2).clamp(12, 30))),
          IconButton(
            tooltip: tr('لون القراءة', 'Reader theme'),
            icon: Icon(_themeMode == 2 ? Icons.dark_mode : _themeMode == 1 ? Icons.auto_stories : Icons.light_mode),
            onPressed: () => setState(() => _themeMode = (_themeMode + 1) % 3),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text(_error!))
              : ch == null
                  ? Center(child: Text(t('empty')))
                  : StylusSmartWorkspace(
                      filePath: widget.file.path,
                      sectionKey: 'epub_ch_$_cur',
                      barVisible: _sPenActive,
                      mode: _sPenMode,
                      onModeChanged: (m) => setState(() => _sPenMode = m),
                      onCloseBar: () => setState(() => _sPenActive = false),
                      child: AppScrollbar(
                        builder: (_, sc) => SingleChildScrollView(
                          controller: sc,
                          padding: const EdgeInsets.all(18),
                          child: AdaptiveStylusText(
                            ch.text,
                            selectTextMode: selectTextMode,
                            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                            style: TextStyle(fontFamily: 'Amiri', fontSize: _fontSize, height: 1.7, color: _fg),
                          ),
                        ),
                      ),
                    ),
      bottomNavigationBar: _chapters.length > 1
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.chevron_right),
                    label: Text(tr('السابق', 'Prev')),
                    onPressed: _cur > 0 ? () => setState(() => _cur--) : null,
                  ),
                  Text('${_cur + 1} / ${_chapters.length}'),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.chevron_left),
                    label: Text(tr('التالي', 'Next')),
                    onPressed: _cur < _chapters.length - 1 ? () => setState(() => _cur++) : null,
                  ),
                ]),
              ),
            )
          : null,
    );
  }
}

// ───────────────────────── APK Inspector & Installer ─────────────────────────

class ApkViewerScreen extends StatefulWidget {
  final FInfo file;
  const ApkViewerScreen(this.file, {super.key});
  @override
  State<ApkViewerScreen> createState() => _ApkViewerScreenState();
}

class _ApkViewerScreenState extends State<ApkViewerScreen> {
  static const _ch = MethodChannel('com.viewall/apk');
  Map<dynamic, dynamic>? _info;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _inspect();
  }

  Future<void> _inspect() async {
    try {
      final res = await _ch.invokeMethod<Map>('inspect', {'path': widget.file.path});
      if (!mounted) return;
      setState(() {
        _info = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _install() async {
    try {
      await _ch.invokeMethod('install', {'path': widget.file.path});
    } catch (e) {
      if (mounted) {
        notifyCmd(context, tr('تعذّر بدء التثبيت: $e', 'Install failed: $e'), icon: Icons.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = _info;
    final perms = (info?['permissions'] as List?)?.cast<String>() ?? [];
    final iconBytes = info?['iconBytes'] as Uint8List?;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.file.name, overflow: TextOverflow.ellipsis),
        actions: [IconButton(icon: const Icon(Icons.share), onPressed: () => shareFile(widget.file.path))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : ListView(padding: const EdgeInsets.all(16), children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(children: [
                        if (iconBytes != null)
                          Image.memory(iconBytes, width: 64, height: 64)
                        else
                          const Icon(Icons.android, size: 64, color: Colors.lightGreen),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${info?['label'] ?? widget.file.name}', style: const TextStyle(fontSize: 18)),
                            Text('${info?['packageName'] ?? ''}', style: const TextStyle(color: Colors.grey, fontSize: 12.5)),
                            const SizedBox(height: 4),
                            Text('v${info?['versionName'] ?? '?'} (${info?['versionCode'] ?? '?'}) • ${fmtSize(widget.file.size)}'),
                            Text('SDK: ${info?['minSdk'] ?? '?'} → ${info?['targetSdk'] ?? '?'}', style: const TextStyle(fontSize: 12)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.install_mobile),
                    label: Text(tr('تثبيت التطبيق (APK)', 'Install APK')),
                    onPressed: _install,
                  ),
                  const SizedBox(height: 16),
                  Text('${tr('الأذونات المطلوبة', 'Requested permissions')} (${perms.length})',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (perms.isEmpty)
                    Text(tr('لا توجد أذونات', 'No permissions'))
                  else
                    for (final prm in perms)
                      Card(
                        margin: const EdgeInsets.only(bottom: 4),
                        child: ListTile(
                          dense: true,
                          leading: const Icon(Icons.security, size: 18),
                          title: Text(prm.replaceFirst('android.permission.', ''), style: const TextStyle(fontSize: 12.5)),
                        ),
                      ),
                ]),
    );
  }
}
