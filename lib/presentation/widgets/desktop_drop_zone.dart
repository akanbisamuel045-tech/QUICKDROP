import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Wraps [child] in a desktop drag-and-drop intake target on Windows and macOS.
class DesktopDropZone extends StatefulWidget {
  final Widget child;
  final ValueChanged<List<String>> onPathsDropped;
  final bool enable;
  final bool? isDesktopOverride;

  const DesktopDropZone({
    super.key,
    required this.child,
    required this.onPathsDropped,
    this.enable = true,
    this.isDesktopOverride,
  });

  @override
  State<DesktopDropZone> createState() => _DesktopDropZoneState();
}

class _DesktopDropZoneState extends State<DesktopDropZone> {
  bool _isDragging = false;

  bool get _isDesktop =>
      widget.isDesktopOverride ??
      (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.windows ||
              defaultTargetPlatform == TargetPlatform.macOS));

  @override
  Widget build(BuildContext context) {
    if (!_isDesktop) return widget.child;

    final colorScheme = Theme.of(context).colorScheme;

    return DropTarget(
      enable: widget.enable,
      onDragEntered: (_) {
        if (!_isDragging) {
          setState(() => _isDragging = true);
        }
      },
      onDragExited: (_) {
        if (_isDragging) {
          setState(() => _isDragging = false);
        }
      },
      onDragDone: (details) {
        if (_isDragging) {
          setState(() => _isDragging = false);
        }
        final paths =
            details.files
                .map((file) => file.path)
                .where((path) => path.trim().isNotEmpty)
                .toList();
        if (paths.isNotEmpty) {
          widget.onPathsDropped(paths);
        }
      },
      child: Stack(
        children: [
          widget.child,
          if (_isDragging)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: colorScheme.primary,
                      width: 2.5,
                    ),
                  ),
                  child: Center(
                    child: Card(
                      elevation: 2,
                      color: colorScheme.primaryContainer,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 16,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.file_upload_outlined,
                              color: colorScheme.onPrimaryContainer,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Drop files or folders to send',
                              style: Theme.of(
                                context,
                              ).textTheme.titleMedium?.copyWith(
                                color: colorScheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

