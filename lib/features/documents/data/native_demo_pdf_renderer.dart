import 'package:flutter/services.dart';
import 'package:pdfx/pdfx.dart';

import '../../../core/domain/failure/failure.dart';
import '../../../core/domain/result/result.dart';
import '../domain/demo_pdf.dart';

/// Open/render/close one page per operation. No native document handle is
/// retained by the route. This adapter is for bounded synthetic PDFs only.
final class NativeDemoPdfRenderer implements DemoPdfRenderer {
  const NativeDemoPdfRenderer();

  @override
  Future<Result<DemoPdfPageImage>> render(DemoPdf pdf, int page) async {
    if (page < 1 || pdf.byteCount < 1 || pdf.byteCount > 512 * 1024) {
      return const Result.error(InvalidOperationFailure());
    }
    try {
      final document = await PdfDocument.openData(pdf.copyBytes());
      try {
        if (document.pagesCount < 1 || document.pagesCount > 2 ||
            page > document.pagesCount) {
          return const Result.error(InvalidResponseFailure());
        }
        final source = await document.getPage(page);
        try {
          if (!source.width.isFinite || !source.height.isFinite ||
              source.width <= 0 || source.height <= 0) {
            return const Result.error(InvalidResponseFailure());
          }
          // Bound both dimensions, not only width. Approximately 3 MP max.
          final longest = source.width > source.height ? source.width : source.height;
          final scale = 1600 / longest;
          final image = await source.render(
            width: source.width * scale, height: source.height * scale,
            format: PdfPageImageFormat.png,
          );
          if (image == null || image.bytes.isEmpty ||
              image.bytes.lengthInBytes > 12 * 1024 * 1024) {
            return const Result.error(InvalidResponseFailure());
          }
          return Result.ok(DemoPdfPageImage(page: page,
            totalPages: document.pagesCount, bytes: image.bytes));
        } finally {
          await source.close();
        }
      } finally {
        await document.close();
      }
    } on PlatformException {
      return const Result.error(InvalidResponseFailure());
    } on MissingPluginException {
      return const Result.error(InvalidOperationFailure());
    } on Exception {
      // Plugin-specific expected rendering exceptions are not exposed.
      return const Result.error(InvalidResponseFailure());
    }
  }
}
