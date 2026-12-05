import 'dart:async';
import 'dart:ui' as ui;

import 'package:barcode_widget/barcode_widget.dart' as barcode_widget;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/di/service_locator.dart';
import '../../core/theme/app_theme.dart';
import '../../data/store_service.dart';
import 'store_helpers.dart';

Future<void> showProductBarcodeDialog(
  BuildContext context,
  Map<String, Object?> product,
) async {
  final barcode = await sl<StoreService>().ensureProductBarcode(
    product['id'] as int,
  );
  if (!context.mounted) return;
  final barcodeImageKey = GlobalKey();

  await showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final screen = MediaQuery.sizeOf(dialogContext);
      return Dialog(
        backgroundColor: AppTheme.canvas,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 420,
            maxHeight: screen.height - 48,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Product barcode',
                        style: TextStyle(
                          fontFamily: AppTheme.headingFont,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.ink,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(dialogContext),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  product['name'] as String? ?? 'Product',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: AppTheme.headingFont,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 16),
                // The rounded card is OUTSIDE the RepaintBoundary so the
                // exported PNG captures only the clean square label.
                Container(
                  clipBehavior: Clip.hardEdge,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: RepaintBoundary(
                    key: barcodeImageKey,
                    child: BarcodeCaptureLabel(
                      data: barcode,
                      maxWidth: (screen.width - 120).clamp(180.0, 340.0),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Scan this barcode from Products to manage the item, or from POS to add it to checkout.',
                  textAlign: TextAlign.center,
                  style: Theme.of(dialogContext).textTheme.bodySmall
                      ?.copyWith(color: AppTheme.muted),
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: () => _exportBarcodeImage(
                    dialogContext,
                    barcodeImageKey,
                    product['name'] as String? ?? 'product',
                  ),
                  icon: const Icon(Icons.download_rounded),
                  label: const Text('Export barcode as PNG'),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

Future<void> _exportBarcodeImage(
  BuildContext context,
  GlobalKey boundaryKey,
  String productName,
) async {
  final devicePixelRatio = MediaQuery.devicePixelRatioOf(context).clamp(
    3.0,
    4.0,
  );
  try {
    await WidgetsBinding.instance.endOfFrame;
    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) {
      throw const FormatException('Barcode image is not ready yet.');
    }
    final size = renderObject.size;
    if (renderObject.debugNeedsLayout ||
        size.isEmpty ||
        size.width <= 0 ||
        size.height <= 0) {
      throw const FormatException('Barcode image is not ready yet.');
    }
    final image = await renderObject.toImage(pixelRatio: devicePixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw const FormatException('Could not create the barcode image.');
      }
      final safeName = productName
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final fileName = '${safeName.isEmpty ? 'product' : safeName}_barcode.png';
      final saved = await FilePicker.saveFile(
        fileName: fileName,
        bytes: data.buffer.asUint8List(),
        mimeType: 'image/png',
        dialogTitle: 'Export product barcode',
      );
      if (saved != null && context.mounted) {
        toast(context, 'Barcode exported successfully.');
      }
    } finally {
      image.dispose();
    }
  } catch (error) {
    if (context.mounted) {
      toast(context, 'Could not export barcode: $error');
    }
  }
}

/// A clean, square barcode label enclosed by a `RepaintBoundary`.
///
/// The outer `RepaintBoundary` should be provided by the caller so the
/// captured image does NOT include the rounded-corner / gray-border card
/// decoration that lives outside this widget.
class BarcodeCaptureLabel extends StatelessWidget {
  const BarcodeCaptureLabel({
    required this.data,
    required this.maxWidth,
    super.key,
  });

  /// The barcode string to render.
  final String data;

  /// The maximum width (in logical pixels) for the barcode widget.
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.all(16),
      child: Center(
        child: barcode_widget.BarcodeWidget(
          barcode: barcode_widget.Barcode.code128(),
          data: data,
          width: maxWidth,
          height: 112,
          color: Colors.black,
          backgroundColor: Colors.white,
          drawText: true,
          padding: const EdgeInsets.all(8),
          style: const TextStyle(
            color: AppTheme.ink,
            fontWeight: FontWeight.w600,
            letterSpacing: 1.2,
          ),
        ),
      ),
    );
  }
}

Future<String?> showScannedProductActions(
  BuildContext context,
  Map<String, Object?> product,
) => showDialog<String>(
  context: context,
  builder: (dialogContext) {
    final screen = MediaQuery.sizeOf(dialogContext);
    final stock = (product['stock'] as num?)?.toInt() ?? 0;
    final unit = product['unit_type'] as String? ?? 'piece';
    return Dialog(
      backgroundColor: AppTheme.canvas,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight: screen.height - 48,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Product found',
                      style: TextStyle(
                        fontFamily: AppTheme.headingFont,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppTheme.mintLight,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.inventory_2_outlined,
                        color: AppTheme.deepGreen,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            product['name'] as String? ?? 'Product',
                            style: const TextStyle(
                              fontFamily: AppTheme.headingFont,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${product['category'] ?? 'General'} · $stock $unit',
                            style: const TextStyle(color: AppTheme.muted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _ProductScanAction(
                icon: Icons.edit_outlined,
                label: 'Edit product',
                onTap: () => Navigator.pop(dialogContext, 'edit'),
              ),
              _ProductScanAction(
                icon: Icons.inventory_2_outlined,
                label: 'Update stock',
                onTap: () => Navigator.pop(dialogContext, 'stock'),
              ),
              _ProductScanAction(
                icon: Icons.straighten_rounded,
                label: 'Manage units',
                onTap: () => Navigator.pop(dialogContext, 'units'),
              ),
              _ProductScanAction(
                icon: Icons.history_rounded,
                label: 'Stock history',
                onTap: () => Navigator.pop(dialogContext, 'history'),
              ),
            ],
          ),
        ),
      ),
    );
  },
);

class _ProductScanAction extends StatelessWidget {
  const _ProductScanAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: AppTheme.border),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: AppTheme.mintLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: AppTheme.deepGreen, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppTheme.ink,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: AppTheme.muted),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<String?> showProductBarcodeScanner(BuildContext context) =>
    showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _ProductBarcodeScannerDialog(),
    );

class _ProductBarcodeScannerDialog extends StatefulWidget {
  const _ProductBarcodeScannerDialog();

  @override
  State<_ProductBarcodeScannerDialog> createState() =>
      _ProductBarcodeScannerDialogState();
}

class _ProductBarcodeScannerDialogState
    extends State<_ProductBarcodeScannerDialog> {
  late final MobileScannerController _controller;
  bool _handledScan = false;

  @override
  void initState() {
    super.initState();
    _controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const [
        BarcodeFormat.code128,
        BarcodeFormat.code39,
        BarcodeFormat.code93,
        BarcodeFormat.ean13,
        BarcodeFormat.ean8,
        BarcodeFormat.upcA,
        BarcodeFormat.upcE,
        BarcodeFormat.itf2of5,
        BarcodeFormat.codabar,
      ],
    );
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handledScan) return;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue?.trim();
      if (value == null || value.isEmpty) continue;
      _handledScan = true;
      Navigator.of(context).pop(value);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: AppTheme.canvas,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 440,
          maxHeight: screen.height - 48,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Scan product barcode',
                      style: TextStyle(
                        fontFamily: AppTheme.headingFont,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close scanner',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(
                  height: (screen.height * .42).clamp(220.0, 340.0),
                  child: Stack(
                    fit: StackFit.expand,
                    alignment: Alignment.center,
                    children: [
                      MobileScanner(
                        controller: _controller,
                        onDetect: _onDetect,
                        errorBuilder: (context, error) => ColoredBox(
                          color: AppTheme.deepGreen,
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.no_photography_outlined,
                                  color: Colors.white,
                                  size: 36,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  error.errorCode ==
                                          MobileScannerErrorCode
                                              .permissionDenied
                                      ? 'Allow camera access in Android settings to scan product codes.'
                                      : 'The camera is unavailable. Close other camera apps and try again.',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      IgnorePointer(
                        child: Center(
                          child: Container(
                            width: (screen.width - 100)
                                .clamp(200.0, 300.0)
                                .toDouble(),
                            height: 96,
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: AppTheme.mint,
                                width: 3,
                              ),
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Place the barcode inside the frame to scan it.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppTheme.muted),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
