import 'package:flutter/material.dart';

import '../../../core/harness/attachment.dart';
import '../../../data/services/archive_store.dart';
import '../../../data/services/config_service.dart';
import '../../core/tour_spot.dart';
import '../tour/mascot_perch.dart';
import 'activity_bar.dart';
import 'right_bar.dart';
import 'chat_pane.dart';
import 'prompt_pane.dart';
import 'studio_dock.dart';
import 'studio_layout.dart';
import 'studio_view_model.dart';

/// 别的页面交给工作台对话的:一句话,可能带一张图。
typedef ChatHandoff = ({String text, Attachment? image});

class StudioPage extends StatefulWidget {
  const StudioPage({
    super.key,
    required this.vm,
    required this.config,
    required this.archive,
    required this.onOpenSettings,
    this.onOpenLayout,
    this.inbox,
    this.touring = false,
  });

  final bool touring;
  final StudioViewModel vm;
  final ArchiveStore archive;
  final ConfigService config;
  final VoidCallback onOpenSettings;

  /// 切到区域控制工作台。
  final VoidCallback? onOpenLayout;

  /// 别的页面交过来的话(比如本地反推的结果、姿势图):收到就填进聊天输入框,图附上。
  final ValueNotifier<ChatHandoff?>? inbox;

  @override
  State<StudioPage> createState() => _StudioPageState();
}

class _StudioPageState extends State<StudioPage> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  late final _changes = Listenable.merge([widget.vm, widget.config]);

  /// 交给对话栏的附件(别的页面送来的图)。
  final _attach = ValueNotifier<Attachment?>(null);
  final _dock = GlobalKey<StudioDockState>();

  @override
  void initState() {
    super.initState();
    widget.inbox?.addListener(_takeInbox);
  }

  // 合组或放大其他面板时，等对话移出 ExcludeFocus 再操作输入框。
  void _revealChat(VoidCallback whenVisible) {
    _dock.currentState?.reveal(StudioPanel.chat);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) whenVisible();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// 收下别的页面交过来的话。这时工作台可能还没切到前面(拿不到焦点),等下一帧再填。
  void _takeInbox() {
    final handoff = widget.inbox?.value;
    if (handoff == null) return;
    widget.inbox!.value = null;
    _revealChat(() {
      _fillInput(handoff.text);
      if (handoff.image != null) _attach.value = handoff.image;
    });
  }

  @override
  void dispose() {
    widget.inbox?.removeListener(_takeInbox);
    _attach.dispose();
    _input.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  /// 把快捷指令填进输入框,光标放到末尾并聚焦,方便接着打字。
  void _fillInput(String text) {
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _inputFocus.requestFocus();
  }

  /// 快捷操作:接在输入框已有的话后面(中间空一格),不替换。
  void _appendInput(String text) {
    final had = _input.text.trimRight();
    _fillInput(had.isEmpty ? text : '$had $text');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) => StudioDock(
      key: _dock,
      touring: widget.touring,
      directory: widget.config.dir,
      leftWidth: ActivityBar.widthOf(open: false),
      rightWidth: RightBar.closedWidth,
      left: (dock) => TourSpot(
        'studio.activity',
        child: ActivityBar(vm: widget.vm, dock: dock),
      ),
      right: (dock) => TourSpot(
        'studio.right',
        child: RightBar(
          vm: widget.vm,
          runner: widget.vm.comfy,
          config: widget.config,
          dock: dock,
        ),
      ),
      panel: (panel) => switch (panel) {
        StudioPanel.draft => PromptPane(
          vm: widget.vm,
          archive: widget.archive,
          onDiscuss: (section) {
            widget.vm.quoteSection(section);
            _revealChat(_inputFocus.requestFocus);
          },
        ),
        StudioPanel.chat => Stack(
          fit: StackFit.expand,
          children: [
            TourSpot(
              'studio.chat',
              child: MascotRoom(
                width: widget.config.config.mascot ? mascotRoom : 0,
                overhang: widget.config.config.mascot ? mascotOverhang : 0,
                child: ChatPane(
                  tour: 'studio',
                  vm: widget.vm,
                  config: widget.config,
                  input: _input,
                  inputFocus: _inputFocus,
                  onQuickAction: _appendInput,
                  onOpenSettings: widget.onOpenSettings,
                  onOpenLayout: widget.onOpenLayout,
                  attach: _attach,
                ),
              ),
            ),
            if (widget.config.config.mascot)
              Positioned.fill(
                child: MascotPerch(
                  anchor: tourKey('studio.composer'),
                  chat: widget.vm,
                ),
              ),
          ],
        ),
        StudioPanel.actions ||
        StudioPanel.queue => ActivityBar(vm: widget.vm, content: panel),
        StudioPanel.history || StudioPanel.comfy => RightBar(
          vm: widget.vm,
          runner: widget.vm.comfy,
          config: widget.config,
          content: panel,
        ),
      },
    ),
  );
}
