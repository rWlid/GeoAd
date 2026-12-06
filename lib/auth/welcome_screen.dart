import 'dart:async';

import 'package:flutter/material.dart';

// A full page that says "مرحباً name" while the app opens. It fades
// and grows in gently, then calls onDone by itself after 2 seconds.
// A tap anywhere calls onDone straight away.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.name, required this.onDone});

  final String name;
  final VoidCallback onDone;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  late final Timer _timer;
  bool _done = false; // so a tap and the timer never both call onDone

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(seconds: 2), _finish);
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  // Leaves the page once, whether the timer or a tap got here first.
  void _finish() {
    if (_done) return;
    _done = true;
    _timer.cancel();
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque, // the whole page takes the tap
        onTap: _finish,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            // Goes from invisible and slightly small to full size.
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOut,
              builder: (context, t, child) => Opacity(
                opacity: t,
                child: Transform.scale(scale: 0.9 + 0.1 * t, child: child),
              ),
              child: Text(
                'مرحباً ${widget.name}',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineLarge!.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
