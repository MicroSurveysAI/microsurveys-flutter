// A multi-line text field built on Flutter's base `EditableText`, so it needs neither Material nor
// Cupertino. iOS gets the system copy/paste menu; elsewhere a small menu of our own. Selection
// handles are simple dots in the accent color.

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'survey_theme.dart';

/// The survey's open-text field.
class SurveyTextField extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: FontWeight.w400,
      fontSize: 16 * theme.textScale,
      height: 1.3,
      color: theme.text,
      fontFamily: theme.fontFamily,
      decoration: TextDecoration.none,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: focusNode.requestFocus,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        constraints: BoxConstraints(minHeight: minHeight),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: theme.surface,
          borderRadius: BorderRadius.circular(theme.controlRadius),
          border: Border.all(color: focusNode.hasFocus ? theme.accent : theme.border),
        ),
        child: Stack(
          children: [
            if (controller.text.isEmpty && (placeholder?.isNotEmpty ?? false))
              IgnorePointer(
                child: Text(placeholder!, style: style.copyWith(color: theme.secondaryText)),
              ),
            Semantics(
              label: placeholder,
              textField: true,
              child: EditableText(
                controller: controller,
                focusNode: focusNode,
                autofocus: autofocus,
                style: style,
                cursorColor: theme.accent,
                backgroundCursorColor: theme.secondaryText,
                selectionColor: theme.accent.withValues(alpha: 0.25),
                selectionControls: _DotHandles(theme.accent),
                contextMenuBuilder: _contextMenu,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                textCapitalization: TextCapitalization.sentences,
                keyboardAppearance: theme.dark ? Brightness.dark : Brightness.light,
                maxLines: null,
                minLines: 3,
                inputFormatters: [if (maxLength != null) LengthLimitingTextInputFormatter(maxLength)],
                onChanged: onChanged,
                rendererIgnoresPointer: false,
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
    return _MiniToolbar(anchors: state.contextMenuAnchors, items: state.contextMenuButtonItems, theme: theme);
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
