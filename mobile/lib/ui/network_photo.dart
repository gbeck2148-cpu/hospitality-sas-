import 'package:flutter/material.dart';

import 'mobile_theme.dart';

class NetworkPhoto extends StatelessWidget {
  const NetworkPhoto({
    super.key,
    required this.url,
    required this.size,
    this.borderRadius = 10,
    this.placeholderIcon = Icons.image_outlined,
  });

  final String? url;
  final double size;
  final double borderRadius;
  final IconData placeholderIcon;

  @override
  Widget build(BuildContext context) {
    final imageUrl = url?.trim();
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: imageUrl == null || imageUrl.isEmpty
            ? _placeholder()
            : Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _placeholder(),
              ),
      ),
    );
  }

  Widget _placeholder() => ColoredBox(
    color: MobilePalette.successTileSurface,
    child: Icon(
      placeholderIcon,
      color: MobilePalette.successText,
      size: size * .5,
    ),
  );
}
