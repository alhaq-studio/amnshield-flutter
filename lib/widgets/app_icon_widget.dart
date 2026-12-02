import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/app_icon_service.dart';

class AppIconWidget extends StatefulWidget {
  final String executable;
  final String displayName;
  final String? path;
  final bool isWhitelisted;
  final double size;

  const AppIconWidget({
    super.key,
    required this.executable,
    required this.displayName,
    this.path,
    this.isWhitelisted = false,
    this.size = 36,
  });

  @override
  State<AppIconWidget> createState() => _AppIconWidgetState();
}

class _AppIconWidgetState extends State<AppIconWidget> {
  late Future<String?> _iconFuture;

  @override
  void initState() {
    super.initState();
    _iconFuture = AppIconService.getIconBase64(widget.executable, widget.path);
  }

  @override
  void didUpdateWidget(covariant AppIconWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.executable != widget.executable || oldWidget.path != widget.path) {
      _iconFuture = AppIconService.getIconBase64(widget.executable, widget.path);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<String?>(
      future: _iconFuture,
      builder: (context, snapshot) {
        if (snapshot.hasData && snapshot.data != null && snapshot.data!.isNotEmpty) {
          return SizedBox(
            width: widget.size,
            height: widget.size,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(widget.size * 0.2),
              child: Image.memory(
                base64Decode(snapshot.data!),
                width: widget.size,
                height: widget.size,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => _buildAvatar(context),
              ),
            ),
          );
        }
        return _buildAvatar(context);
      },
    );
  }

  Widget _buildAvatar(BuildContext context) {
    final radius = widget.size / 2;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: CircleAvatar(
        radius: radius,
        backgroundColor: widget.isWhitelisted
            ? Colors.green.shade100
            : Theme.of(context).colorScheme.secondaryContainer,
        child: Text(
          widget.displayName.isNotEmpty ? widget.displayName[0].toUpperCase() : '?',
          style: TextStyle(
            fontSize: widget.size * 0.42,
            fontWeight: FontWeight.bold,
            color: widget.isWhitelisted
                ? Colors.green.shade800
                : Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}
