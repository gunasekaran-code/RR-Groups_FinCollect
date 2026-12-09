import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A form dropdown whose list opens attached to the field: same width,
/// joined to it as one rounded box with the theme's focus colour as the
/// divider, rather than a menu floating over the field. It opens upward
/// when there is not enough room below.
///
/// Colours, fill and borders come from [ThemeData.inputDecorationTheme], so
/// it matches the text fields beside it in light and dark mode.
///
/// [value] is always what the field shows: setting it from outside (e.g.
/// resetting a form) updates the field.
///
/// This is the app's only dropdown: forms use it as is, and compact spots
/// (table filters, "rows per page") use [dense]. Give it a bounded width
/// (e.g. a [SizedBox]) when it sits in a [Row] without [Expanded].
class AppDropdown<T> extends StatefulWidget {
  final T? value;
  final List<DropdownMenuItem<T>> items;

  /// Null disables the field.
  final ValueChanged<T?>? onChanged;
  final String? hintText;
  final String? labelText;

  /// Kept for compatibility; the field always fills its width.
  final bool isExpanded;
  final FormFieldValidator<T>? validator;

  /// Matches the padding of the text fields on the same form. Null uses
  /// the form size, or the compact size when [dense].
  final EdgeInsetsGeometry? contentPadding;

  /// Tallest the open list may get before it scrolls.
  final double maxMenuHeight;

  /// Compact size for filters and toolbars: shorter field, smaller text
  /// and rows.
  final bool dense;

  /// Optional icon before the value, e.g. a clock for a time picker.
  final IconData? prefixIcon;

  /// Non-null when created via [AppDropdown.multi].
  final Set<T>? selectedValues;

  /// Called when items are toggled in [AppDropdown.multi].
  final ValueChanged<Set<T>>? onMultiChanged;

  /// Label for the "clear / all" option and empty selection in [AppDropdown.multi].
  final String allLabel;

  /// Formatter for multi-selection label when 2+ items are chosen.
  final String Function(int count)? multiSummary;

  const AppDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hintText,
    this.labelText,
    this.isExpanded = true,
    this.validator,
    this.contentPadding,
    this.maxMenuHeight = 280,
    this.dense = false,
    this.prefixIcon,
  })  : selectedValues = null,
        onMultiChanged = null,
        allLabel = 'All',
        multiSummary = null;

  /// Multi-select dropdown matching [AppDropdown]'s attached portal look.
  const AppDropdown.multi({
    super.key,
    required Set<T> this.selectedValues,
    required this.items,
    required this.onMultiChanged,
    this.allLabel = 'All',
    this.multiSummary,
    this.hintText,
    this.labelText,
    this.isExpanded = true,
    this.contentPadding,
    this.maxMenuHeight = 280,
    this.dense = false,
    this.prefixIcon,
  })  : value = null,
        onChanged = null,
        validator = null;

  @override
  State<AppDropdown<T>> createState() => _AppDropdownState<T>();
}

class _AppDropdownState<T> extends State<AppDropdown<T>> {
  static const double _radius = 12;
  static const double _menuPadding = 6;

  double get _itemHeight => widget.dense ? 40 : 46;
  double get _fontSize => widget.dense ? 14 : 15;
  EdgeInsetsGeometry get _padding =>
      widget.contentPadding ??
      (widget.dense
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 9)
          : const EdgeInsets.symmetric(horizontal: 14, vertical: 12));

  final _portal = OverlayPortalController();
  final _link = LayerLink();

  /// Taps on the field and on its list count as "inside".
  final Object _tapGroup = Object();

  /// Field width and direction, fixed when the list opens.
  double _width = 0;
  bool _above = false;
  Size? _screenAtOpen;

  /// The form field's state, for reporting a pick.
  FormFieldState<T>? _field;

  bool get _isMulti => widget.selectedValues != null;
  bool get _enabled =>
      _isMulti ? widget.onMultiChanged != null : widget.onChanged != null;
  bool get _open => _portal.isShowing;

  void _toggle() => _open ? _close() : _show();

  void _show() {
    if (!_enabled || (widget.items.isEmpty && !_isMulti)) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;

    final media = MediaQuery.of(context);
    final top = box.localToGlobal(Offset.zero).dy;
    // The field's own height, without any error text under it.
    final fieldHeight = _fieldHeight(box);
    final below = media.size.height -
        media.viewInsets.bottom -
        media.padding.bottom -
        (top + fieldHeight);
    final above = top - media.padding.top;
    final wanted = _menuHeight();

    setState(() {
      _width = box.size.width;
      _above = below < wanted && above > below;
      _screenAtOpen = media.size;
    });
    _portal.show();
  }

  void _close() {
    if (!_open) return;
    _portal.hide();
    if (mounted) setState(() {});
  }

  void _pick(T? value) {
    _close();
    _field?.didChange(value);
    widget.onChanged?.call(value);
  }

  void _clearMulti() {
    _close();
    widget.onMultiChanged?.call(<T>{});
  }

  void _toggleMulti(T? value) {
    if (value == null) {
      _clearMulti();
      return;
    }
    final next = Set<T>.from(widget.selectedValues ?? const {});
    if (!next.add(value)) {
      next.remove(value);
    }
    widget.onMultiChanged?.call(next);
    if (mounted) setState(() {});
  }

  double _menuHeight() {
    final count = widget.items.length + (_isMulti ? 1 : 0);
    return math.min(
      count * _itemHeight + _menuPadding * 2,
      widget.maxMenuHeight,
    );
  }

  double _fieldHeight(RenderBox box) {
    final decorator = _decoratorKey.currentContext?.findRenderObject();
    return decorator is RenderBox && decorator.hasSize
        ? decorator.size.height
        : box.size.height;
  }

  final GlobalKey _decoratorKey = GlobalKey();

  @override
  void didUpdateWidget(covariant AppDropdown<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _field?.value != widget.value) {
          _field?.didChange(widget.value);
        }
      });
    }
  }

  @override
  void dispose() {
    if (_portal.isShowing) _portal.hide();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final input = theme.inputDecorationTheme;
    final fill = input.fillColor ?? theme.colorScheme.surface;
    final enabledSide = _sideOf(input.enabledBorder) ??
        BorderSide(color: context.hairline);
    final focusSide = _sideOf(input.focusedBorder) ??
        BorderSide(color: theme.colorScheme.primary, width: 1.5);

    // Rotating the screen or resizing the window while open: close rather
    // than leave the list where the field used to be.
    final size = MediaQuery.sizeOf(context);
    if (_open && _screenAtOpen != null && size != _screenAtOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _close());
    }

    return FormField<T>(
      initialValue: widget.value,
      validator: widget.validator,
      builder: (field) {
        _field = field;
        return CompositedTransformTarget(
          link: _link,
          child: OverlayPortal(
            controller: _portal,
            overlayChildBuilder: (_) => _menu(
              context,
              selected: field.value,
              fill: fill,
              side: focusSide,
            ),
            child: TapRegion(
              groupId: _tapGroup,
              onTapOutside: (_) => _close(),
              child: _fieldBox(
                context,
                field,
                enabledSide: enabledSide,
                focusSide: focusSide,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _fieldBox(
    BuildContext context,
    FormFieldState<T> field, {
    required BorderSide enabledSide,
    required BorderSide focusSide,
  }) {
    
    final theme = Theme.of(context);
    final open = _open;
    // Square the corners that meet the list.
    final openRadius = _above
        ? const BorderRadius.vertical(bottom: Radius.circular(_radius))
        : const BorderRadius.vertical(top: Radius.circular(_radius));
    final radius = open ? openRadius : BorderRadius.circular(_radius);

    Widget? displayChild;
    if (_isMulti) {
      final selectedSet = widget.selectedValues!;
      if (selectedSet.isEmpty) {
        displayChild = Text(widget.allLabel);
      } else if (selectedSet.length == 1) {
        final only = selectedSet.first;
        DropdownMenuItem<T>? match;
        for (final item in widget.items) {
          if (item.value == only) {
            match = item;
            break;
          }
        }
        displayChild = match?.child ?? Text('$only');
      } else {
        displayChild = Text(
          widget.multiSummary?.call(selectedSet.length) ??
              '${selectedSet.length} selected',
        );
      }
    } else {
      for (final item in widget.items) {
        if (item.value == field.value) displayChild = item.child;
      }
    }
    final textStyle = theme.textTheme.bodyLarge?.copyWith(
      fontSize: _fontSize,
      color: _enabled ? context.textStrong : context.textSubtle,
    );

    return FocusableActionDetector(
      enabled: _enabled,
      mouseCursor:
          _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _toggle();
            return null;
          },
        ),
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (_) {
            _close();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _enabled ? _toggle : null,
        child: InputDecorator(
          key: _decoratorKey,
          isFocused: open,
          isEmpty: displayChild == null,
          decoration: InputDecoration(
            labelText: widget.labelText,
            hintText: widget.hintText,
            hintStyle: TextStyle(color: context.textSubtle),
            errorText: field.errorText,
            enabled: _enabled,
            isDense: widget.dense,
            contentPadding: _padding,
            prefixIcon: widget.prefixIcon == null
                ? null
                : Icon(widget.prefixIcon, size: widget.dense ? 16 : 18,
                    color: context.textSubtle),
            prefixIconConstraints: widget.dense
                ? const BoxConstraints(minWidth: 34, minHeight: 34)
                : null,
            suffixIconConstraints: widget.dense
                ? const BoxConstraints(minWidth: 34, minHeight: 34)
                : null,
            enabledBorder: OutlineInputBorder(
              borderRadius: radius,
              borderSide: enabledSide,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: radius,
              borderSide: focusSide,
            ),
            disabledBorder: OutlineInputBorder(
              borderRadius: radius,
              borderSide: enabledSide.copyWith(
                color: enabledSide.color.withValues(alpha: 0.5),
              ),
            ),
            suffixIcon: AnimatedRotation(
              turns: open ? 0.5 : 0,
              duration: const Duration(milliseconds: 180),
              child: Icon(
                Icons.keyboard_arrow_down_rounded,
                size: widget.dense ? 20 : 24,
                color: context.textSubtle,
              ),
            ),
          ),
          child: displayChild == null
              ? null
              : DefaultTextStyle.merge(
                  style: textStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  child: displayChild,
                ),
        ),
      ),
    );
  }

  

  Widget _menu(
    BuildContext context, {
    required T? selected,
    required Color fill,
    required BorderSide side,
  }) {
    final theme = Theme.of(context);
    final dark = context.isDarkMode;
    final radius = _above
        ? const BorderRadius.vertical(top: Radius.circular(_radius))
        : const BorderRadius.vertical(bottom: Radius.circular(_radius));
    final textStyle = theme.textTheme.bodyLarge?.copyWith(
      fontSize: _fontSize,
      color: context.textStrong,
    );

    return CompositedTransformFollower(
      link: _link,
      showWhenUnlinked: false,
      targetAnchor: _above ? Alignment.topLeft : Alignment.bottomLeft,
      followerAnchor: _above ? Alignment.bottomLeft : Alignment.topLeft,
      // Overlap the field's edge so the two borders draw one divider line.
      offset: Offset(
        0,
        _above
            ? side.width
            : -side.width - _errorGap(context),
      ),
      child: Align(
        alignment: _above ? Alignment.bottomLeft : Alignment.topLeft,
        child: TapRegion(
          groupId: _tapGroup,
          onTapOutside: (_) => _close(),
          child: SizedBox(
            width: _width,
            child: Material(
              color: Colors.transparent,
              child: Container(
                constraints: BoxConstraints(maxHeight: widget.maxMenuHeight),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: radius,
                  border: Border.all(color: side.color, width: side.width),
                  boxShadow: [
                    BoxShadow(
                      color: theme.shadowColor.withValues(alpha: dark ? 0.4 : 0.10),
                      blurRadius: 18,
                      offset: Offset(0, _above ? -6 : 8),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: radius,
                  child: ListView(
                    padding: const EdgeInsets.all(_menuPadding),
                    shrinkWrap: true,
                    children: [
                      if (_isMulti)
                        _MenuRow(
                          height: _itemHeight,
                          selected: widget.selectedValues!.isEmpty,
                          enabled: true,
                          textStyle: textStyle,
                          onTap: _clearMulti,
                          child: Text(widget.allLabel),
                        ),
                      for (final item in widget.items)
                        _MenuRow(
                          height: _itemHeight,
                          selected: _isMulti
                              ? (item.value != null &&
                                  widget.selectedValues!.contains(item.value))
                              : item.value == selected,
                          enabled: item.enabled,
                          textStyle: textStyle,
                          onTap: () => _isMulti
                              ? _toggleMulti(item.value)
                              : _pick(item.value),
                          child: item.child,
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
  }

  /// When the field shows an error, the link's box includes the error text;
  /// pull the list up so it still meets the field's bottom edge.
  double _errorGap(BuildContext context) {
    final box = context.findRenderObject();
    final decorator = _decoratorKey.currentContext?.findRenderObject();
    if (box is! RenderBox || decorator is! RenderBox) return 0;
    if (!box.hasSize || !decorator.hasSize) return 0;
    return math.max(0, box.size.height - decorator.size.height);
  }

  static BorderSide? _sideOf(InputBorder? border) =>
      border is OutlineInputBorder ? border.borderSide : null;
}

/// One option: a rounded highlight when it is the current value or under
/// the pointer.
class _MenuRow extends StatelessWidget {
  final double height;
  final bool selected;
  final bool enabled;
  final TextStyle? textStyle;
  final VoidCallback onTap;
  final Widget child;

  const _MenuRow({
    required this.height,
    required this.selected,
    required this.enabled,
    required this.textStyle,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final selectedFill = context.accentTint;
    final hoverFill = context.subtleFill;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: selected ? selectedFill : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          hoverColor: hoverFill,
          focusColor: hoverFill,
          splashColor: Colors.transparent,
          highlightColor: selectedFill,
          child: SizedBox(
            height: height - 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  Expanded(
                    child: DefaultTextStyle.merge(
                      style: textStyle?.copyWith(
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        color: enabled ? null : context.textSubtle,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      child: child,
                    ),
                  ),
                  if (selected)
                    Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: context.accent,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
