import 'package:flutter/material.dart';
import '../constants/colors.dart';

/// The crane symbol on its orange tile, drawn as shapes so it stays sharp at
/// every size. Artwork and usage rules: design/logo-kit.
class InsideTeamMark extends StatelessWidget {
  final double size;

  const InsideTeamMark({super.key, this.size = 32});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(size: Size.square(size), painter: const _CranePainter()),
      );
}

/// The symbol with the InsideTeam name, for light backgrounds.
class InsideTeamLogo extends StatelessWidget {
  final double width;

  const InsideTeamLogo({super.key, this.width = 260});

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/images/logo_horizontal.png',
        width: width,
        semanticLabel: 'InsideTeam',
        filterQuality: FilterQuality.medium,
      );
}

class _CranePainter extends CustomPainter {
  const _CranePainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 256);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 256, 256), const Radius.circular(56)),
      Paint()..color = AppColors.brand,
    );
    canvas.translate(41, 41);
    canvas.scale(0.68);
    final crane = Path()
      ..addRect(const Rect.fromLTRB(24, 28, 232, 80))
      ..addRect(const Rect.fromLTRB(70, 79, 126, 228))
      ..addRect(const Rect.fromLTRB(178, 79, 198, 129));
    canvas.drawPath(crane, Paint()..color = Colors.white);
    canvas.drawRect(const Rect.fromLTRB(154, 128, 222, 184), Paint()..color = AppColors.darkText);
  }

  @override
  bool shouldRepaint(_CranePainter oldDelegate) => false;
}
