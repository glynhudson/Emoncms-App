import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Embedded Emoncms WebView with loading indicator, error handling, and reload support.
class EmoncmsWebView extends StatefulWidget {
  const EmoncmsWebView({
    super.key,
    required this.url,
    this.onControllerReady,
    this.hideSiteChrome = true,
  });

  final Uri url;
  final ValueChanged<WebViewController>? onControllerReady;
  final bool hideSiteChrome;

  /// JavaScript run after page load to:
  /// 1. Hide Emoncms site chrome (`.menu-top`, `#topnav`, `#footer`) if present.
  /// 2. Load `Theme/css/svg-icons.css` when omitted by Emoncms `Theme/embed.php`,
  ///    restoring zoom (+/-), pan (</>), calendar, bar-chart, and wrench icons.
  static const embedFixupJs = r'''
    (function() {
      var head = document.head || document.documentElement;
      if (!head) return;

      if (!document.getElementById('emoncms-app-embed-css')) {
        var style = document.createElement('style');
        style.id = 'emoncms-app-embed-css';
        style.textContent = '.menu-top, #topnav, .navbar-fixed-top, .emoncms-navbar, header.navbar, #footer { display: none !important; } body { padding-top: 0 !important; }';
        head.appendChild(style);
      }

      var hasSvgIcons = Array.prototype.some.call(
        document.querySelectorAll('link[rel="stylesheet"]'),
        function(link) { return (link.getAttribute('href') || '').indexOf('svg-icons.css') !== -1; }
      );
      if (!hasSvgIcons && !document.getElementById('emoncms-app-svg-icons')) {
        var basePath = (typeof window.path === 'string' && window.path.length > 0) ? window.path : '/';
        if (basePath.charAt(basePath.length - 1) !== '/') basePath += '/';
        var link = document.createElement('link');
        link.id = 'emoncms-app-svg-icons';
        link.rel = 'stylesheet';
        link.href = basePath + 'Theme/css/svg-icons.css';
        head.appendChild(link);
      }
    })();
  ''';

  @override
  State<EmoncmsWebView> createState() => _EmoncmsWebViewState();
}

class _EmoncmsWebViewState extends State<EmoncmsWebView> {
  late final WebViewController _controller;
  int _progress = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF12161C))
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (mounted) setState(() => _progress = progress);
          },
          onPageStarted: (_) {
            if (mounted) {
              setState(() {
                _error = null;
                _progress = 10;
              });
            }
          },
          onPageFinished: (_) {
            if (widget.hideSiteChrome) {
              _controller.runJavaScript(EmoncmsWebView.embedFixupJs).catchError((_) {});
            }
            if (mounted) setState(() => _progress = 100);
          },
          onWebResourceError: (err) {
            if (err.isForMainFrame == true && mounted) {
              setState(() => _error = err.description);
            }
          },
        ),
      )
      ..loadRequest(widget.url);

    widget.onControllerReady?.call(_controller);
  }

  @override
  void didUpdateWidget(covariant EmoncmsWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url.toString() != widget.url.toString()) {
      setState(() {
        _error = null;
        _progress = 0;
      });
      _controller.loadRequest(widget.url);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        WebViewWidget(controller: _controller),
        if (_progress > 0 && _progress < 100)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(value: _progress / 100.0, minHeight: 3),
          ),
        if (_error != null)
          Positioned.fill(
            child: Container(
              color: Theme.of(context).colorScheme.surface,
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.wifi_off_rounded, size: 48, color: Colors.redAccent),
                    const SizedBox(height: 12),
                    Text(
                      'Could not load Emoncms page',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () {
                        setState(() => _error = null);
                        _controller.loadRequest(widget.url);
                      },
                      icon: const Icon(Icons.refresh),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
