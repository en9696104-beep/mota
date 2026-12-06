/// 远程操控页 —— 手机像 WorkBuddy 一样"看着电脑屏幕干活"
///
/// 三段式交互：
/// 1. 顶部实时截图（轮询 /work/screenshot，可暂停/刷新）；
/// 2. 中部屏幕触控区：单击=左键、长按=右键、拖拽=拖动；
/// 3. 底部工具条：文本输入、组合键、窗口列表、打开应用。
///
/// 所有动作走 /work/gui/{action}（令牌鉴权 + 能力位 + 护栏），
/// 危险动作对端返回需审批提示，引导改用「任务调度」。
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../theme/app_theme.dart';
import '../models/work_device.dart';
import '../services/work_client.dart';

class WorkRemotePage extends StatefulWidget {
  const WorkRemotePage({super.key, required this.device});

  final WorkDevice device;

  @override
  State<WorkRemotePage> createState() => _WorkRemotePageState();
}

class _WorkRemotePageState extends State<WorkRemotePage> {
  late final WorkClient _client;
  Timer? _pollTimer;

  Uint8List? _screenshot;
  String? _error;
  bool _loading = true;
  bool _paused = false;
  Size? _screenSize; // 截图逻辑分辨率（用于坐标换算）
  Offset? _lastTap;

  final _textCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _client = WorkClient(
      widget.device.endpoint,
      token: widget.device.token.isEmpty ? null : widget.device.token,
    );
    _refresh();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_paused || !mounted) return;
      await _refresh(silent: true);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _textCtrl.dispose();
    _client.close();
    super.dispose();
  }

  Future<void> _refresh({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    final bytes = await _client.fetchScreenshot();
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (bytes != null) {
        _screenshot = bytes;
        _error = null;
        // 用图片实际像素作为坐标换算基准（decodeImage 在下方按字节估算）
        _screenSize ??= _decodeSize(bytes);
      } else if (!silent) {
        _error = '截图失败：请确认对端在线且已开启「桌面操控」权限';
      }
    });
  }

  /// 从 PNG 头读取宽高（IHDR 位于字节 16-23，大端 32 位）
  Size? _decodeSize(Uint8List bytes) {
    if (bytes.length < 24) return null;
    int be32(int off) => (bytes[off] << 24) |
        (bytes[off + 1] << 16) |
        (bytes[off + 2] << 8) |
        bytes[off + 3];
    final w = be32(16);
    final h = be32(20);
    if (w <= 0 || h <= 0 || w > 20000 || h > 20000) return null;
    return Size(w.toDouble(), h.toDouble());
  }

  Future<void> _act(String action, {Map<String, dynamic> args = const {}}) async {
    final (ok, msg) = await _client.guiAction(action, args: args);
    if (!mounted) return;
    if (!ok) {
      setState(() => _error = msg);
      Get.snackbar(
        '操作未执行',
        msg,
        snackPosition: SnackPosition.BOTTOM,
        duration: const Duration(seconds: 4),
      );
    } else {
      // 操作后立刻刷新一次，尽量看到结果
      unawaited(_refresh(silent: true));
    }
  }

  void _onTapDown(TapDownDetails d) {
    _lastTap = d.localPosition;
  }

  void _onTapUp(TapUpDetails d) {
    final p = _toLogical(d.localPosition);
    if (p == null) return;
    _act('click', args: {'x': p.dx, 'y': p.dy});
  }

  void _onLongPress() {
    final p = _toLogical(_lastTap);
    if (p == null) return;
    _act('right_click', args: {'x': p.dx, 'y': p.dy});
  }

  void _onDragEnd(DragEndDetails d) {
    // Flutter 的 DragEndDetails 无终点坐标，用最近一次 tap 位置近似：
    // 这里以长按拖拽场景为主，起点取上次按下点，终点用速度方向推算一小段。
    final start = _lastTap;
    if (start == null) return;
    final logicalStart = _toLogical(start);
    if (logicalStart == null) return;
    // DragEndDetails 只有沿主轴的 primaryVelocity；用其推算终点偏移。
    final velocity = d.primaryVelocity ?? 0;
    final end = Offset(
      logicalStart.dx + velocity.clamp(-200.0, 200.0),
      logicalStart.dy,
    );
    _act('drag', args: {
      'x1': logicalStart.dx,
      'y1': logicalStart.dy,
      'x2': end.dx,
      'y2': end.dy,
    });
  }

  Offset? _toLogical(Offset? local) {
    if (local == null || _screenSize == null) return null;
    final box = _screenKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || box.size.width <= 0 || box.size.height <= 0) return null;
    return Offset(
      local.dx / box.size.width * _screenSize!.width,
      local.dy / box.size.height * _screenSize!.height,
    );
  }

  final _screenKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          '远程操控 · @d'.trParams({'d': widget.device.name}),
          style: const TextStyle(fontSize: 16),
        ),
        actions: <Widget>[
          IconButton(
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
            tooltip: _paused ? '继续刷新' : '暂停刷新',
            onPressed: () => setState(() => _paused = !_paused),
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '立即刷新',
            onPressed: () => _refresh(),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: Text(
                  _error!,
                  style: const TextStyle(color: AppColors.danger, fontSize: 12),
                ),
              ),
            Expanded(
              child: _buildScreen(),
            ),
            _buildToolbar(),
          ],
        ),
      ),
    );
  }

  Widget _buildScreen() {
    final image = _screenshot;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Container(
        key: _screenKey,
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: image == null
            ? Center(
                child: _loading
                    ? const CircularProgressIndicator(color: AppColors.accent)
                    : Text(
                        '等待截图…'.tr,
                        style: const TextStyle(
                          color: AppColors.textTertiary,
                          fontSize: 13,
                        ),
                      ),
              )
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: _onTapDown,
                onTapUp: _onTapUp,
                onLongPress: _onLongPress,
                onPanUpdate: (d) {
                  _lastTap = d.localPosition;
                },
                onPanEnd: _onDragEnd,
                child: Image.memory(
                  image,
                  width: double.infinity,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
      ),
    );
  }

  Widget _buildToolbar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _textCtrl,
                  style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
                  decoration: InputDecoration(
                    hintText: '输入文字到电脑',
                    hintStyle: const TextStyle(
                      color: AppColors.textTertiary,
                      fontSize: 12,
                    ),
                    filled: true,
                    fillColor: AppColors.surfaceHigh,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.keyboard_return, size: 16),
                label: const Text('输入', style: TextStyle(fontSize: 12)),
                onPressed: () {
                  final text = _textCtrl.text;
                  if (text.isEmpty) return;
                  _act('type_text', args: {'text': text});
                  _textCtrl.clear();
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: <Widget>[
                _keyChip('Ctrl+C', 'ctrl+c'),
                _keyChip('Ctrl+V', 'ctrl+v'),
                _keyChip('Ctrl+A', 'ctrl+a'),
                _keyChip('Ctrl+S', 'ctrl+s'),
                _keyChip('Enter', 'enter', keyPress: true),
                _keyChip('Tab', 'tab', keyPress: true),
                _keyChip('Esc', 'esc', keyPress: true),
                _keyChip('Alt+Tab', 'alt+tab'),
                _keyChip('Win', 'cmd'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _keyChip(String label, String value, {bool keyPress = false}) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ActionChip(
        label: Text(label, style: const TextStyle(fontSize: 11)),
        backgroundColor: AppColors.surfaceHigh,
        side: const BorderSide(color: AppColors.border),
        onPressed: () => keyPress
            ? _act('key_press', args: {'key': value})
            : _act('hotkey', args: {'combo': value}),
      ),
    );
  }
}
