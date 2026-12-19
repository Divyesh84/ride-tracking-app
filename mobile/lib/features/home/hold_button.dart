import 'package:material_ui/material_ui.dart';
import 'package:ride_tracking_app/core/haptics.dart';

/// A button that acts only after being held for [holdFor], filling as it's
/// held, so a ride can't be ended by a stray tap in a pocket or on a mount.
class HoldToConfirmButton extends StatefulWidget {
  const HoldToConfirmButton({
    super.key,
    required this.label,
    required this.holdingLabel,
    required this.color,
    required this.onColor,
    required this.onConfirmed,
    this.icon,
    this.holdFor = const Duration(milliseconds: 1200),
  });

  final String label;

  /// Shown while the button is being held.
  final String holdingLabel;
  final Color color;

  /// Text colour on the filled part.
  final Color onColor;
  final VoidCallback onConfirmed;
  final IconData? icon;
  final Duration holdFor;

  @override
  State<HoldToConfirmButton> createState() => _HoldToConfirmButtonState();
}

class _HoldToConfirmButtonState extends State<HoldToConfirmButton> with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: widget.holdFor,
    reverseDuration: const Duration(milliseconds: 250),
  )..addStatusListener(_onStatus);
  bool _holding = false;
  Offset? _pressedAt;

  /// How far a finger may slide (to scroll, say) before the hold is cancelled.
  static const double _slop = 24;

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    RideHaptics.confirmed();
    widget.onConfirmed();
    _holding = false;
    _progress.value = 0;
  }

  void _press(Offset position) {
    _pressedAt = position;
    RideHaptics.press();
    setState(() => _holding = true);
    _progress.forward();
  }

  void _release() {
    _pressedAt = null;
    if (!_holding) return;
    _progress.reverse();
    setState(() => _holding = false);
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      onLongPress: widget.onConfirmed,
      excludeSemantics: true,
      child: Listener(
        onPointerDown: (event) => _press(event.position),
        onPointerMove: (event) {
          final pressedAt = _pressedAt;
          if (pressedAt != null && (event.position - pressedAt).distance > _slop) _release();
        },
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: AnimatedBuilder(
          animation: _progress,
          builder: (context, _) {
            final value = _progress.value;
            final foreground = value > 0.45 ? widget.onColor : widget.color;
            return ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 60,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: widget.color.withValues(alpha: 0.16)),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: value,
                      child: ColoredBox(color: widget.color),
                    ),
                    Center(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.icon != null) ...[
                            Icon(widget.icon, color: foreground),
                            const SizedBox(width: 8),
                          ],
                          Text(
                            _holding ? widget.holdingLabel : widget.label,
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: foreground),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
