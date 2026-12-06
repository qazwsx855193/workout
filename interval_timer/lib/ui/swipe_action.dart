import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'palette.dart';

/// Horizontal drag that only claims the gesture when [allow] accepts the
/// direction moved so far, so other drags (e.g. a parent PageView) still win
/// in the other direction.
class _DirectionalDragRecognizer extends HorizontalDragGestureRecognizer {
  _DirectionalDragRecognizer({super.debugOwner});

  bool Function(double dx) allow = (_) => true;
  double _dx = 0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _dx = 0;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) _dx += event.delta.dx;
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      allow(_dx) &&
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      );
}

/// Swipe left to reveal a delete button behind [child]. Swiping right on a
/// closed tile is left to ancestors.
class SwipeToDelete extends StatefulWidget {
  const SwipeToDelete({
    super.key,
    required this.child,
    required this.onDelete,
    this.borderRadius = 20,
  });

  final Widget child;
  final VoidCallback onDelete;
  final double borderRadius;

  @override
  State<SwipeToDelete> createState() => _SwipeToDeleteState();
}

class _SwipeToDeleteState extends State<SwipeToDelete>
    with SingleTickerProviderStateMixin {
  static const _actionWidth = 96.0;
  static const _flingVelocity = 300.0;

  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );

  @override
  void dispose() {
    _open.dispose();
    super.dispose();
  }

  void _settle(bool open) => open ? _open.forward() : _open.reverse();

  void _onUpdate(DragUpdateDetails d) {
    _open.value -= (d.primaryDelta ?? 0) / _actionWidth;
  }

  void _onEnd(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (v < -_flingVelocity) {
      _settle(true);
    } else if (v > _flingVelocity) {
      _settle(false);
    } else {
      _settle(_open.value > 0.5);
    }
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.borderRadius);
    return RawGestureDetector(
      gestures: {
        _DirectionalDragRecognizer:
            GestureRecognizerFactoryWithHandlers<_DirectionalDragRecognizer>(
              () => _DirectionalDragRecognizer(debugOwner: this),
              (r) => r
                ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
                ..allow = ((dx) => dx < 0 || _open.value > 0)
                ..onUpdate = _onUpdate
                ..onEnd = _onEnd
                ..onCancel = () => _settle(_open.value > 0.5),
            ),
      },
      child: AnimatedBuilder(
        animation: _open,
        child: widget.child,
        builder: (context, child) {
          final open = _open.value;
          return ClipRRect(
            borderRadius: radius,
            child: Stack(
              children: [
                if (open > 0)
                  Positioned.fill(
                    child: Material(
                      color: Palette.work,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: SizedBox(
                          width: _actionWidth,
                          child: InkWell(
                            key: const Key('swipeDelete'),
                            onTap: () {
                              _open.value = 0;
                              widget.onDelete();
                            },
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.delete_outline,
                                  color: Palette.onPhase,
                                ),
                                SizedBox(height: 2),
                                Text(
                                  '刪除',
                                  style: TextStyle(
                                    color: Palette.onPhase,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Transform.translate(
                  offset: Offset(-open * _actionWidth, 0),
                  child: open > 0
                      // While open, a tap on the tile closes it instead of
                      // activating it.
                      ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _settle(false),
                          child: AbsorbPointer(child: child),
                        )
                      : child,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
