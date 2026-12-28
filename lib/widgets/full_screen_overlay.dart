import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';

/// Wraps a screen body so that when [AppState.isFullScreen] is active:
/// - A subtle, semi-transparent floating button appears in the top-right corner
///   to exit Full Screen with one tap.
/// - Optionally intercepts the Android back button to exit Full Screen before
///   leaving the screen.
class FullScreenExitOverlay extends StatelessWidget {
  const FullScreenExitOverlay({
    super.key,
    required this.appState,
    required this.child,
    this.interceptBack = false,
  });

  final AppState appState;
  final Widget child;
  final bool interceptBack;

  @override
  Widget build(BuildContext context) {
    final fullScreen = appState.isFullScreen;
    final content = Stack(
      children: [
        Positioned.fill(child: child),
        if (fullScreen)
          Positioned(
            top: 8,
            right: 8,
            child: SafeArea(
              child: Material(
                color: Colors.black.withValues(alpha: 0.45),
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: IconButton(
                  icon: const Icon(
                    Icons.fullscreen_exit,
                    color: Colors.white70,
                    size: 22,
                  ),
                  tooltip: 'Exit Full Screen',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => appState.setFullScreen(false),
                ),
              ),
            ),
          ),
      ],
    );

    if (!interceptBack || !fullScreen) {
      return content;
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && appState.isFullScreen) {
          appState.setFullScreen(false);
        }
      },
      child: content,
    );
  }
}

/// Reusable AppBar action button that enters Full Screen mode and notifies the
/// user that Keep Screen On has been automatically enabled.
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
      onPressed: () async {
        final next = !appState.isFullScreen;
        await appState.setFullScreen(next);
        if (next && context.mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('Full Screen enabled • Keep Screen On active'),
                duration: Duration(seconds: 2),
              ),
            );
        }
      },
    );
  }
}
