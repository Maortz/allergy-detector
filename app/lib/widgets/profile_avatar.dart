import 'dart:convert';

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

/// Circular profile avatar (home-dashboard §7.6).
///
/// Shows the decoded [avatarData] photo when it is valid base64 image data.
/// Otherwise it falls back to [initial] (Inter SemiBold 18 pt, primary) on the
/// primary tint, and with no initial to a person icon on the same tint.
///
/// Decoding is cached in state: it runs once in [State.initState] and again in
/// [State.didUpdateWidget] only when [avatarData] changes, so a rebuild never
/// re-decodes or flickers.
class ProfileAvatar extends StatefulWidget {
  const ProfileAvatar({
    super.key,
    this.avatarData,
    this.initial,
    this.size = 36,
  });

  /// Base64-encoded image (`UserProfile.avatarData`).
  final String? avatarData;

  /// Shown when there is no decodable photo.
  final String? initial;

  /// Circle diameter.
  final double size;

  @override
  State<ProfileAvatar> createState() => _ProfileAvatarState();
}

class _ProfileAvatarState extends State<ProfileAvatar> {
  MemoryImage? _image;

  @override
  void initState() {
    super.initState();
    _image = _decode(widget.avatarData);
  }

  @override
  void didUpdateWidget(ProfileAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarData != widget.avatarData) {
      _image = _decode(widget.avatarData);
    }
  }

  static MemoryImage? _decode(String? data) {
    if (data == null || data.isEmpty) return null;
    try {
      return MemoryImage(base64Decode(data));
    } on FormatException {
      return null;
    }
  }

  Widget _fallback(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final initial = widget.initial;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: context.colors.primaryTint,
      ),
      child: Center(
        child: initial != null
            ? FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  initial,
                  style: AppTypography.bodyLg.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colorScheme.primary,
                  ),
                ),
              )
            : Icon(Icons.person, color: colorScheme.primary),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return SizedBox.square(
      dimension: widget.size,
      child: image != null
          ? ClipOval(
              child: Image(
                image: image,
                fit: BoxFit.cover,
                width: widget.size,
                height: widget.size,
                errorBuilder: (context, error, stackTrace) =>
                    _fallback(context),
              ),
            )
          : _fallback(context),
    );
  }
}
