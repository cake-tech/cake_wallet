import "dart:io";

import "package:file_picker/file_picker.dart";
import "package:flutter/services.dart";

class MacOSFilePicker extends FilePicker {
  static const _channel = MethodChannel("com.cake_wallet/native_utils");

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) =>
      _channel.invokeMethod<String>("saveFile", {"dialogTitle": dialogTitle, "fileName": fileName});

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final path = await _channel.invokeMethod<String>("pickFile");
    if (path == null) {
      return null;
    }

    return FilePickerResult([
      PlatformFile(path: path, name: path.split("/").last, size: FileStat.statSync(path).size),
    ]);
  }
}
