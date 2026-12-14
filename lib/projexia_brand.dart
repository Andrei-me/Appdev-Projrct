import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'projexia_theme.dart';

class ProjexiaLogoIcon extends StatelessWidget {
  const ProjexiaLogoIcon({super.key, this.size = 48});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [ProjexiaTheme.purple, ProjexiaTheme.cyan],
      ),
      borderRadius: BorderRadius.circular(size * .29),
      boxShadow: [
        BoxShadow(
          color: ProjexiaTheme.indigo.withValues(alpha: .24),
          blurRadius: size * .32,
          offset: Offset(0, size * .12),
        ),
      ],
    ),
    child: CustomPaint(painter: _ProjexiaMarkPainter()),
  );
}

class ProjexiaLogo extends StatefulWidget {
  const ProjexiaLogo({super.key, this.size = 56, this.animated = true});

  final double size;
  final bool animated;

  @override
  State<ProjexiaLogo> createState() => _ProjexiaLogoState();
}

class _ProjexiaLogoState extends State<ProjexiaLogo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3600),
  );
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant ProjexiaLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    if (!widget.animated || _reduceMotion) {
      _controller.stop();
      _controller.value = .5;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animated || _reduceMotion) {
      return ProjexiaLogoIcon(size: widget.size);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final pulse = math.sin(_controller.value * math.pi);
        return Transform.translate(
          offset: Offset(0, -2.4 * pulse),
          child: Transform.scale(scale: 1 + .018 * pulse, child: child),
        );
      },
      child: ProjexiaLogoIcon(size: widget.size),
    );
  }
}

class ProjexiaBrand extends StatelessWidget {
  const ProjexiaBrand({
    super.key,
    this.logoSize = 44,
    this.animated = false,
    this.showTagline = false,
    this.compact = false,
    this.foregroundColor,
  });

  final double logoSize;
  final bool animated;
  final bool showTagline;
  final bool compact;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final textColor =
        foregroundColor ?? Theme.of(context).colorScheme.onSurface;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ProjexiaLogo(size: logoSize, animated: animated),
        if (!compact) ...[
          const SizedBox(width: 12),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Projexia',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontSize: logoSize * .38,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.55,
                    height: 1,
                  ),
                ),
                if (showTagline) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Plan clearly. Build together.',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color:
                          foregroundColor?.withValues(alpha: .76) ??
                          Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ProjexiaMarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 100;
    canvas.save();
    canvas.scale(scale);
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    final mark = Path()
      ..moveTo(30, 75)
      ..lineTo(30, 25)
      ..cubicTo(30, 18, 38, 15, 49, 15)
      ..cubicTo(65, 15, 72, 24, 72, 34)
      ..cubicTo(72, 45, 64, 51, 49, 51)
      ..lineTo(30, 51);
    canvas.drawPath(mark, line);

    final connector = Paint()
      ..color = Colors.white.withValues(alpha: .8)
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(31, 52), const Offset(66, 70), connector);
    final node = Paint()..color = Colors.white;
    canvas.drawCircle(const Offset(30, 78), 5, node);
    canvas.drawCircle(const Offset(70, 72), 5, node);
    canvas.drawCircle(const Offset(72, 24), 4, node);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
