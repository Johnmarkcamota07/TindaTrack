import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';

class ProductAvatar extends StatelessWidget {
  final Map<String, Object?> product;
  const ProductAvatar(this.product, {super.key});

  @override
  Widget build(BuildContext context) {
    final bytes = product['image_bytes'] as Uint8List?;
    return CircleAvatar(
      radius: 25,
      backgroundColor: AppTheme.mintLight,
      foregroundColor: AppTheme.deepGreen,
      backgroundImage: bytes == null ? null : MemoryImage(bytes),
      child: bytes == null
          ? const Icon(Icons.inventory_2_outlined, size: 23)
          : null,
    );
  }
}

class PosProductImage extends StatelessWidget {
  const PosProductImage({super.key, required this.product});

  final Map<String, Object?> product;

  @override
  Widget build(BuildContext context) {
    final bytes = product['image_bytes'] as Uint8List?;
    return ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: bytes == null
          ? Container(
              color: AppTheme.mintLight,
              alignment: Alignment.center,
              child: const Icon(
                Icons.inventory_2_outlined,
                color: AppTheme.deepGreen,
                size: 25,
              ),
            )
          : Image.memory(
              bytes,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => Container(
                color: AppTheme.mintLight,
                alignment: Alignment.center,
                child: const Icon(
                  Icons.inventory_2_outlined,
                  color: AppTheme.deepGreen,
                  size: 25,
                ),
              ),
            ),
    );
  }
}
