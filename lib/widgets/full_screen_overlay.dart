import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';

const String kFullScreenEnabledMessage =
    'Full screen enabled, swipe down from top of the screen to exit';

/// Displays the Full Screen hint SnackBar after enabling Full Screen mode.
void showFullScreenEnabledMessage(BuildContext context) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text(kFullScreenEnabledMessage),
        duration: Duration(seconds: 3),
      ),
    );
}

/// Wraps a screen body so that when [AppState.isFullScreen] is active:
/// - No visible exit button obscures the screen.
/// - An invisible swipe-down gesture zone along the top edge exits Full Screen
///   when the user swipes down from the top of the screen (in addition to
///   Android's system top-edge immersive swipe callback).
/// - Optionally intercepts the Android back button to exit Full Screen before
///   leaving the screen.
class FullScreenExitOverlay extends StatefulWidget {
  const FullScreenExitOverlay({
    super.key,
    required this.appState,
    required this.child,
    this.interceptBack = false,
  });

  final AppState appState;
  final Widget child;
  final bool interceptBack;

  static const swipeZoneKey = ValueKey('fullscreen_swipe_exit_zone');

  @override
  State<FullScreenExitOverlay> createState() => _FullScreenExitOverlayState();
}

class _FullScreenExitOverlayState extends State<FullScreenExitOverlay> {
  double _dragDistance = 0;

  void _exitFullScreen() {
    _dragDistance = 0;
    if (widget.appState.isFullScreen) {
      widget.appState.setFullScreen(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fullScreen = widget.appState.isFullScreen;
    final content = Stack(
      children: [
        Positioned.fill(child: widget.child),
        if (fullScreen)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 48,
            child: GestureDetector(
              key: FullScreenExitOverlay.swipeZoneKey,
              behavior: HitTestBehavior.translucent,
              onVerticalDragStart: (_) => _dragDistance = 0,
              onVerticalDragUpdate: (details) {
                _dragDistance += details.delta.dy;
                if (_dragDistance >= 32) {
                  _exitFullScreen();
                }
              },
              onVerticalDragEnd: (details) {
                if ((details.primaryVelocity ?? 0) > 150) {
                  _exitFullScreen();
                }
                _dragDistance = 0;
              },
              child: const SizedBox.expand(),
            ),
          ),
      ],
    );

    if (!widget.interceptBack || !fullScreen) {
      return content;
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && widget.appState.isFullScreen) {
          widget.appState.setFullScreen(false);
        }
      },
      child: content,
    );
  }
}

/// Reusable AppBar action button that enters Full Screen mode and displays the
/// swipe-down exit instruction message.
class FullScreenToggleButton extends StatelessWidget {
  const FullScreenToggleButton({
    super.key,
    required this.appState,
  });

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final isFull = appState.isFullScreen;
    return IconButton(
      icon: Icon(isFull ? Icons.fullscreen_exit : Icons.fullscreen),
      tooltip: isFull ? 'Exit Full Screen' : 'Full Screen (Keep Screen On)',
      onPressed: () {
        final next = !appState.isFullScreen;
        if (next) {
          showFullScreenEnabledMessage(context);
        }
        appState.setFullScreen(next);
      },
    );
  }
}
