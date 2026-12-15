import 'dart:typed_data';
import 'package:flutter/material.dart';

class DroppedUploadFile {
  final String name;
  final Uint8List bytes;
  const DroppedUploadFile({required this.name, required this.bytes});
}

class PmWebDropZone extends StatelessWidget {
  final Widget child;
  final ValueChanged<List<DroppedUploadFile>> onFilesDropped;

  const PmWebDropZone({
    super.key,
    required this.child,
    required this.onFilesDropped,
  });

  @override
  Widget build(BuildContext context) => child;
}
