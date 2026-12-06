// A multi-line text field built on Flutter's base `EditableText`, so it needs neither Material nor
// Cupertino. iOS gets the system copy/paste menu; elsewhere a small menu of our own. Selection
// handles are simple dots in the accent color.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'survey_theme.dart';

/// The survey's open-text field.
class SurveyTextField extends StatefulWidget {
  /// Creates a field.
  const SurveyTextField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.theme,
    required this.onChanged,
    this.placeholder,
    this.maxLength,
    this.autofocus = false,
    this.minHeight = 96,
  });

  /// Text controller.
  final TextEditingController controller;

  /// Focus node.
  final FocusNode focusNode;

  /// The look.
  final SurveyTheme theme;

  /// Called on each change.
  final ValueChanged<String> onChanged;

  /// Hint shown while empty.
  final String? placeholder;

  /// Longest text allowed, in characters.
  final int? maxLength;

  /// Focus as soon as it shows.
  final bool autofocus;

  /// Minimum height.
  final double minHeight;

  @override
  State<SurveyTextField> createState() => _SurveyTextFieldState();
}

class _SurveyTextFieldState extends State<SurveyTextField> implements TextSelectionGestureDetectorBuilderDelegate {
  final _editable = GlobalKey<EditableTextState>();

  // Flutter's standard text gestures (tap to place the cursor, double tap and long press to select),
  // the ones TextField uses, plus asking for the keyboard on every tap. A bare EditableText only
  // moves the cursor on tap, so a field whose keyboard was closed with Back couldn't get it back.
  late final _gestures = _FieldGestures(this);

  @override
  GlobalKey<EditableTextState> get editableTextKey => _editable;

  @override
  bool get forcePressEnabled => false;

  @override
  bool get selectionEnabled => true;

  /// Whether the keyboard has been on screen since the field got focus.
  bool _keyboardShown = false;

  /// Pending check that the keyboard came up after the field took focus (Android only).
  Timer? _keyboardCheck;
  int _keyboardRetries = 0;

  // On Android, a field focused before the app's window has focus (a survey opened on the app's
  // first frame) opens its input connection too early: Android hides the keyboard when the window
  // gets focus, and ignores every later request on that connection, taps included ("view is not
  // served"). Flutter reports no window-focus change, so check shortly after the field takes focus
  // and, if the keyboard never came up, close and reopen the connection, which Android accepts.
  static const _checkAfter = Duration(milliseconds: 600);
  static const _maxRetries = 4;

  bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_onFocusChange);
    if (widget.autofocus) _scheduleKeyboardCheck();
  }

  @override
  void didUpdateWidget(SurveyTextField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_onFocusChange);
      widget.focusNode.addListener(_onFocusChange);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.viewInsetsOf(context).bottom > 0) {
      _keyboardShown = true;
      _keyboardCheck?.cancel();
    }
  }

  @override
  void dispose() {
    _keyboardCheck?.cancel();
    widget.focusNode.removeListener(_onFocusChange);
    super.dispose();
  }

  void _onFocusChange() {
    if (!widget.focusNode.hasFocus) _keyboardShown = false;
  }

  void _scheduleKeyboardCheck() {
    if (!_isAndroid) return;
    _keyboardCheck?.cancel();
    _keyboardCheck = Timer(_checkAfter, () {
      if (!mounted || !widget.focusNode.hasFocus || _keyboardShown) return;
      if (_keyboardRetries >= _maxRetries) return;
      _keyboardRetries++;
      _reopenKeyboard();
    });
  }

  /// Closes and reopens the input connection, so the keyboard request starts afresh.
  void _reopenKeyboard() {
    widget.focusNode.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.focusNode.requestFocus();
      _scheduleKeyboardCheck();
    });
  }

  void _onTap() {
    final focused = widget.focusNode.hasFocus;
    if (focused && !_keyboardShown && _isAndroid) {
      _keyboardRetries = 0;
      _reopenKeyboard();
    } else {
      _editable.currentState?.requestKeyboard();
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: FontWeight.w400,
      fontSize: 16 * widget.theme.textScale,
      height: 1.3,
      color: widget.theme.text,
      fontFamily: widget.theme.fontFamily,
      decoration: TextDecoration.none,
    );
    return _gestures.buildGestureDetector(
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        constraints: BoxConstraints(minHeight: widget.minHeight),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: widget.theme.surface,
          borderRadius: BorderRadius.circular(widget.theme.controlRadius),
          border: Border.all(color: widget.focusNode.hasFocus ? widget.theme.accent : widget.theme.border),
        ),
        child: Stack(
          children: [
            if (widget.controller.text.isEmpty && (widget.placeholder?.isNotEmpty ?? false))
              IgnorePointer(
                child: Text(widget.placeholder!, style: style.copyWith(color: widget.theme.secondaryText)),
              ),
            Semantics(
              label: widget.placeholder,
              textField: true,
              child: EditableText(
                key: _editable,
                controller: widget.controller,
                focusNode: widget.focusNode,
                autofocus: widget.autofocus,
                style: style,
                cursorColor: widget.theme.accent,
                backgroundCursorColor: widget.theme.secondaryText,
                selectionColor: widget.theme.accent.withValues(alpha: 0.25),
                selectionControls: _DotHandles(widget.theme.accent),
                contextMenuBuilder: _contextMenu,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                textCapitalization: TextCapitalization.sentences,
                keyboardAppearance: widget.theme.dark ? Brightness.dark : Brightness.light,
                maxLines: null,
                minLines: 3,
                inputFormatters: [if (widget.maxLength != null) LengthLimitingTextInputFormatter(widget.maxLength)],
                onChanged: widget.onChanged,
                rendererIgnoresPointer: true,
                enableInteractiveSelection: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _contextMenu(BuildContext context, EditableTextState state) {
    if (SystemContextMenu.isSupported(context)) return SystemContextMenu.editableText(editableTextState: state);
    return _MiniToolbar(anchors: state.contextMenuAnchors, items: state.contextMenuButtonItems, theme: widget.theme);
  }
}

class _FieldGestures extends TextSelectionGestureDetectorBuilder {
  _FieldGestures(this._field) : super(delegate: _field);

  final _SurveyTextFieldState _field;

  @override
  void onSingleTapUp(TapDragUpDetails details) {
    super.onSingleTapUp(details);
    _field._onTap();
  }
}

class _DotHandles extends TextSelectionControls with TextSelectionHandleControls {
  _DotHandles(this.color);

  final Color color;
  static const double _side = 18;

  @override
  Widget buildHandle(BuildContext context, TextSelectionHandleType type, double textLineHeight, [VoidCallback? onTap]) {
    if (type == TextSelectionHandleType.collapsed) return const SizedBox.shrink();
    return SizedBox(
      width: _side,
      height: textLineHeight + _side,
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      ),
    );
  }

  @override
  Offset getHandleAnchor(TextSelectionHandleType type, double textLineHeight) => Offset(_side / 2, textLineHeight);

  @override
  Size getHandleSize(double textLineHeight) => Size(_side, textLineHeight + _side);
}

/// Copy / cut / paste / select all, drawn without Material.
class _MiniToolbar extends StatelessWidget {
  const _MiniToolbar({required this.anchors, required this.items, required this.theme});

  final TextSelectionToolbarAnchors anchors;
  final List<ContextMenuButtonItem> items;
  final SurveyTheme theme;

  static String _label(ContextMenuButtonItem item) =>
      item.label ??
      switch (item.type) {
        ContextMenuButtonType.cut => 'Cut',
        ContextMenuButtonType.copy => 'Copy',
        ContextMenuButtonType.paste => 'Paste',
        ContextMenuButtonType.selectAll => 'Select all',
        _ => '',
      };

  @override
  Widget build(BuildContext context) {
    final visible = items.where((i) => _label(i).isNotEmpty).toList();
    if (visible.isEmpty) return const SizedBox.shrink();
    final bg = theme.dark ? const Color(0xFF3A3A3C) : const Color(0xFF2C2C2E);
    return CustomSingleChildLayout(
      delegate: _ToolbarLayout(anchors.primaryAnchor),
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in visible)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: item.onPressed,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Text(
                    _label(item),
                    style: TextStyle(
                      color: const Color(0xFFFFFFFF),
                      fontSize: 14,
                      fontFamily: systemFontFamily(),
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ToolbarLayout extends SingleChildLayoutDelegate {
  _ToolbarLayout(this.anchor);

  final Offset anchor;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final x = (anchor.dx - childSize.width / 2).clamp(8.0, math.max(8.0, size.width - childSize.width - 8)).toDouble();
    final above = anchor.dy - childSize.height - 8;
    return Offset(x, above < 8 ? anchor.dy + 24 : above);
  }

  @override
  bool shouldRelayout(_ToolbarLayout old) => old.anchor != anchor;
}
