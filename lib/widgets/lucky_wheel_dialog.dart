import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';

class LuckyWheelDialog extends StatefulWidget {
  final int currentCoins;
  final ValueChanged<int> onCoinsUpdated;

  const LuckyWheelDialog({
    super.key,
    required this.currentCoins,
    required this.onCoinsUpdated,
  });

  @override
  State<LuckyWheelDialog> createState() => _LuckyWheelDialogState();
}

class _LuckyWheelDialogState extends State<LuckyWheelDialog>
    with SingleTickerProviderStateMixin {
  late int _coins;
  late AnimationController _animController;
  late Animation<double> _animation;

  double _currentAngle = 0.0;
  bool _isSpinning = false;
  String _resultText = "Spin to win up to 5,000 Coins!";
  final int _spinCost = 100;

  // 8 Wheel Sectors & Rewards (clockwise starting at top 12 o'clock)
  final List<int> _rewards = [0, 50, 200, 500, 50, 1000, 100, 5000];
  final List<Color> _sectorColors = [
    const Color(0xFF6C5CE7),
    const Color(0xFFFF7675),
    const Color(0xFF00CEC9),
    const Color(0xFFFDCB6E),
    const Color(0xFF0984E3),
    const Color(0xFFE84393),
    const Color(0xFF00B894),
    const Color(0xFFFFD700),
  ];

  @override
  void initState() {
    super.initState();
    _coins = widget.currentCoins;
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4000),
    );

    _animation = AlwaysStoppedAnimation<double>(_currentAngle);

    _animController.addListener(() {
      if (!mounted) return;
      setState(() {
        _currentAngle = _animation.value % (2 * pi);
      });
    });

    _animController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        if (!mounted) return;
        final int landedIndex = _resolveLandedIndex(_currentAngle);
        final int reward = _rewards[landedIndex];
        setState(() {
          _isSpinning = false;
          if (reward > 0) {
            _coins += reward;
            _resultText = "🎉 Congratulations! You won 🪙$reward!";
          } else {
            _resultText = "Better luck next time!";
          }
        });
        widget.onCoinsUpdated(_coins);
      }
    });
  }

  @override
  void didUpdateWidget(covariant LuckyWheelDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isSpinning && oldWidget.currentCoins != widget.currentCoins) {
      _coins = widget.currentCoins;
    }
  }

  // Top pointer sits at -pi/2 (12 o'clock).
  // Sector i is drawn from startAngle = (i * sweepAngle) - (pi / 2)
  // to startAngle + sweepAngle, then rotated by _currentAngle.
  int _resolveLandedIndex(double angle) {
    final int count = _rewards.length;
    final double sweepAngle = (2 * pi) / count;
    final double normalizedAngle = angle % (2 * pi);
    final double pointerRelativeToWheel = (2 * pi - normalizedAngle) % (2 * pi);
    final int idx = (pointerRelativeToWheel / sweepAngle).floor() % count;
    return idx;
  }

  void _spin() {
    if (_isSpinning) return;
    if (_coins < _spinCost) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Insufficient coins! (Cost: 🪙100)")),
      );
      return;
    }

    final int count = _rewards.length;
    final double sweepAngle = (2 * pi) / count;
    final Random rng = Random();
    final int targetIdx = rng.nextInt(count);

    // Center of target sector relative to top pointer (12 o'clock)
    final double targetCenterFromTop = (targetIdx * sweepAngle) + (sweepAngle / 2);
    // Angle the wheel must stop at so targetCenterFromTop aligns under the top pointer
    final double desiredEndMod = (2 * pi - targetCenterFromTop) % (2 * pi);

    final double currentMod = _currentAngle % (2 * pi);
    double deltaToDesired = (desiredEndMod - currentMod) % (2 * pi);
    if (deltaToDesired < 0.05) {
      deltaToDesired += 2 * pi;
    }

    final int extraRotations = 5 + rng.nextInt(3);
    final double startAngle = currentMod;
    final double endAngle = startAngle + (extraRotations * 2 * pi) + deltaToDesired;

    setState(() {
      _coins -= _spinCost;
      _isSpinning = true;
      _resultText = "Spinning...";
      _currentAngle = startAngle;
    });
    widget.onCoinsUpdated(_coins);

    _animation = Tween<double>(
      begin: startAngle,
      end: endAngle,
    ).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic),
    );

    _animController.forward(from: 0.0);
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 520,
      decoration: const BoxDecoration(
        color: Color(0xFF141226),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "🎰 Lucky Spin Wheel",
                style: TextStyle(
                  color: Color(0xFFFFD700),
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white10,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFFFD700), width: 0.8),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.monetization_on,
                      color: Color(0xFFFFD700),
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      "$_coins",
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _resultText,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 18),

          // Wheel Stack
          Expanded(
            child: Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Rotating Wheel
                  Transform.rotate(
                    angle: _currentAngle,
                    child: CustomPaint(
                      size: const Size(260, 260),
                      painter: WheelPainter(
                        rewards: _rewards,
                        colors: _sectorColors,
                      ),
                    ),
                  ),
                  // Outer Frame
                  Container(
                    width: 270,
                    height: 270,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: const Color(0xFFFFD700),
                        width: 4,
                      ),
                    ),
                  ),
                  // Top Pointer (12 o'clock)
                  Positioned(
                    top: 0,
                    child: Container(
                      width: 22,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Colors.redAccent,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 4),
                        ],
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.arrow_downward,
                          color: Colors.white,
                          size: 14,
                        ),
                      ),
                    ),
                  ),
                  // Center Spin Button
                  GestureDetector(
                    onTap: _isSpinning ? null : _spin,
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _isSpinning ? Colors.grey : const Color(0xFFFFD700),
                        boxShadow: const [
                          BoxShadow(color: Colors.black54, blurRadius: 8),
                        ],
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      child: Center(
                        child: Text(
                          _isSpinning ? "WAIT" : "SPIN\n🪙100",
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.w900,
                            fontSize: 11,
                          ),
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
            "Each spin costs 🪙$_spinCost Coins. Good luck!",
            style: const TextStyle(color: Colors.white38, fontSize: 11),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class WheelPainter extends CustomPainter {
  final List<int> rewards;
  final List<Color> colors;

  WheelPainter({required this.rewards, required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    final double radius = size.width / 2;
    final Offset center = Offset(radius, radius);
    final int count = rewards.length;
    final double sweepAngle = (2 * pi) / count;

    for (int i = 0; i < count; i++) {
      final paint = Paint()
        ..color = colors[i % colors.length]
        ..style = PaintingStyle.fill;

      // Start index 0 at 12 o'clock (-pi / 2) so pointer alignment matches _rewards
      final double startAngle = (i * sweepAngle) - (pi / 2);
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweepAngle,
        true,
        paint,
      );

      // Draw Reward Text centered inside each sector
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(startAngle + (sweepAngle / 2));

      final textSpan = TextSpan(
        text: rewards[i] == 0 ? "TRY" : "🪙${rewards[i]}",
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.bold,
          shadows: [
            Shadow(color: Colors.black54, blurRadius: 2, offset: Offset(0, 1)),
          ],
        ),
      );
      final textPainter = TextPainter(
        text: textSpan,
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(radius * 0.45, -textPainter.height / 2),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant WheelPainter oldDelegate) {
    return oldDelegate.rewards != rewards || oldDelegate.colors != colors;
  }
}
