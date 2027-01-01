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
import 'doc_to_pdf.dart';
import 'excel_suite.dart';
import 'file_manager.dart';
import 'file_thumbs.dart';
import 'office_parsers.dart';
import 'office_studio.dart';
import 'pdf_tools.dart';
import 'safe_save.dart';
import 'stylus_support.dart';
import 'tts_helper.dart';
import 'universal_save.dart';
import 'viewers.dart';

// ───────────────────────── Media Viewer (Video + Audio) ─────────────────────────

class MediaViewerScreen extends StatefulWidget {
  final FInfo file;
  final bool isVideo;
  final List<FInfo>? siblings;
  const MediaViewerScreen(this.file, {required this.isVideo, this.siblings, super.key});
  @override
  State<MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends State<MediaViewerScreen> {
  static const _ch = MethodChannel('com.viewall/media');
  static const _filesCh = MethodChannel('com.viewall/files');
  Timer? _poller;
  Timer? _seekFeedbackTimer;
  late List<FInfo> _playlist;
  late int _curIdx;
  int _textureId = -1;
  int _posMs = 0;
  int _durMs = 0;
  double _aspect = 16 / 9;
  double _speed = 1.0;
  bool _playing = false;
  bool _loop = false;
  bool _muted = false;
  bool _landscape = false;
  BoxFit _fit = BoxFit.contain;
  bool _loading = true;
  bool _showOverlay = true;
  String? _error;
  String _artist = '';
  String _album = '';
  int _bitrate = 0;
  Offset? _lastDoubleTapLocal;
  int _seekFeedbackSec = 0; // >0 forward (right), <0 backward (left)

  static const _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  FInfo get _curFile => _playlist[_curIdx.clamp(0, _playlist.length - 1)];

  @override
  void initState() {
    super.initState();
    final sibs = widget.siblings;
    if (sibs != null && sibs.isNotEmpty) {
      _playlist = List<FInfo>.from(sibs);
      final idx = _playlist.indexWhere((x) => p.equals(x.path, widget.file.path));
      _curIdx = idx >= 0 ? idx : 0;
    } else {
      _playlist = [widget.file];
      _curIdx = 0;
    }
    _ch.setMethodCallHandler(_onNativeCall);
    _open();
  }

  void _triggerQuickSeek(bool forward) {
    final step = AppState.videoSeekSeconds.value;
    final deltaSec = forward ? step : -step;
    _seekTo(_posMs + deltaSec * 1000);
    _seekFeedbackTimer?.cancel();
    setState(() {
      if ((forward && _seekFeedbackSec > 0) || (!forward && _seekFeedbackSec < 0)) {
        _seekFeedbackSec += deltaSec;
      } else {
        _seekFeedbackSec = deltaSec;
      }
    });
    _seekFeedbackTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted) setState(() => _seekFeedbackSec = 0);
    });
  }

  Future<void> _afterCurrentDeleted() async {
    if (!mounted) return;
    if (_playlist.length <= 1 || !AppState.videoNextAfterDelete.value) {
      Navigator.of(context).pop();
      return;
    }
    _playlist.removeAt(_curIdx);
    if (_curIdx >= _playlist.length) {
      _curIdx = _playlist.length - 1;
    }
    setState(() {});
    await _open();
  }

  Future<void> _deleteCurrentMedia() async {
    final f = _curFile;
    if (isExternalTempPath(f.path)) return;
    final wasPlaying = _playing;
    if (wasPlaying) {
      await _ch.invokeMethod('pause').catchError((_) {});
      if (mounted) setState(() => _playing = false);
    }
    if (!mounted) return;
    final ok = await deleteEntities(context, [f.path]);
    if (!mounted) return;
    if (ok) {
      await _afterCurrentDeleted();
    } else if (wasPlaying) {
      await _ch.invokeMethod('play').catchError((_) {});
      if (mounted) setState(() => _playing = true);
    }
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
          if (_curIdx < _playlist.length - 1) {
            _switchTrack(_curIdx + 1);
          } else {
            setState(() {
              _playing = false;
              _posMs = _durMs;
            });
          }
        }
      case 'onError':
        setState(() => _error = '${call.arguments}');
    }
  }

  Future<void> _fetchMediaMeta(String path) async {
    try {
      final m = await _filesCh.invokeMethod<Map>('mediaInfo', {'path': path});
      if (!mounted || m == null) return;
      setState(() {
        _artist = '${m['artist'] ?? ''}'.trim();
        _album = '${m['album'] ?? ''}'.trim();
        _bitrate = (m['bitrate'] as num?)?.toInt() ?? 0;
      });
    } catch (_) {}
  }

  Future<void> _open() async {
    _poller?.cancel();
    setState(() {
      _loading = true;
      _error = null;
      _artist = '';
      _album = '';
      _bitrate = 0;
      _posMs = 0;
    });
    final f = _curFile;
    _fetchMediaMeta(f.path);
    try {
      final res = await _ch.invokeMethod<Map>('open', {
        'path': f.path,
        'isVideo': widget.isVideo,
      });
      if (!mounted) return;
      final tid = (res?['textureId'] as num?)?.toInt() ?? -1;
      final dur = (res?['durationMs'] as num?)?.toInt() ?? 0;
      final w = (res?['width'] as num?)?.toDouble() ?? 0;
      final h = (res?['height'] as num?)?.toDouble() ?? 0;
      if (_muted) {
        await _ch.invokeMethod('volume', {'volume': 0.0}).catchError((_) {});
      }
      if (_loop) {
        await _ch.invokeMethod('loop', {'loop': true}).catchError((_) {});
      }
      if (_speed != 1.0) {
        await _ch.invokeMethod('speed', {'rate': _speed}).catchError((_) {});
      }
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

  Future<void> _switchTrack(int nextIdx) async {
    if (nextIdx < 0 || nextIdx >= _playlist.length) return;
    setState(() => _curIdx = nextIdx);
    await _open();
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

  Future<void> _toggleMute() async {
    final next = !_muted;
    setState(() => _muted = next);
    await _ch.invokeMethod('volume', {'volume': next ? 0.0 : 1.0});
  }

  Future<void> _toggleOrientation() async {
    final next = !_landscape;
    setState(() => _landscape = next);
    await SystemChrome.setPreferredOrientations(
      next
          ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : const [DeviceOrientation.portraitUp],
    );
  }

  void _cycleFit() {
    setState(() {
      _fit = _fit == BoxFit.contain ? BoxFit.cover : BoxFit.contain;
    });
    notifyCmd(
      context,
      _fit == BoxFit.cover ? tr('وضع ملء الشاشة (Crop)', 'Fill screen') : tr('الاحتواء الكامل (Fit)', 'Fit video'),
      icon: Icons.aspect_ratio_rounded,
    );
  }

  Future<void> _captureFrame() async {
    final f = _curFile;
    try {
      final outPath = await _ch.invokeMethod<String>('captureFrame', {'path': f.path, 'ms': _posMs});
      if (outPath == null || !mounted) return;
      await saveFileAnywhereDialog(
        context,
        sourcePath: outPath,
        suggestedName: '${p.basenameWithoutExtension(f.path)}_${_posMs ~/ 1000}s.jpg',
      );
    } catch (e) {
      if (mounted) {
        notifyCmd(context, '${tr('تعذّر التقاط الصورة', 'Frame capture failed')}: $e', icon: Icons.error_outline);
      }
    }
  }

  void _showPlaylistSheet() {
    showModalBottomSheet(
      context: context,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Icon(widget.isVideo ? Icons.video_library_rounded : Icons.queue_music_rounded, color: Colors.blue),
              const SizedBox(width: 8),
              Expanded(child: Text('${tr('قائمة التشغيل', 'Playlist')} (${_playlist.length})', style: const TextStyle(fontSize: 16))),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
            ]),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _playlist.length,
              itemBuilder: (_, i) {
                final it = _playlist[i];
                final cur = i == _curIdx;
                return ListTile(
                  selected: cur,
                  leading: Icon(cur ? Icons.play_arrow_rounded : (widget.isVideo ? Icons.movie : Icons.music_note)),
                  title: Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(fmtSize(it.size), style: const TextStyle(fontSize: 11.5)),
                  onTap: () {
                    Navigator.pop(b);
                    _switchTrack(i);
                  },
                );
              },
            ),
          ),
        ]),
      ),
    );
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
    _seekFeedbackTimer?.cancel();
    _ch.setMethodCallHandler(null);
    _ch.invokeMethod('dispose').catchError((_) {});
    if (_landscape) {
      SystemChrome.setPreferredOrientations(const []);
    }
    super.dispose();
  }

  Widget _seekStepIcon(int sec, {required bool forward}) {
    if (sec == 5) return Icon(forward ? Icons.forward_5 : Icons.replay_5);
    if (sec == 10) return Icon(forward ? Icons.forward_10 : Icons.replay_10);
    if (sec == 30) return Icon(forward ? Icons.forward_30 : Icons.replay_30);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded, size: 20),
        Text('${forward ? '+' : '-'}${sec}s', style: const TextStyle(color: Colors.white, fontSize: 9.5, height: 1.0)),
      ],
    );
  }

  Widget _controls() {
    final maxDur = math.max(1, _durMs).toDouble();
    final hasPrev = _curIdx > 0;
    final hasNext = _curIdx < _playlist.length - 1;
    return ListenableBuilder(
      listenable: Listenable.merge([AppState.videoControlsLtr, AppState.videoSeekSeconds]),
      builder: (_, _) {
        final ltr = AppState.videoControlsLtr.value;
        final seekSec = AppState.videoSeekSeconds.value;
        final controlsDir = ltr ? TextDirection.ltr : Directionality.of(context);
        return Directionality(
          textDirection: controlsDir,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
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
                  if (_playlist.length > 1)
                    IconButton(
                      color: hasPrev ? Colors.white : Colors.white38,
                      tooltip: tr('السابق', 'Previous'),
                      icon: const Icon(Icons.skip_previous_rounded),
                      onPressed: hasPrev ? () => _switchTrack(_curIdx - 1) : null,
                    ),
                  IconButton(
                    color: Colors.white,
                    tooltip: '-${seekSec}s',
                    icon: _seekStepIcon(seekSec, forward: false),
                    onPressed: () => _triggerQuickSeek(false),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(shape: const CircleBorder(), padding: const EdgeInsets.all(12)),
                    onPressed: _togglePlay,
                    child: Icon(_playing ? Icons.pause : Icons.play_arrow, size: 30),
                  ),
                  IconButton(
                    color: Colors.white,
                    tooltip: '+${seekSec}s',
                    icon: _seekStepIcon(seekSec, forward: true),
                    onPressed: () => _triggerQuickSeek(true),
                  ),
                  if (_playlist.length > 1)
                    IconButton(
                      color: hasNext ? Colors.white : Colors.white38,
                      tooltip: tr('التالي', 'Next'),
                      icon: const Icon(Icons.skip_next_rounded),
                      onPressed: hasNext ? () => _switchTrack(_curIdx + 1) : null,
                    ),
                  ActionChip(
                    backgroundColor: Colors.white24,
                    side: BorderSide.none,
                    label: Text('${_speed}x', style: const TextStyle(color: Colors.white, fontSize: 11.5)),
                    onPressed: _cycleSpeed,
                  ),
                ]),
          Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            IconButton(
              tooltip: _muted ? tr('تشغيل الصوت', 'Unmute') : tr('كتم الصوت', 'Mute'),
              color: _muted ? Colors.redAccent : Colors.white70,
              icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
              onPressed: _toggleMute,
            ),
            if (widget.isVideo) ...[
              IconButton(
                tooltip: tr('التقاط صورة من الفيديو', 'Capture frame'),
                color: Colors.white70,
                icon: const Icon(Icons.camera_alt_outlined),
                onPressed: _captureFrame,
              ),
              IconButton(
                tooltip: tr('وضع الأبعاد', 'Fit / Cover'),
                color: Colors.white70,
                icon: Icon(_fit == BoxFit.cover ? Icons.crop_free_rounded : Icons.fit_screen_rounded),
                onPressed: _cycleFit,
              ),
              IconButton(
                tooltip: tr('تدوير الشاشة', 'Rotate screen'),
                color: _landscape ? Colors.lightBlueAccent : Colors.white70,
                icon: const Icon(Icons.screen_rotation_rounded),
                onPressed: _toggleOrientation,
              ),
            ],
            if (_playlist.length > 1)
              IconButton(
                tooltip: tr('قائمة التشغيل', 'Playlist'),
                color: Colors.white70,
                icon: const Icon(Icons.queue_music_rounded),
                onPressed: _showPlaylistSheet,
              ),
                ]),
              ]),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final f = _curFile;
    return Scaffold(
      backgroundColor: widget.isVideo ? Colors.black : Colors.blueGrey.shade900,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Text(f.name, overflow: TextOverflow.ellipsis),
        actions: [
          if (!isExternalTempPath(f.path))
            IconButton(
              tooltip: tr('حذف الملف', 'Delete'),
              icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
              onPressed: _deleteCurrentMedia,
            ),
          ViewerQuickSaveButton(
            filePath: f.path,
            color: Colors.white,
            onSaved: (newPath) => setState(() => _playlist[_curIdx] = infoOf(newPath)),
          ),
          ViewerEssentialsPopupMenu(
            filePath: f.path,
            onSavedCopy: (newPath) => setState(() => _playlist[_curIdx] = infoOf(newPath)),
            onRenamed: (newPath) => setState(() => _playlist[_curIdx] = infoOf(newPath)),
            onDeleted: _afterCurrentDeleted,
          ),
        ],
      ),
      body: Column(children: [
        IncomingExternalFileBanner(
          filePath: f.path,
          onSaved: (newPath) => setState(() => _playlist[_curIdx] = infoOf(newPath)),
        ),
        Expanded(
          child: _loading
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
                          Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                            FilledButton.icon(
                              icon: const Icon(Icons.apps_rounded),
                              label: Text(tr('فتح بتطبيق آخر', 'Open with...')),
                              onPressed: () => openWithExternal(context, f.path),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.share),
                              label: Text(t('share')),
                              onPressed: () => shareFile(f.path),
                            ),
                          ]),
                        ]),
                      ),
                    )
                  : widget.isVideo
                      ? LayoutBuilder(
                          builder: (_, bc) => GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() => _showOverlay = !_showOverlay),
                            onDoubleTapDown: (d) => _lastDoubleTapLocal = d.localPosition,
                            onDoubleTap: () {
                              final pos = _lastDoubleTapLocal;
                              if (pos == null || bc.maxWidth <= 0) return;
                              final isRightHalf = pos.dx >= bc.maxWidth * 0.5;
                              _triggerQuickSeek(isRightHalf);
                            },
                            child: Stack(fit: StackFit.expand, children: [
                              Center(
                                child: _textureId >= 0
                                    ? (_fit == BoxFit.cover
                                        ? FittedBox(
                                            fit: BoxFit.cover,
                                            clipBehavior: Clip.hardEdge,
                                            child: SizedBox(
                                              width: 1000,
                                              height: 1000 / (_aspect.isFinite && _aspect > 0 ? _aspect : 16 / 9),
                                              child: Texture(textureId: _textureId),
                                            ),
                                          )
                                        : AspectRatio(
                                            aspectRatio: _aspect.isFinite && _aspect > 0 ? _aspect : 16 / 9,
                                            child: Texture(textureId: _textureId),
                                          ))
                                    : const Icon(Icons.movie, color: Colors.white54, size: 64),
                              ),
                              if (_seekFeedbackSec != 0)
                                Positioned(
                                  left: _seekFeedbackSec < 0 ? 28 : null,
                                  right: _seekFeedbackSec > 0 ? 28 : null,
                                  top: 0,
                                  bottom: 0,
                                  child: IgnorePointer(
                                    child: Center(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withValues(alpha: 0.72),
                                          borderRadius: BorderRadius.circular(28),
                                          border: Border.all(color: Colors.white38, width: 1.2),
                                        ),
                                        child: Directionality(
                                          textDirection: TextDirection.ltr,
                                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                                            Icon(
                                              _seekFeedbackSec > 0
                                                  ? Icons.fast_forward_rounded
                                                  : Icons.fast_rewind_rounded,
                                              color: Colors.white,
                                              size: 24,
                                            ),
                                            const SizedBox(width: 6),
                                            Text(
                                              '${_seekFeedbackSec > 0 ? '+' : ''}${_seekFeedbackSec}s',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w900,
                                              ),
                                            ),
                                          ]),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (_showOverlay) Positioned(left: 0, right: 0, bottom: 0, child: _controls()),
                            ]),
                          ),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.all(20),
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            const SizedBox(height: 16),
                            Container(
                              width: 164,
                              height: 164,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: RadialGradient(
                                  colors: [Colors.blue.shade400, Colors.indigo.shade900],
                                ),
                                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 20)],
                              ),
                              child: Icon(_playing ? Icons.graphic_eq : Icons.music_note, color: Colors.white, size: 74),
                            ),
                            const SizedBox(height: 20),
                            Text(
                              f.name,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontSize: 18),
                            ),
                            if (_artist.isNotEmpty || _album.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                [_artist, _album].where((x) => x.isNotEmpty).join(' • '),
                                style: const TextStyle(color: Colors.lightBlueAccent, fontSize: 13),
                                textAlign: TextAlign.center,
                              ),
                            ],
                            const SizedBox(height: 6),
                            Text(
                              '${fmtSize(f.size)}${_bitrate > 0 ? ' • ${_bitrate ~/ 1000} kbps' : ''}',
                              style: const TextStyle(color: Colors.white70, fontSize: 12),
                            ),
                            const SizedBox(height: 22),
                            _controls(),
                          ]),
                        ),
        ),
      ]),
    );
  }
}

// ───────────────────────── Code / Text / CSV / JSON / MD / HTML Viewer ─────────────────────────

class CodeViewerScreen extends StatefulWidget {
  final FInfo file;
  final bool forceViewOnly;
  const CodeViewerScreen(this.file, {this.forceViewOnly = false, super.key});
  @override
  State<CodeViewerScreen> createState() => _CodeViewerScreenState();
}

class _CodeViewerScreenState extends State<CodeViewerScreen> {
  static const _kWindowBytes = 1536 * 1024;
  late FInfo _curFile = widget.file;
  String _raw = '';
  int _totalBytes = 0;
  int _windowOffset = 0;
  bool _loading = true;
  bool _editing = false;
  bool _lineNumbers = true;
  bool _wordWrap = true;
  bool _prettyJson = false;
  bool _csvTable = false;
  bool _formattedPreview = false;
  bool _searching = false;
  bool _sPenActive = false;
  StylusMode _sPenMode = StylusMode.navigate;
  double _fontSize = 14;
  String _query = '';
  String? _error;
  String? _cachedDisplayText;
  List<String>? _cachedLines;
  int _cachedWords = 0;
  RichSheetData? _cachedCsvSheet;
  late TextEditingController _editCtrl;
  final _searchCtrl = TextEditingController();

  void _invalidateCaches() {
    _cachedDisplayText = null;
    _cachedLines = null;
    _cachedWords = 0;
    _cachedCsvSheet = null;
  }

  String get _ext => p.extension(_curFile.path).replaceFirst('.', '').toLowerCase();
  bool get _isJson => _ext == 'json';
  bool get _isCsv => _ext == 'csv';
  bool get _isMd => _ext == 'md';
  bool get _isHtml => _ext == 'html' || _ext == 'htm';
  bool get _isWindowed => _totalBytes > _kWindowBytes;
  bool get _isReadOnly => widget.forceViewOnly || isExternalTempPath(_curFile.path);

  @override
  void initState() {
    super.initState();
    _editCtrl = TextEditingController();
    _load();
  }

  Future<void> _load({int offset = 0}) async {
    try {
      final f = File(_curFile.path);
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
        _invalidateCaches();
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
    if (_cachedDisplayText != null) return _cachedDisplayText!;
    String result = _raw;
    if (_isJson && _prettyJson && !_isWindowed) {
      try {
        result = const JsonEncoder.withIndent('  ').convert(jsonDecode(_raw));
      } catch (_) {}
    }
    _cachedDisplayText = result;
    _cachedLines = const LineSplitter().convert(result);
    final trimmed = result.trim();
    _cachedWords = trimmed.isEmpty ? 0 : trimmed.split(RegExp(r'\s+')).length;
    return result;
  }

  List<String> _displayLines() {
    _displayText();
    return _cachedLines ?? const [];
  }

  Future<void> _save({bool saveAs = false}) async {
    final text = _editing ? _editCtrl.text : _raw;
    if (saveAs || _isReadOnly || _isWindowed) {
      final saved = await saveStringAnywhereDialog(
        context,
        content: text,
        suggestedName: _isWindowed
            ? '${p.basenameWithoutExtension(_curFile.path)}_part.${_ext.isEmpty ? 'txt' : _ext}'
            : _curFile.name,
        initialDir: isExternalTempPath(_curFile.path) ? null : p.dirname(_curFile.path),
        title: tr('حفظ النص واختيار المكان', 'Save text & choose location'),
      );
      if (saved != null && mounted) {
        setState(() {
          if (!_isWindowed) _curFile = infoOf(saved);
          _raw = text;
          _invalidateCaches();
          _editing = false;
        });
      }
      return;
    }
    try {
      final res = await atomicWriteString(
        targetPath: _curFile.path,
        content: text,
        isReadOnly: false,
        fallbackName: _curFile.name,
      );
      if (!mounted) return;
      setState(() {
        _raw = text;
        _invalidateCaches();
        _editing = false;
        if (res.usedFallback) _curFile = infoOf(res.path);
      });
      loadIndex(silent: true);
      notifyCmd(context, tr('تم حفظ التعديلات بأمان', 'Saved changes safely'), icon: Icons.check_circle);
    } catch (e) {
      if (mounted) {
        notifyCmd(context, '${tr('خطأ في الحفظ', 'Save error')}: $e', icon: Icons.error_outline);
      }
    }
  }

  Future<void> _findAndReplaceDialog() async {
    final findC = TextEditingController(text: _query);
    final repC = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(tr('بحث واستبدال الكل', 'Find & replace all')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: findC, autofocus: true, decoration: InputDecoration(labelText: tr('البحث عن', 'Find'), border: const OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: repC, decoration: InputDecoration(labelText: tr('استبدال بـ', 'Replace with'), border: const OutlineInputBorder())),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc, false), child: Text(t('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dc, true), child: Text(tr('استبدال', 'Replace'))),
        ],
      ),
    );
    final fStr = findC.text;
    final rStr = repC.text;
    findC.dispose();
    repC.dispose();
    if (ok == true && fStr.isNotEmpty && mounted) {
      final before = _editCtrl.text;
      final count = fStr.allMatches(before).length;
      if (count == 0) {
        notifyCmd(context, tr('لا توجد مطابقات', 'No matches found'), icon: Icons.info_outline);
        return;
      }
      setState(() => _editCtrl.text = before.replaceAll(fStr, rStr));
      notifyCmd(context, tr('تم استبدال $count موضع', 'Replaced $count occurrence(s)'), icon: Icons.find_replace);
    }
  }

  Widget _buildCsvView() {
    _cachedCsvSheet ??= () {
      final rows = parseCsvString(_raw);
      return RichSheetData(
        name: p.basenameWithoutExtension(_curFile.path),
        rows: rows,
        freezeTopRow: true,
        rtl: RegExp(r'[\u0600-\u06FF]').hasMatch(_raw.length > 500 ? _raw.substring(0, 500) : _raw),
      );
    }();
    final sheet = _cachedCsvSheet!;
    if (sheet.rows.isEmpty) return Center(child: Text(t('empty')));
    return VirtualSpreadsheetViewport(
      sheet: sheet,
      rtl: sheet.rtl ?? false,
      searchQuery: _query,
      zoom: (_fontSize / 14.0).clamp(0.75, 1.8),
    );
  }

  Widget _buildFormattedPreview() {
    if (_isHtml) {
      final doc = html_parser.parse(_raw);
      doc.querySelectorAll('script,style').forEach((e) => e.remove());
      final txt = doc.body?.text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim() ?? _raw;
      final paras = const LineSplitter().convert(txt);
      final rtl = RegExp(r'[\u0600-\u06FF]').hasMatch(txt.length > 400 ? txt.substring(0, 400) : txt);
      return Directionality(
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: paras.length,
          itemBuilder: (_, i) {
            final line = paras[i];
            if (line.trim().isEmpty) return const SizedBox(height: 8);
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: SelectableText(line, style: TextStyle(fontSize: _fontSize + 1, height: 1.65)),
            );
          },
        ),
      );
    }
    final lines = _displayLines();
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: lines.length,
      itemBuilder: (_, i) {
        final l = lines[i].trimRight();
        if (l.startsWith('# ')) {
          return Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: Text(l.substring(2), style: TextStyle(fontSize: _fontSize + 7, fontWeight: FontWeight.w900)),
          );
        }
        if (l.startsWith('## ')) {
          return Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(l.substring(3), style: TextStyle(fontSize: _fontSize + 4, fontWeight: FontWeight.w800)),
          );
        }
        if (l.startsWith('- ') || l.startsWith('* ')) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text('• ${l.substring(2)}', style: TextStyle(fontSize: _fontSize, height: 1.5)),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text(l, style: TextStyle(fontSize: _fontSize, height: 1.5)),
        );
      },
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
    final lines = _displayLines();
    final words = _cachedWords;
    final matchCount = _query.isEmpty ? 0 : lines.where((l) => l.toLowerCase().contains(_query)).length;
    final selectTextMode = _sPenActive && _sPenMode == StylusMode.selectText;
    final endByte = math.min(_totalBytes, _windowOffset + _kWindowBytes);

    Widget buildLinesList() => ListView.builder(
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
                      style: TextStyle(fontFamily: 'monospace', fontSize: _fontSize - 2, color: Colors.grey),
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
        );

    final readerContent = (_isCsv && _csvTable)
        ? _buildCsvView()
        : ((_isMd || _isHtml) && _formattedPreview)
            ? _buildFormattedPreview()
            : Directionality(
                textDirection: RegExp(r'[\u0600-\u06FF]').hasMatch(text.length > 200 ? text.substring(0, 200) : text)
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: _wordWrap
                    ? buildLinesList()
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(width: 1400, child: buildLinesList()),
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
            : Text(_curFile.name, overflow: TextOverflow.ellipsis),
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
          if (_editing) ...[
            IconButton(
              tooltip: tr('بحث واستبدال', 'Find & replace'),
              icon: const Icon(Icons.find_replace_rounded),
              onPressed: _findAndReplaceDialog,
            ),
            IconButton(
              tooltip: tr('حفظ باسم في...', 'Save as...'),
              icon: const Icon(Icons.save_as_rounded),
              onPressed: () => _save(saveAs: true),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.save, size: 17),
              label: Text(_isWindowed ? tr('حفظ جزء', 'Chunk') : tr('حفظ', 'Save')),
              onPressed: () => _save(saveAs: false),
            ),
            const SizedBox(width: 4),
          ] else ...[
            if (_isCsv)
              IconButton(
                tooltip: tr('تعديل كجدول', 'Edit as table'),
                icon: const Icon(Icons.table_chart_rounded),
                onPressed: () async {
                  await openTableEditorFromFile(context, _curFile.path);
                  if (mounted) _load();
                },
              ),
            IconButton(
              tooltip: tr('تحويل إلى PDF', 'Export to PDF'),
              icon: const Icon(Icons.picture_as_pdf_rounded),
              onPressed: () => convertAnyFileToPdfDialog(context, initialPath: _curFile.path),
            ),
            IconButton(
              tooltip: tr('أداة القلم S Pen', 'S Pen tool'),
              icon: Icon(Icons.draw_rounded, color: _sPenActive ? const Color(0xFF0288D1) : null),
              onPressed: () {
                setState(() {
                  _sPenActive = !_sPenActive;
                  if (_sPenActive) _sPenMode = AppState.defaultStylusMode.value;
                });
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
            ViewerEssentialsPopupMenu(
              filePath: _curFile.path,
              readOnly: widget.forceViewOnly,
              onSavedCopy: (newPath) => setState(() => _curFile = infoOf(newPath)),
              onRenamed: (newPath) => setState(() => _curFile = infoOf(newPath)),
              onExtraSelected: (v) {
                switch (v) {
                  case 'inc':
                    setState(() => _fontSize = (_fontSize + 2).clamp(10, 28));
                  case 'dec':
                    setState(() => _fontSize = (_fontSize - 2).clamp(10, 28));
                  case 'lines':
                    setState(() => _lineNumbers = !_lineNumbers);
                  case 'wrap':
                    setState(() => _wordWrap = !_wordWrap);
                  case 'json':
                    setState(() {
                      _prettyJson = !_prettyJson;
                      _invalidateCaches();
                    });
                  case 'csv':
                    setState(() => _csvTable = !_csvTable);
                  case 'preview':
                    setState(() => _formattedPreview = !_formattedPreview);
                  case 'tts':
                    TtsController.instance.speak(text);
                  case 'copy':
                    Clipboard.setData(ClipboardData(text: text));
                    notifyCmd(context, tr('تم نسخ النص', 'Copied text'), icon: Icons.copy);
                }
              },
              extraItems: [
                PopupMenuItem(value: 'inc', child: Text(tr('تكبير الخط +', 'Font +'))),
                PopupMenuItem(value: 'dec', child: Text(tr('تصغير الخط -', 'Font -'))),
                CheckedPopupMenuItem(value: 'lines', checked: _lineNumbers, child: Text(tr('أرقام الأسطر', 'Line numbers'))),
                CheckedPopupMenuItem(value: 'wrap', checked: _wordWrap, child: Text(tr('التفاف الأسطر', 'Word wrap'))),
                if (_isJson && !_isWindowed) CheckedPopupMenuItem(value: 'json', checked: _prettyJson, child: Text(tr('تنسيق JSON', 'Pretty JSON'))),
                if (_isCsv) CheckedPopupMenuItem(value: 'csv', checked: _csvTable, child: Text(tr('عرض جدول CSV', 'CSV Table'))),
                if (_isMd || _isHtml) CheckedPopupMenuItem(value: 'preview', checked: _formattedPreview, child: Text(tr('معاينة منسّقة', 'Formatted preview'))),
                PopupMenuItem(value: 'tts', child: Text(tr('قراءة صوتية', 'Read aloud (TTS)'))),
                PopupMenuItem(value: 'copy', child: Text(tr('نسخ الكل', 'Copy all'))),
              ],
            ),
          ],
        ],
      ),
      body: Column(children: [
        IncomingExternalFileBanner(
          filePath: _curFile.path,
          onSaved: (newPath) => setState(() => _curFile = infoOf(newPath)),
        ),
        Expanded(
          child: _loading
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
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                Row(children: [
                                  Expanded(
                                    child: Text(
                                      '${tr('ملف كبير', 'Large file')} (${fmtSize(_totalBytes)}) • ${fmtSize(_windowOffset)}–${fmtSize(endByte)}',
                                      style: const TextStyle(fontSize: 11.5),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Text(
                                    '${((_windowOffset / math.max(1, _totalBytes)) * 100).round()}%',
                                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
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
                                SizedBox(
                                  height: 22,
                                  child: Slider(
                                    min: 0,
                                    max: math.max(1, _totalBytes - _kWindowBytes).toDouble(),
                                    value: _windowOffset.clamp(0, math.max(1, _totalBytes - _kWindowBytes)).toDouble(),
                                    onChanged: (_) {},
                                    onChangeEnd: (v) => _load(offset: v.round()),
                                  ),
                                ),
                              ]),
                            ),
                          Expanded(
                            child: StylusSmartWorkspace(
                              filePath: _curFile.path,
                              sectionKey: 'code_$_windowOffset',
                              barVisible: _sPenActive,
                              mode: _sPenMode,
                              onModeChanged: (m) => setState(() => _sPenMode = m),
                              onCloseBar: () => setState(() => _sPenActive = false),
                              child: readerContent,
                            ),
                          ),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                            color: Theme.of(context).colorScheme.surfaceContainerLow,
                            child: Text(
                              '${lines.length} ${tr('سطر', 'lines')} • $words ${tr('كلمة', 'words')} • ${text.length} ${tr('حرف', 'chars')}',
                              style: const TextStyle(fontSize: 11, color: Colors.grey),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ]),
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
  if (ext == '.zip' || ext == '.epub' || ext == '.apk' || ext == '.docx' || ext == '.xlsx' || ext == '.pptx') {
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

  if (ext == '.zip' || ext == '.apk' || ext == '.epub' || ext == '.docx' || ext == '.xlsx' || ext == '.pptx') {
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

  if (ext == '.zip' || ext == '.apk' || ext == '.epub' || ext == '.docx' || ext == '.xlsx' || ext == '.pptx') {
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
  late FInfo _curFile = widget.file;
  List<_ArcEntry> _entries = [];
  bool _loading = true;
  bool _unsupported = false;
  bool _searching = false;
  String _query = '';
  final _searchCtrl = TextEditingController();
  String? _error;

  String get _ext => p.extension(_curFile.path).toLowerCase();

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

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final list = await compute(_readArchiveEntries, _curFile.path);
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
    final mode = await showDialog<String>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(tr('فك ضغط الأرشيف', 'Extract archive')),
        content: Text(tr('هل تريد اختيار مجلد معين للاستخراج أم الاستخراج السريع داخل View All/Extracted؟',
            'Choose a destination folder or extract quickly to View All/Extracted?')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dc), child: Text(t('cancel'))),
          OutlinedButton(onPressed: () => Navigator.pop(dc, 'quick'), child: Text(tr('سريع', 'Quick'))),
          FilledButton(onPressed: () => Navigator.pop(dc, 'pick'), child: Text(tr('اختيار مجلد...', 'Choose folder...'))),
        ],
      ),
    );
    if (mode == null || !mounted) return;
    String outRoot;
    if (mode == 'pick') {
      final picked = await pickDestinationFolderDialog(context);
      if (picked == null || !mounted) return;
      outRoot = p.join(picked, p.basenameWithoutExtension(_curFile.path));
    } else {
      outRoot = p.join(await outDirPath(), 'Extracted', p.basenameWithoutExtension(_curFile.path));
    }
    await Directory(outRoot).create(recursive: true);
    if (!mounted) return;
    final count = await busy<int>(context, (st) async {
      st(tr('جاري فك الضغط...', 'Extracting...'));
      return compute(_extractAllArchive, {'path': _curFile.path, 'outDir': outRoot});
    });
    if (count != null && mounted) {
      loadIndex();
      notifyCmd(context, tr('تم استخراج $count ملف في ${p.basename(outRoot)}', 'Extracted $count files'), icon: Icons.folder_open);
    }
  }

  Future<void> _openEntry(_ArcEntry e) async {
    if (!e.isFile) return;
    final tmpDir = p.join(Directory.systemTemp.path, 'va_arc_${DateTime.now().microsecondsSinceEpoch}');
    final extracted = await busy<String?>(context, (st) async {
      st(e.name);
      return compute(_extractSingleEntry, {'path': _curFile.path, 'entry': e.name, 'outDir': tmpDir});
    });
    if (extracted != null && mounted) {
      openFile(context, infoOf(extracted), forceViewOnly: true);
    }
  }

  Future<void> _extractSingleTo(_ArcEntry e) async {
    if (!e.isFile) return;
    final tmpDir = p.join(Directory.systemTemp.path, 'va_arc_${DateTime.now().microsecondsSinceEpoch}');
    final extracted = await busy<String?>(context, (st) async {
      st(e.name);
      return compute(_extractSingleEntry, {'path': _curFile.path, 'entry': e.name, 'outDir': tmpDir});
    });
    if (extracted != null && mounted) {
      await saveFileAnywhereDialog(context, sourcePath: extracted, suggestedName: p.basename(e.name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty ? _entries : _entries.where((e) => e.name.toLowerCase().contains(q)).toList();
    final totalUnpacked = _entries.where((e) => e.isFile).fold<int>(0, (a, e) => a + e.size);

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(hintText: t('search'), border: InputBorder.none),
                onChanged: (v) => setState(() => _query = v),
              )
            : Text(_curFile.name, overflow: TextOverflow.ellipsis),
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
          if (!_unsupported && _entries.isNotEmpty) ...[
            IconButton(tooltip: t('search'), icon: const Icon(Icons.search), onPressed: () => setState(() => _searching = !_searching)),
            FilledButton.tonalIcon(
              icon: const Icon(Icons.unarchive, size: 17),
              label: Text(tr('فك الكل', 'Extract')),
              onPressed: _extractAll,
            ),
          ],
          ViewerQuickSaveButton(
            filePath: _curFile.path,
            onSaved: (newPath) => setState(() => _curFile = infoOf(newPath)),
          ),
          ViewerEssentialsPopupMenu(
            filePath: _curFile.path,
            onSavedCopy: (newPath) => setState(() => _curFile = infoOf(newPath)),
            onRenamed: (newPath) => setState(() => _curFile = infoOf(newPath)),
          ),
        ],
      ),
      body: Column(children: [
        IncomingExternalFileBanner(
          filePath: _curFile.path,
          onSaved: (newPath) => setState(() => _curFile = infoOf(newPath)),
        ),
        if (!_loading && !_unsupported && _entries.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: Text(
              '${_entries.where((e) => e.isFile).length} ${tr('ملف', 'files')} • ${tr('الحجم المفكوك', 'Unpacked')}: ${fmtSize(totalUnpacked)}',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _unsupported
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.folder_zip, size: 64, color: Colors.brown),
                          const SizedBox(height: 12),
                          Text(
                            tr('ملفات $_ext غير مدعومة للفك الداخلي المباشر بعد.\nيمكنك حفظها في أي مكان أو فتحها ببرنامج خارجي.',
                                '$_ext archives are not extracted natively yet.\nSave anywhere or open with an external app.'),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 14),
                          Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
                            FilledButton.icon(
                              icon: const Icon(Icons.save_alt_rounded),
                              label: Text(tr('حفظ في...', 'Save to...')),
                              onPressed: () => saveFileAnywhereDialog(context, sourcePath: _curFile.path),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.apps_rounded),
                              label: Text(tr('فتح بتطبيق آخر', 'Open with...')),
                              onPressed: () => openWithExternal(context, _curFile.path),
                            ),
                          ]),
                        ]),
                      ),
                    )
                  : _error != null
                      ? Center(child: Text(_error!))
                      : filtered.isEmpty
                          ? Center(child: Text(t('empty')))
                          : AppScrollbar(
                              builder: (_, sc) => ListView.builder(
                                controller: sc,
                                itemCount: filtered.length,
                                itemBuilder: (_, i) {
                                  final e = filtered[i];
                                  final ft = e.isFile ? typeOf(e.name) : FType.other;
                                  return ListTile(
                                    leading: e.isFile
                                        ? Icon(iconOf(ft), color: colorOf(ft))
                                        : const FolderThumbnail(size: 36, radius: 8),
                                    title: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                    subtitle: e.isFile ? Text(fmtSize(e.size)) : null,
                                    trailing: e.isFile
                                        ? IconButton(
                                            tooltip: tr('استخراج إلى...', 'Extract to...'),
                                            icon: const Icon(Icons.save_alt_rounded, size: 20),
                                            onPressed: () => _extractSingleTo(e),
                                          )
                                        : null,
                                    onTap: e.isFile ? () => _openEntry(e) : null,
                                  );
                                },
                              ),
                            ),
        ),
      ]),
    );
  }
}

// ───────────────────────── Office Viewer (DOCX / XLSX / PPTX + Legacy) ─────────────────────────

class OfficeSheetPublic {
  final String name;
  final List<List<String>> rows;
  OfficeSheetPublic(this.name, this.rows);
}

class OfficeBlockPublic {
  final bool isTable;
  final bool isHeading;
  final String text;
  final List<List<String>> rows;
  OfficeBlockPublic({this.isTable = false, this.isHeading = false, this.text = '', this.rows = const []});
}

class OfficeDataPublic {
  final String kind;
  final List<OfficeBlockPublic> docBlocks;
  final List<OfficeSheetPublic> sheets;
  final List<List<String>> slides;
  final String legacyText;
  OfficeDataPublic({
    required this.kind,
    this.docBlocks = const [],
    this.sheets = const [],
    this.slides = const [],
    this.legacyText = '',
  });
}

Future<OfficeDataPublic> parseOfficeFilePublic(String path) async {
  final bundle = await parseRichOfficeFile({'path': path});
  final kind = switch (bundle.kind) {
    'word' => 'docx',
    'excel' => 'xlsx',
    'ppt' => 'pptx',
    _ => 'legacy',
  };
  if (kind == 'docx') {
    final blocks = <OfficeBlockPublic>[];
    for (final b in bundle.docBlocks) {
      if (b.kind == 'table' && b.tableRows.isNotEmpty) {
        blocks.add(OfficeBlockPublic(isTable: true, rows: b.tableRows));
      } else if (b.text.trim().isNotEmpty) {
        blocks.add(OfficeBlockPublic(
          isHeading: b.kind == 'heading1' || b.kind == 'heading2' || b.kind == 'heading3',
          text: b.text,
        ));
      }
    }
    return OfficeDataPublic(kind: 'docx', docBlocks: blocks);
  }
  if (kind == 'xlsx') {
    final sheets = bundle.sheets
        .map((s) => OfficeSheetPublic(s.name, s.rows.take(500).toList()))
        .toList();
    return OfficeDataPublic(kind: 'xlsx', sheets: sheets);
  }
  if (kind == 'pptx') {
    final slides = bundle.slides.map((sl) {
      final paras = <String>[
        if (sl.title.trim().isNotEmpty) sl.title.trim(),
        for (final el in sl.elements)
          if (el.text.trim().isNotEmpty) el.text.trim(),
      ];
      return paras;
    }).toList();
    return OfficeDataPublic(kind: 'pptx', slides: slides);
  }
  final legacy = bundle.docBlocks
      .map((b) => b.text)
      .where((t) => t.trim().isNotEmpty)
      .join('\n')
      .trim();
  return OfficeDataPublic(kind: 'legacy', legacyText: legacy);
}

class OfficeViewerScreen extends StatefulWidget {
  final FInfo file;
  const OfficeViewerScreen(this.file, {super.key});
  @override
  State<OfficeViewerScreen> createState() => _OfficeViewerScreenState();
}

class _OfficeViewerScreenState extends State<OfficeViewerScreen> {
  late FInfo _curFile = widget.file;
  OfficeDataPublic? _data;
  bool _loading = true;
  bool _pcLayout = false;
  bool _sPenActive = false;
  bool _searching = false;
  String _query = '';
  final _searchCtrl = TextEditingController();
  StylusMode _sPenMode = StylusMode.navigate;
  int _sheetIdx = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final d = await compute(parseOfficeFilePublic, _curFile.path);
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

  String _plainText(OfficeDataPublic d) {
    switch (d.kind) {
      case 'docx':
        return d.docBlocks.map((b) => b.isTable ? b.rows.map((r) => r.join('\t')).join('\n') : b.text).join('\n\n');
      case 'pptx':
        return d.slides.map((s) => s.join('\n')).join('\n\n---\n\n');
      case 'xlsx':
        return d.sheets.map((s) => '${s.name}\n${s.rows.map((r) => r.join(', ')).join('\n')}').join('\n\n');
      default:
        return d.legacyText;
    }
  }

  Future<void> _openEditor(OfficeDataPublic d) async {
    if (d.kind == 'xlsx') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => TableEditorScreen(
            initialPath: _curFile.path,
            initialSheets: d.sheets
                .map((s) => EditableSheet(name: s.name, rows: [for (final r in s.rows) [...r]]).normalize())
                .toList(),
          ),
        ),
      );
      if (mounted) _load();
    } else if (d.kind == 'docx') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DocxEditorScreen(
            initialPath: _curFile.path,
            initialBlocks: d.docBlocks
                .map((b) => EditableDocBlock(isHeading: b.isHeading, isTable: b.isTable, text: b.text, rows: b.rows))
                .toList(),
          ),
        ),
      );
      if (mounted) _load();
    } else if (d.kind == 'pptx') {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PptxEditorScreen(
            initialPath: _curFile.path,
            initialSlides: d.slides
                .map((s) => EditableSlide(
                      title: s.isNotEmpty ? s.first : '',
                      bullets: s.length > 1 ? s.sublist(1) : [''],
                    ))
                .toList(),
          ),
        ),
      );
      if (mounted) _load();
    }
  }

  Widget _renderDocx(OfficeDataPublic d, bool selectTextMode) {
    if (d.docBlocks.isEmpty) return Center(child: Text(t('empty')));
    final q = _query.trim().toLowerCase();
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
                          Container(
                            color: q.isNotEmpty && c.toLowerCase().contains(q) ? Colors.amber.withValues(alpha: 0.35) : null,
                            padding: const EdgeInsets.all(6),
                            child: Text(c, style: const TextStyle(fontSize: 13)),
                          ),
                      ]),
                  ],
                ),
              ),
            )
          else
            Container(
              color: q.isNotEmpty && b.text.toLowerCase().contains(q) ? Colors.amber.withValues(alpha: 0.35) : null,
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

  Widget _renderXlsx(OfficeDataPublic d) {
    if (d.sheets.isEmpty) return Center(child: Text(t('empty')));
    final q = _query.trim().toLowerCase();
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
                                  decoration: rIdx == 0 ? BoxDecoration(color: Colors.blue.withValues(alpha: 0.16)) : null,
                                  children: [
                                    for (var cIdx = 0; cIdx < s.rows[rIdx].length; cIdx++)
                                      InkWell(
                                        onTap: () {
                                          final val = s.rows[rIdx][cIdx];
                                          final nums = [
                                            for (var k = 1; k < s.rows.length; k++)
                                              if (cIdx < s.rows[k].length) double.tryParse(s.rows[k][cIdx].trim()),
                                          ].whereType<double>().toList();
                                          final sum = nums.fold<double>(0, (a, b) => a + b);
                                          showDialog(
                                            context: context,
                                            builder: (dc) => AlertDialog(
                                              title: Text('${tr('صف', 'Row')} ${rIdx + 1}, ${tr('عمود', 'Col')} ${cIdx + 1}'),
                                              content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                                SelectableText(val.isEmpty ? tr('(فارغ)', '(empty)') : val),
                                                if (nums.isNotEmpty) ...[
                                                  const Divider(),
                                                  Text('${tr('مجموع العمود', 'Column sum')}: ${sum.toStringAsFixed(2)} (${nums.length})'),
                                                ],
                                              ]),
                                              actions: [
                                                TextButton.icon(
                                                  icon: const Icon(Icons.copy, size: 17),
                                                  label: Text(tr('نسخ الخلية', 'Copy')),
                                                  onPressed: () {
                                                    Clipboard.setData(ClipboardData(text: val));
                                                    Navigator.pop(dc);
                                                  },
                                                ),
                                                FilledButton(onPressed: () => Navigator.pop(dc), child: Text(t('ok'))),
                                              ],
                                            ),
                                          );
                                        },
                                        child: Container(
                                          color: q.isNotEmpty && s.rows[rIdx][cIdx].toLowerCase().contains(q)
                                              ? Colors.amber.withValues(alpha: 0.35)
                                              : null,
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                          child: Text(s.rows[rIdx][cIdx], style: const TextStyle(fontSize: 13)),
                                        ),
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

  Widget _renderPptx(OfficeDataPublic d, bool selectTextMode) {
    if (d.slides.isEmpty) return Center(child: Text(t('empty')));
    final q = _query.trim().toLowerCase();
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
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${tr('شريحة', 'Slide')} ${i + 1}', style: const TextStyle(color: Colors.blue, fontSize: 12)),
                const Divider(),
                if (paras.isEmpty)
                  Text(tr('(شريحة صور أو فارغة)', '(Image/empty slide)'), style: const TextStyle(color: Colors.grey))
                else
                  for (final txt in paras)
                    Container(
                      color: q.isNotEmpty && txt.toLowerCase().contains(q) ? Colors.amber.withValues(alpha: 0.35) : null,
                      padding: const EdgeInsets.only(bottom: 6),
                      child: AdaptiveStylusText(
                        txt,
                        selectTextMode: selectTextMode,
                        style: TextStyle(fontSize: 14.5, height: 1.45, color: _pcLayout ? Colors.black87 : null),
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
        title: _searching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(hintText: t('search'), border: InputBorder.none),
                onChanged: (v) => setState(() => _query = v),
              )
            : Text(_curFile.name, overflow: TextOverflow.ellipsis),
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
          if (d != null && (d.kind == 'xlsx' || d.kind == 'docx' || d.kind == 'pptx'))
            IconButton(
              tooltip: tr('تعديل', 'Edit'),
              icon: const Icon(Icons.edit_rounded),
              onPressed: () => _openEditor(d),
            ),
          if (d != null && d.kind == 'pptx' && d.slides.isNotEmpty)
            IconButton(
              tooltip: tr('عرض الشرائح', 'Slideshow'),
              icon: const Icon(Icons.play_circle_outline_rounded),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => PptxSlideshowScreen(
                    title: _curFile.name,
                    slides: d.slides
                        .map((s) => EditableSlide(title: s.isNotEmpty ? s.first : '', bullets: s.length > 1 ? s.sublist(1) : const []))
                        .toList(),
                  ),
                ),
              ),
            ),
          IconButton(tooltip: t('search'), icon: const Icon(Icons.search), onPressed: () => setState(() => _searching = !_searching)),
          IconButton(
            tooltip: tr('تحويل إلى PDF', 'Export to PDF'),
            icon: const Icon(Icons.picture_as_pdf_rounded),
            onPressed: () => convertAnyFileToPdfDialog(context, initialPath: _curFile.path),
          ),
          IconButton(
            tooltip: tr('أداة القلم S Pen', 'S Pen tool'),
            icon: Icon(Icons.draw_rounded, color: _sPenActive ? const Color(0xFF0288D1) : null),
            onPressed: () {
              setState(() {
                _sPenActive = !_sPenActive;
                if (_sPenActive) _sPenMode = AppState.defaultStylusMode.value;
              });
            },
          ),
          ViewerEssentialsPopupMenu(
            filePath: _curFile.path,
            onSavedCopy: (newPath) => setState(() => _curFile = infoOf(newPath)),
            onRenamed: (newPath) => setState(() => _curFile = infoOf(newPath)),
            onExtraSelected: (v) async {
              if (d == null) return;
              switch (v) {
                case 'pc':
                  setState(() => _pcLayout = !_pcLayout);
                case 'tts':
                  TtsController.instance.speak(_plainText(d));
                case 'copy':
                  Clipboard.setData(ClipboardData(text: _plainText(d)));
                  notifyCmd(context, tr('تم نسخ النص بالكامل', 'All text copied'), icon: Icons.copy);
                case 'csv':
                  if (d.sheets.isNotEmpty) {
                    final sh = d.sheets[_sheetIdx.clamp(0, d.sheets.length - 1)];
                    await saveStringAnywhereDialog(
                      context,
                      content: buildCsvString(sh.rows),
                      suggestedName: '${sh.name}.csv',
                      allowedExtensions: const ['csv'],
                      includeUtf8Bom: true,
                    );
                  }
              }
            },
            extraItems: [
              if (d != null && (d.kind == 'docx' || d.kind == 'pptx'))
                CheckedPopupMenuItem(value: 'pc', checked: _pcLayout, child: Text(tr('وضع الكمبيوتر', 'PC layout'))),
              if (d != null && d.kind == 'xlsx' && d.sheets.isNotEmpty)
                PopupMenuItem(value: 'csv', child: Text(tr('تصدير الورقة إلى CSV...', 'Export sheet to CSV...'))),
              if (d != null) PopupMenuItem(value: 'tts', child: Text(tr('قراءة صوتية', 'Read aloud (TTS)'))),
              if (d != null) PopupMenuItem(value: 'copy', child: Text(tr('نسخ النص بالكامل', 'Copy all text'))),
            ],
          ),
        ],
      ),
      body: Column(children: [
        IncomingExternalFileBanner(
          filePath: _curFile.path,
          onSaved: (newPath) => setState(() => _curFile = infoOf(newPath)),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text('$_error', textAlign: TextAlign.center)))
                  : d == null
                      ? Center(child: Text(t('empty')))
                      : StylusSmartWorkspace(
                          filePath: _curFile.path,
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
                                ? Center(child: Text(tr('تعذّر قراءة هذا التنسيق القديم، يمكنك مشاركته أو فتحه بتطبيق آخر', 'Cannot parse legacy file')))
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
        ),
      ]),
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
  late FInfo _curFile = widget.file;
  List<_EpubChapter> _chapters = [];
  late int _cur = AppState.epubChapter(widget.file.path);
  int _themeMode = 0;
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
      final list = await compute(_parseEpub, _curFile.path);
      if (!mounted) return;
      setState(() {
        _chapters = list;
        if (_cur >= list.length) _cur = 0;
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

  void _setChapter(int i) {
    setState(() => _cur = i.clamp(0, math.max(0, _chapters.length - 1)));
    AppState.saveEpubChapter(_curFile.path, _cur);
  }

  Color get _bg => switch (_themeMode) { 1 => const Color(0xFFF4ECD8), 2 => const Color(0xFF14171A), _ => Colors.white };
  Color get _fg => switch (_themeMode) { 1 => const Color(0xFF4A3B28), 2 => Colors.white70, _ => Colors.black87 };

  void _showChapters() {
    final bms = AppState.epubBookmarks(_curFile.path).toSet();
    showModalBottomSheet(
      context: context,
      builder: (b) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              const Icon(Icons.menu_book, color: Colors.indigo),
              const SizedBox(width: 8),
              Expanded(child: Text('${tr('الفصول', 'Chapters')} (${_chapters.length})', style: const TextStyle(fontSize: 16))),
              IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(b)),
            ]),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: _chapters.length,
              itemBuilder: (_, i) => ListTile(
                selected: i == _cur,
                leading: bms.contains(i) ? const Icon(Icons.bookmark, color: Colors.amber) : Text('${i + 1}'),
                title: Text(_chapters[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                onTap: () {
                  Navigator.pop(b);
                  _setChapter(i);
                },
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Future<void> _searchBook() async {
    final q = await askText(context, tr('البحث داخل الكتاب', 'Search inside book'));
    if (q == null || q.trim().isEmpty || !mounted) return;
    final low = q.trim().toLowerCase();
    final hits = <(int idx, String snippet)>[];
    for (var i = 0; i < _chapters.length; i++) {
      final t = _chapters[i].text;
      final pos = t.toLowerCase().indexOf(low);
      if (pos >= 0) {
        final start = math.max(0, pos - 24);
        final end = math.min(t.length, pos + low.length + 40);
        hits.add((i, t.substring(start, end).replaceAll('\n', ' ')));
      }
    }
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      builder: (b) => SafeArea(
        child: hits.isEmpty
            ? Padding(padding: const EdgeInsets.all(24), child: Text(tr('لا توجد نتائج مطابقة', 'No matches found')))
            : ListView.builder(
                itemCount: hits.length,
                itemBuilder: (_, i) {
                  final h = hits[i];
                  return ListTile(
                    leading: const Icon(Icons.search),
                    title: Text(_chapters[h.$1].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text('...${h.$2}...', maxLines: 2, overflow: TextOverflow.ellipsis),
                    onTap: () {
                      Navigator.pop(b);
                      _setChapter(h.$1);
                    },
                  );
                },
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ch = _chapters.isNotEmpty ? _chapters[_cur] : null;
    final rtl = ch != null && RegExp(r'[\u0600-\u06FF]').hasMatch(ch.text.length > 200 ? ch.text.substring(0, 200) : ch.text);
    final selectTextMode = _sPenActive && _sPenMode == StylusMode.selectText;
    final isBm = AppState.epubBookmarks(_curFile.path).contains(_cur);

    return Scaffold(
      backgroundColor: _bg,
      appBar: AppBar(
        title: Text(ch?.title ?? _curFile.name, overflow: TextOverflow.ellipsis),
        actions: [
          if (_chapters.isNotEmpty) ...[
            IconButton(
              tooltip: tr('بحث في الكتاب', 'Search book'),
              icon: const Icon(Icons.search),
              onPressed: _searchBook,
            ),
            IconButton(
              tooltip: isBm ? tr('إزالة العلامة المرجعية', 'Remove bookmark') : tr('علامة مرجعية للفصل', 'Bookmark chapter'),
              icon: Icon(isBm ? Icons.bookmark : Icons.bookmark_border, color: isBm ? Colors.amber : null),
              onPressed: () {
                final added = AppState.toggleEpubBookmark(_curFile.path, _cur);
                setState(() {});
                notifyCmd(context, added ? tr('تم حفظ العلامة المرجعية', 'Chapter bookmarked') : tr('تمت إزالة العلامة المرجعية', 'Bookmark removed'), icon: Icons.bookmark);
              },
            ),
            IconButton(tooltip: tr('الفصول', 'Chapters'), icon: const Icon(Icons.menu_book), onPressed: _showChapters),
          ],
          ViewerEssentialsPopupMenu(
            filePath: _curFile.path,
            onSavedCopy: (newPath) => setState(() => _curFile = infoOf(newPath)),
            onRenamed: (newPath) => setState(() => _curFile = infoOf(newPath)),
            onExtraSelected: (v) {
              switch (v) {
                case 'inc':
                  setState(() => _fontSize = (_fontSize + 2).clamp(12, 30));
                case 'dec':
                  setState(() => _fontSize = (_fontSize - 2).clamp(12, 30));
                case 'theme':
                  setState(() => _themeMode = (_themeMode + 1) % 3);
                case 'spen':
                  setState(() {
                    _sPenActive = !_sPenActive;
                    if (_sPenActive) _sPenMode = AppState.defaultStylusMode.value;
                  });
                case 'pdf':
                  convertAnyFileToPdfDialog(context, initialPath: _curFile.path);
                case 'tts':
                  if (ch != null) TtsController.instance.speak(ch.text);
                case 'copy':
                  if (ch != null) {
                    Clipboard.setData(ClipboardData(text: ch.text));
                    notifyCmd(context, tr('تم نسخ الفصل', 'Chapter copied'), icon: Icons.copy);
                  }
              }
            },
            extraItems: [
              PopupMenuItem(value: 'theme', child: Text(tr('تغيير لون القراءة (فاتح/كريمي/داكن)', 'Cycle reader theme'))),
              PopupMenuItem(value: 'inc', child: Text(tr('تكبير الخط +', 'Font +'))),
              PopupMenuItem(value: 'dec', child: Text(tr('تصغير الخط -', 'Font -'))),
              PopupMenuItem(value: 'spen', child: Text(tr('أداة القلم S Pen', 'S Pen tool'))),
              PopupMenuItem(value: 'pdf', child: Text(tr('تحويل الكتاب إلى PDF', 'Convert to PDF'))),
              if (ch != null) PopupMenuItem(value: 'tts', child: Text(tr('قراءة الفصل صوتياً', 'Read chapter aloud'))),
              if (ch != null) PopupMenuItem(value: 'copy', child: Text(tr('نسخ نص الفصل', 'Copy chapter'))),
            ],
          ),
        ],
      ),
      body: Column(children: [
        IncomingExternalFileBanner(
          filePath: _curFile.path,
          onSaved: (newPath) => setState(() => _curFile = infoOf(newPath)),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? Center(child: Text(_error!))
                  : ch == null
                      ? Center(child: Text(t('empty')))
                      : StylusSmartWorkspace(
                          filePath: _curFile.path,
                          sectionKey: 'epub_ch_$_cur',
                          barVisible: _sPenActive,
                          mode: _sPenMode,
                          onModeChanged: (m) => setState(() => _sPenMode = m),
                          onCloseBar: () => setState(() => _sPenActive = false),
                          child: AppScrollbar(
                            builder: (_, sc) {
                              final paras = ch.text.split(RegExp(r'\n+'));
                              return Directionality(
                                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                                child: ListView.builder(
                                  controller: sc,
                                  padding: const EdgeInsets.all(18),
                                  itemCount: paras.length,
                                  itemBuilder: (_, i) {
                                    final para = paras[i].trim();
                                    if (para.isEmpty) return const SizedBox(height: 8);
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 10),
                                      child: AdaptiveStylusText(
                                        para,
                                        selectTextMode: selectTextMode,
                                        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                                        style: TextStyle(fontFamily: 'Amiri', fontSize: _fontSize, height: 1.7, color: _fg),
                                      ),
                                    );
                                  },
                                ),
                              );
                            },
                          ),
                        ),
        ),
      ]),
      bottomNavigationBar: _chapters.length > 1
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.chevron_right),
                    label: Text(tr('السابق', 'Prev')),
                    onPressed: _cur > 0 ? () => _setChapter(_cur - 1) : null,
                  ),
                  Text('${_cur + 1} / ${_chapters.length}'),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.chevron_left),
                    label: Text(tr('التالي', 'Next')),
                    onPressed: _cur < _chapters.length - 1 ? () => _setChapter(_cur + 1) : null,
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
  late FInfo _curFile = widget.file;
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
      final res = await _ch.invokeMethod<Map>('inspect', {'path': _curFile.path});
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
      await _ch.invokeMethod('install', {'path': _curFile.path});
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
    final suggestedApkName = info?['label'] != null && info?['versionName'] != null
        ? '${'${info!['label']}'.replaceAll(RegExp(r'[/\\:*?"<>|]'), '_')}_v${info['versionName']}.apk'
        : _curFile.name;

    return Scaffold(
      appBar: AppBar(
        title: Text(_curFile.name, overflow: TextOverflow.ellipsis),
        actions: [
          ViewerQuickSaveButton(
            filePath: _curFile.path,
            suggestedName: suggestedApkName,
            onSaved: (newPath) => setState(() => _curFile = infoOf(newPath)),
          ),
          ViewerEssentialsPopupMenu(
            filePath: _curFile.path,
            onSavedCopy: (newPath) => setState(() => _curFile = infoOf(newPath)),
            onRenamed: (newPath) => setState(() => _curFile = infoOf(newPath)),
          ),
        ],
      ),
      body: Column(children: [
        IncomingExternalFileBanner(
          filePath: _curFile.path,
          onSaved: (newPath) => setState(() => _curFile = infoOf(newPath)),
        ),
        Expanded(
          child: _loading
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
                                Text('${info?['label'] ?? _curFile.name}', style: const TextStyle(fontSize: 18)),
                                InkWell(
                                  onTap: () {
                                    final pkg = '${info?['packageName'] ?? ''}';
                                    if (pkg.isNotEmpty) {
                                      Clipboard.setData(ClipboardData(text: pkg));
                                      notifyCmd(context, tr('تم نسخ اسم الحزمة', 'Package ID copied'), icon: Icons.copy);
                                    }
                                  },
                                  child: Text('${info?['packageName'] ?? ''}', style: const TextStyle(color: Colors.grey, fontSize: 12.5)),
                                ),
                                const SizedBox(height: 4),
                                Text('v${info?['versionName'] ?? '?'} (${info?['versionCode'] ?? '?'}) • ${fmtSize(_curFile.size)}'),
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
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                          child: FilledButton.tonalIcon(
                            icon: const Icon(Icons.save_alt_rounded, size: 18),
                            label: Text(tr('حفظ APK في...', 'Save APK to...')),
                            onPressed: () => saveFileAnywhereDialog(context, sourcePath: _curFile.path, suggestedName: suggestedApkName),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.folder_zip_outlined, size: 18),
                            label: Text(tr('تصفح المحتوى', 'Browse files')),
                            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ArchiveViewerScreen(_curFile))),
                          ),
                        ),
                      ]),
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
        ),
      ]),
    );
  }
}
