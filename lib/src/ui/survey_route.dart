// Presents one survey over the app as a bottom sheet (grabber, swipe down to dismiss) or a
// centered dialog, as a modal route on the app's navigator. Being a real route gives the Android
// back button, focus and screen-reader behaviour for free. Dims the app, avoids the keyboard,
// respects safe areas, and blocks every dismissal for required (`dismissible: false`) surveys.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../engine/models.dart';
import '../runtime/client.dart';
import 'chrome.dart';
import 'survey_card.dart';
import 'survey_language.dart';
import 'survey_theme.dart';

/// A modal route showing one survey. Completes when the survey has animated away.
class SurveyRoute extends PopupRoute<void> {
  /// Creates the route.
  SurveyRoute({
    required this.survey,
    required this.project,
    required this.chrome,
    required this.onResult,
    this.fontFamily,
    this.labels = SurveyLabels.english,
  });

  /// The survey (already in the language it's shown in).
  final Survey survey;

  /// The card's own words and direction.
  final SurveyLabels labels;

  /// The dashboard theme's raw keys.
  final JsonMap? project;

  /// Platform chrome.
  final SurveyChrome chrome;

  /// A loaded font family, if any.
  final String? fontFamily;

  /// Called once with the outcome.
  final ValueChanged<SurveyResult> onResult;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => false;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 240);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    return _SurveyPresentation(route: this, animation: animation);
  }
}

class _SurveyPresentation extends StatefulWidget {
  const _SurveyPresentation({required this.route, required this.animation});

  final SurveyRoute route;
  final Animation<double> animation;

  @override
  State<_SurveyPresentation> createState() => _SurveyPresentationState();
}

class _SurveyPresentationState extends State<_SurveyPresentation> with SingleTickerProviderStateMixin {
  final GlobalKey<SurveyCardState> _card = GlobalKey();
  late final AnimationController _drag = AnimationController(vsync: this, lowerBound: 0, upperBound: double.infinity)
    ..value = 0;
  double _sheetHeight = 0;
  bool _closing = false;

  Survey get _survey => widget.route.survey;
  bool get _dismissible => _survey.dismissible != false;

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  void _requestDismiss() {
    if (_dismissible) _card.currentState?.dismiss();
  }

  void _close() {
    if (_closing) return;
    _closing = true;
    FocusManager.instance.primaryFocus?.unfocus();
    final navigator = widget.route.navigator;
    if (navigator != null && widget.route.isActive) navigator.removeRoute(widget.route);
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (!_dismissible) return;
    _drag.value = math.max(0, _drag.value + d.delta.dy);
  }

  void _onDragEnd(DragEndDetails d) {
    if (!_dismissible) return;
    final velocity = d.velocity.pixelsPerSecond.dy;
    if (_drag.value > 120 || velocity > 1000) {
      _requestDismiss();
    } else {
      _drag.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final route = widget.route;
    final theme = SurveyTheme.resolve(
      route.project,
      brightness: media.platformBrightness,
      presentation: _survey.presentation,
      fontFamily: route.fontFamily,
    );
    final chrome = route.chrome;
    final isSheet = theme.position == SurveyPosition.bottom;
    final keyboard = media.viewInsets.bottom;
    final padding = media.padding;

    // A system sheet dims 20% black on iOS and 32% on Android; the dialog uses the theme's scrim.
    final scrim = isSheet ? Color.fromRGBO(0, 0, 0, chrome.ios ? 0.2 : 0.32) : theme.scrim;
    final enter = CurvedAnimation(
      parent: widget.animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    // iOS 26+ sheets float inset from the edges on Face ID iPhones. UIKit lays out the full-width
    // sheet and scales it down to fit, so everything inside renders at ~96%; do the same so text
    // wraps exactly like the native SDK.
    final floating = isSheet && chrome.glass && padding.bottom > 0 && keyboard == 0;
    final width = media.size.width;
    final floatScale = floating ? (width - 2 * SurveyChrome.floatingSheetInset) / width : 1.0;
    final sheetRadius = floating && theme.nativeSheetCorners
        ? SurveyChrome.floatingSheetRadius / floatScale
        : theme.sheetCornerRadius;

    final card = SurveyCard(
      key: _card,
      survey: _survey,
      labels: route.labels,
      theme: theme,
      chrome: chrome,
      variant: isSheet ? CardVariant.sheet : CardVariant.dialog,
      // The sheet runs under the home indicator; keep the button above it unless the keyboard is up.
      bottomInset: isSheet && keyboard == 0 ? padding.bottom : 0,
      onResult: route.onResult,
      onClose: _close,
    );

    final Widget surface;
    if (isSheet) {
      final radius = floating
          ? BorderRadius.circular(sheetRadius)
          : BorderRadius.vertical(top: Radius.circular(sheetRadius));
      surface = Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.only(bottom: keyboard),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 640, maxHeight: media.size.height - padding.top - keyboard - 24),
            child: AnimatedBuilder(
              animation: Listenable.merge([enter, _drag]),
              builder: (context, child) {
                final h = _sheetHeight == 0 ? media.size.height : _sheetHeight;
                final rest = floating ? -SurveyChrome.floatingSheetInset : 0.0;
                final dy = (1 - enter.value) * (h + SurveyChrome.floatingSheetInset) + rest + _drag.value;
                return Transform.translate(
                  offset: Offset(0, dy),
                  child: Transform.scale(scale: floatScale, alignment: Alignment.bottomCenter, child: child),
                );
              },
              child: GestureDetector(
                onVerticalDragUpdate: _onDragUpdate,
                onVerticalDragEnd: _onDragEnd,
                child: _SizeReporter(
                  onSize: (s) => _sheetHeight = s.height,
                  child: Container(
                    decoration: BoxDecoration(
                      color: theme.surface,
                      borderRadius: radius,
                      border: floating
                          ? Border.all(
                              color: theme.dark ? const Color(0x24FFFFFF) : const Color(0x2E000000),
                              width: 0.5,
                            )
                          : null,
                      boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 24, offset: Offset(0, -4))],
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      children: [
                        card,
                        Positioned(
                          top: 6,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              width: 36,
                              height: 5,
                              decoration: BoxDecoration(
                                color: theme.secondaryText.withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      surface = Padding(
        padding: EdgeInsets.fromLTRB(20, padding.top + 24, 20, math.max(padding.bottom, keyboard) + 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: FadeTransition(
              opacity: enter,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.94, end: 1).animate(enter),
                child: Container(
                  decoration: BoxDecoration(
                    color: theme.surface,
                    borderRadius: BorderRadius.circular(theme.cornerRadius),
                    boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 24, offset: Offset(0, 8))],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: card,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return PopScope(
      // The Android back button: dismiss (when allowed) through the card, so the result is sent.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _requestDismiss();
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: FadeTransition(
              opacity: enter,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _requestDismiss,
                child: ExcludeSemantics(child: ColoredBox(color: scrim)),
              ),
            ),
          ),
          Positioned.fill(child: surface),
        ],
      ),
    );
  }
}

class _SizeReporter extends StatefulWidget {
  const _SizeReporter({required this.onSize, required this.child});

  final ValueChanged<Size> onSize;
  final Widget child;

  @override
  State<_SizeReporter> createState() => _SizeReporterState();
}

class _SizeReporterState extends State<_SizeReporter> {
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final size = context.size;
      if (mounted && size != null) widget.onSize(size);
    });
    return widget.child;
  }
}
