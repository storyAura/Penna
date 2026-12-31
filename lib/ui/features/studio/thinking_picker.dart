part of 'chat_pane.dart';

// 输入框下面的思考强度:平时是一个小按钮,点开浮出一张卡片,在卡片上拖。
//
// 改设置会让整个程序重建、还要写一次硬盘(`main.dart` 最外层盯着设置),拖的时候连着来
// 就卡(用户反馈),所以拖动和选档时只改这里自己的,滑块停稳了才存。

String _thinkingLabel(String level) => tr('思考强度:{0}', [thinkingName(level)]);

/// 显示当前强度的按钮,点一下浮出 [_ThinkingCard],点别处收起。
class _ThinkingButton extends StatefulWidget {
  const _ThinkingButton({
    required this.level,
    required this.compact,
    required this.onChanged,
    this.speedPicker,
  });

  final String level;
  final Widget? speedPicker;

  /// 放不下时只留图标。
  final bool compact;
  final ValueChanged<String> onChanged;

  @override
  State<_ThinkingButton> createState() => _ThinkingButtonState();
}

class _ThinkingButtonState extends State<_ThinkingButton>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  late final _shown = AnimationController(vsync: this);

  static const _cardWidth = 360.0;
  static const _margin = 12.0;
  var _width = _cardWidth;

  /// 对话在窗口最右边:卡片往左挪,不伸出窗口。
  var _shift = 0.0;

  /// 眼前选的档,可能还没存进设置。
  late var _level = widget.level;

  void _preview(String level) {
    if (level != _level) setState(() => _level = level);
  }

  void _commit() {
    if (_level != widget.level) widget.onChanged(_level);
  }

  void _open() {
    // 坐标都按弹窗层算:界面放大时它和窗口坐标不是一回事。
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final me = context.findRenderObject()! as RenderBox;
    final left = me.localToGlobal(Offset.zero, ancestor: overlay).dx;
    final room = overlay.size.width - _margin * 2;
    _width = room < _cardWidth ? room : _cardWidth;
    final over = left + _width + _margin - overlay.size.width;
    _shift = over > 0 ? -over : 0;
    _portal.show();
    _shown.duration = Motion.of(context, Motion.base);
    _shown.forward();
    setState(() {});
  }

  void _close() {
    if (!_portal.isShowing || _shown.status == AnimationStatus.reverse) return;
    _shown.duration = Motion.of(context, Motion.snap);
    _shown.reverse().whenComplete(() {
      if (mounted && _shown.isDismissed) {
        _portal.hide();
        setState(() {});
        // 滑块还没停稳就点走了。
        _commit();
      }
    });
    setState(() {});
  }

  @override
  void didUpdateWidget(_ThinkingButton old) {
    super.didUpdateWidget(old);
    if (old.level != widget.level) _level = widget.level;
  }

  @override
  void dispose() {
    _shown.dispose();
    // 拆树时不能通知,放到后面存。
    if (_level != widget.level) {
      final (save, level) = (widget.onChanged, _level);
      scheduleMicrotask(() => save(level));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final open = _portal.isShowing && _shown.status != AnimationStatus.reverse;
    final ink = thinkingToneAt(thinkingStop(_level)).ink;
    return TapRegion(
      groupId: _link,
      onTapOutside: (_) => _close(),
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (_) => Align(
          alignment: Alignment.topLeft,
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topLeft,
            followerAnchor: Alignment.bottomLeft,
            offset: Offset(_shift, -8),
            child: TapRegion(
              groupId: _link,
              onTapOutside: (_) => _close(),
              child: FadeTransition(
                opacity: _shown,
                child: ScaleTransition(
                  alignment: Alignment.bottomLeft,
                  scale: Tween(begin: 0.94, end: 1.0).animate(
                    CurvedAnimation(parent: _shown, curve: Motion.swift),
                  ),
                  child: _ThinkingCard(
                    width: _width,
                    level: _level,
                    speedPicker: widget.speedPicker,
                    onPreview: _preview,
                    onSettled: _commit,
                    onClose: _close,
                  ),
                ),
              ),
            ),
          ),
        ),
        child: CompositedTransformTarget(
          link: _link,
          child: TweenAnimationBuilder<Color?>(
            tween: ColorTween(end: ink),
            duration: Motion.of(context, Motion.base),
            curve: Motion.swift,
            builder: (_, value, _) => PennaButton(
              label: widget.compact ? '' : _thinkingLabel(_level),
              tooltip: widget.compact ? _thinkingLabel(_level) : null,
              icon: Icons.psychology_outlined,
              foreground: value,
              background: open ? PennaColors.slate100 : null,
              onPressed: open ? _close : _open,
            ),
          ),
        ),
      ),
    );
  }
}

/// 浮出来的卡片:标题和当前档位、滑块、四档的名字。
class _ThinkingCard extends StatelessWidget {
  const _ThinkingCard({
    required this.width,
    required this.level,
    required this.speedPicker,
    required this.onPreview,
    required this.onSettled,
    required this.onClose,
  });

  final double width;
  final String level;
  final Widget? speedPicker;
  final ValueChanged<String> onPreview;
  final VoidCallback onSettled;
  final VoidCallback onClose;

  void _step(int by) {
    final next = thinkingLevels.indexOf(level) + by;
    if (next >= 0 && next < thinkingLevels.length) {
      onPreview(thinkingLevels[next]);
    }
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      onClose();
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      _step(-1);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _step(1);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final tone = thinkingToneAt(thinkingStop(level));
    // AnimatedDefaultTextStyle 是整个换掉默认样式,不是合并:不从主题起步字体就丢了。
    final base = Theme.of(context).textTheme.bodyMedium!;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Material(
        type: MaterialType.transparency,
        child: AnimatedContainer(
          duration: Motion.of(context, Motion.sheet),
          curve: Motion.swift,
          width: width,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          decoration: BoxDecoration(
            color: PennaColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: PennaColors.border),
            boxShadow: [
              const BoxShadow(
                color: Color(0x1A000000),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
              // 卡片底下透出一点这一档的颜色。
              BoxShadow(
                color: tone.to.withValues(alpha: 0.22),
                blurRadius: 32,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      tr('思考强度'),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  AnimatedDefaultTextStyle(
                    duration: Motion.of(context, Motion.base),
                    curve: Motion.swift,
                    style: base.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tone.ink,
                    ),
                    child: Text(thinkingName(level)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ThinkingTrack(
                level: level,
                onPreview: onPreview,
                onSettled: onSettled,
              ),
              const SizedBox(height: 6),
              // 每个名字正对着它那一档的点。
              SizedBox(
                height: 18,
                child: LayoutBuilder(
                  builder: (_, box) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (final (i, l) in thinkingLevels.indexed)
                        Positioned(
                          left:
                              thinkingInset +
                              (box.maxWidth - thinkingInset * 2) *
                                  i /
                                  (thinkingLevels.length - 1),
                          child: FractionalTranslation(
                            translation: const Offset(-0.5, 0),
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: GestureDetector(
                                onTap: () => onPreview(l),
                                child: AnimatedDefaultTextStyle(
                                  duration: Motion.of(context, Motion.base),
                                  curve: Motion.swift,
                                  style: base.copyWith(
                                    fontSize: 11.5,
                                    fontWeight: l == level
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: l == level
                                        ? tone.ink
                                        : PennaColors.slate500,
                                  ),
                                  child: Text(thinkingName(l)),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              ?speedPicker,
            ],
          ),
        ),
      ),
    );
  }
}
