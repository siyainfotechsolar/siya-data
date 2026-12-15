import 'dart:js_interop';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

class DroppedUploadFile {
  final String name;
  final Uint8List bytes;
  const DroppedUploadFile({required this.name, required this.bytes});
}

class PmWebDropZone extends StatefulWidget {
  final Widget child;
  final ValueChanged<List<DroppedUploadFile>> onFilesDropped;

  const PmWebDropZone({
    super.key,
    required this.child,
    required this.onFilesDropped,
  });

  @override
  State<PmWebDropZone> createState() => _PmWebDropZoneState();
}

class _PmWebDropZoneState extends State<PmWebDropZone> {
  bool _isDragging = false;
  late final JSFunction _dragOverListener;
  late final JSFunction _dragLeaveListener;
  late final JSFunction _dropListener;

  @override
  void initState() {
    super.initState();
    _dragOverListener = ((web.DragEvent e) {
      e.preventDefault();
      if (!_isDragging && mounted) setState(() => _isDragging = true);
    }).toJS;
    _dragLeaveListener = ((web.DragEvent e) {
      if (_isDragging && mounted) setState(() => _isDragging = false);
    }).toJS;
    _dropListener = ((web.DragEvent e) {
      e.preventDefault();
      if (mounted) setState(() => _isDragging = false);
      _handleDrop(e);
    }).toJS;

    web.document.body?.addEventListener('dragover', _dragOverListener);
    web.document.body?.addEventListener('dragleave', _dragLeaveListener);
    web.document.body?.addEventListener('drop', _dropListener);
  }

  Future<void> _handleDrop(web.DragEvent e) async {
    final files = e.dataTransfer?.files;
    if (files == null || files.length == 0) return;

    final result = <DroppedUploadFile>[];
    for (var i = 0; i < files.length; i++) {
      final f = files.item(i);
      if (f == null) continue;
      final buffer = await f.arrayBuffer().toDart;
      final bytes = buffer.toDart.asUint8List();
      result.add(DroppedUploadFile(name: f.name, bytes: bytes));
    }
    if (result.isNotEmpty && mounted) {
      widget.onFilesDropped(result);
    }
  }

  @override
  void dispose() {
    web.document.body?.removeEventListener('dragover', _dragOverListener);
    web.document.body?.removeEventListener('dragleave', _dragLeaveListener);
    web.document.body?.removeEventListener('drop', _dropListener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: _isDragging
            ? Border.all(color: Theme.of(context).colorScheme.primary, width: 2.5)
            : null,
      ),
      child: widget.child,
    );
  }
}
