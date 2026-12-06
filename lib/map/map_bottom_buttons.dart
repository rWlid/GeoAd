import 'package:flutter/material.dart';

// The two buttons at the bottom of the map, on one line:
// "موقعي" on the start side (right in Arabic) and, for store accounts,
// "أضف إعلان" on the end side (left in Arabic).
// While the keyboard is open both fade out, so nothing floats over it.
class MapBottomButtons extends StatefulWidget {
  const MapBottomButtons({
    super.key,
    required this.showAddAd,
    required this.onFindMe,
    required this.onAddAd,
  });

  final bool showAddAd; // true for store accounts
  final VoidCallback onFindMe;
  final VoidCallback onAddAd;

  @override
  State<MapBottomButtons> createState() => _MapBottomButtonsState();
}

// Listens to the phone screen so it knows when the keyboard opens or
// closes. (Inside a Scaffold body MediaQuery.viewInsetsOf is always 0,
// because the Scaffold already moved the body up above the keyboard.)
class _MapBottomButtonsState extends State<MapBottomButtons>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // The screen size changed (the keyboard opened or closed): rebuild.
  @override
  void didChangeMetrics() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final keyboardOpen = View.of(context).viewInsets.bottom > 0;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Flexible: on a narrow phone each button gets at most its share
        // of the line, so the two never overlap.
        Flexible(
          child: _FadeScale(
            visible: !keyboardOpen,
            child: FloatingActionButton.extended(
              heroTag: null, // the إعلاناتي tab has its own button
              onPressed: widget.onFindMe,
              icon: const Icon(Icons.my_location),
              label: const _Label('موقعي'),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: _FadeScale(
            visible: widget.showAddAd && !keyboardOpen,
            child: FloatingActionButton.extended(
              heroTag: null,
              tooltip: 'أضف إعلاناً جديداً يظهر على الخريطة',
              backgroundColor: colors.primary, // the main action stands out
              foregroundColor: colors.onPrimary,
              onPressed: widget.onAddAd,
              icon: const Icon(Icons.add),
              label: const _Label('أضف إعلان'),
            ),
          ),
        ),
      ],
    );
  }
}

// A button label that gets smaller when there is no room, instead of
// being cut.
class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1));
  }
}

// Shows or hides its child with a short fade and scale (200 ms).
// While hidden it can't be tapped or read by VoiceOver, so the map
// under it still gets the touches.
class _FadeScale extends StatelessWidget {
  const _FadeScale({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const duration = Duration(milliseconds: 200);
    return IgnorePointer(
      ignoring: !visible,
      child: ExcludeSemantics(
        excluding: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: duration,
          curve: Curves.easeOut,
          child: AnimatedScale(
            scale: visible ? 1 : 0.8,
            duration: duration,
            curve: Curves.easeOut,
            child: child,
          ),
        ),
      ),
    );
  }
}
