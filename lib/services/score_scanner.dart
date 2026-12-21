import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

import '../logic/score_reader.dart';

/// Reads a credit score from a screenshot, on the phone (nothing is sent
/// anywhere).
abstract class ScoreScanner {
  /// Lets the person pick a picture; null if they backed out.
  Future<String?> pickImage();

  Future<ScoreReading> read(String imagePath);
}

class DeviceScoreScanner implements ScoreScanner {
  const DeviceScoreScanner();

  @override
  Future<String?> pickImage() async => (await ImagePicker().pickImage(source: ImageSource.gallery))?.path;

  @override
  Future<ScoreReading> read(String imagePath) async {
    final recognizer = TextRecognizer();
    try {
      final text = await recognizer.processImage(InputImage.fromFilePath(imagePath));
      return readScore([
        for (final b in text.blocks)
          for (final l in b.lines) OcrLine(l.text, l.boundingBox.height),
      ]);
    } finally {
      await recognizer.close();
    }
  }
}
